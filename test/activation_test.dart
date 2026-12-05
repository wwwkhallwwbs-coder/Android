import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/activation.dart';

import 'support/activation_vectors.dart';

// المتجهات في support/activation_vectors.dart (مفاتيح مؤقتة للاختبار فقط).
const String _publicKey = vectorPublicKey;
const String _otherPublicKey = vectorOtherPublicKey;
const String _device = vectorDevice;
const String _otherDevice = vectorOtherDevice;
const String _code = vectorJan;

const String _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

List<int> _key(String base64Text) => base64.decode(base64Text);

Future<ActivationInfo> _verify({
  String code = _code,
  String device = _device,
  String key = _publicKey,
}) =>
    verifyActivationCode(
      code: code,
      deviceCode: device,
      publicKey: _key(key),
    );

void main() {
  test('رمز صالح لنفس الجهاز', () async {
    final info = await _verify();
    expect(info.role, 'agent');
    expect(info.device, _device);
    expect(info.issued, '20270110');
    expect(info.validUntil, '20270209');
  });

  test('الرمز القديم بلا تاريخ انتهاء ما زال يُقرأ: validUntil فارغ', () async {
    final info = await _verify(code: vectorLegacy);
    expect(info.role, 'agent');
    expect(info.issued, '20261121');
    expect(info.validUntil, isNull);
  });

  test('رمز لدور المالك يُقرأ بدوره (يرفضه التطبيق لاحقاً)', () async {
    final info = await _verify(code: vectorOwner);
    expect(info.role, 'owner');
    expect(info.validUntil, '20270209');
  });

  test('حمولة موقَّعة صحيحة لكن تواريخها أو حقولها فاسدة تُرفض', () async {
    for (final bad in [vectorBadOrder, vectorBadDate, vectorBadIssued, vectorSixParts]) {
      await expectLater(
        _verify(code: bad),
        throwsA(isA<ActivationException>()),
        reason: 'كان يجب أن يُرفض: $bad',
      );
    }
  });

  test('لا يعمل على جهاز آخر', () async {
    await expectLater(
      _verify(device: _otherDevice),
      throwsA(isA<ActivationException>()),
    );
  });

  test('لا يُقبل بمفتاح عام مختلف', () async {
    await expectLater(
      _verify(key: _otherPublicKey),
      throwsA(isA<ActivationException>()),
    );
  });

  test('اللصق من واتساب: مسافات وأحرف صغيرة وسطور جديدة وكود جهاز بشرطة', () async {
    final messy = '  ${_code.toLowerCase().replaceAll('-', ' ')}\n';
    final info = await _verify(code: messy, device: 'k7qz2-mwd4a');
    expect(info.role, 'agent');
  });

  test('أي حرف معدّل يُبطل الرمز (عدا حشو آخر حرف)', () async {
    final compact = _code.replaceAll('-', '');
    // الموضع 0..3 هو المقدمة MKZ1، والباقي جسم الرمز.
    final last = compact.length - 1;
    for (var i = 4; i < compact.length; i++) {
      final next = _alphabet[(_alphabet.indexOf(compact[i]) + 1) % 32];
      final broken = compact.substring(0, i) + next + compact.substring(i + 1);
      try {
        final info = await _verify(code: broken);
        // الاستثناء الوحيد: آخر حرف يحمل بتّين من البيانات و3 بتات حشو.
        expect(i, last, reason: 'قُبل رمز معدّل في الموضع $i');
        expect(info.device, _device);
      } on ActivationException {
        // المتوقع.
      }
    }
  });

  test('رموز مقطوعة أو فارغة أو بمقدمة خاطئة أو بحرف غريب', () async {
    final compact = _code.replaceAll('-', '');
    for (final bad in [
      compact.substring(0, compact.length - 6),
      'MKZ1-',
      'XYZ9-AAAA',
      '${_code}!',
      '',
    ]) {
      await expectLater(
        _verify(code: bad),
        throwsA(isA<ActivationException>()),
        reason: 'كان يجب أن يُرفض: "$bad"',
      );
    }
  });

  test('كود جهاز غير صالح يُرفض', () async {
    for (final bad in ['SHORT', 'K7QZ2MWD40', '', 'K7QZ2MWD4AA']) {
      await expectLater(
        _verify(device: bad),
        throwsA(isA<ActivationException>()),
        reason: 'كان يجب أن يُرفض كود الجهاز "$bad"',
      );
    }
  });

  group('كود الجهاز', () {
    test('التوليد: 10 أحرف من الأبجدية المسموحة', () {
      final rng = Random(7);
      for (var i = 0; i < 50; i++) {
        final code = generateDeviceCode(rng);
        expect(RegExp(r'^[A-Z2-7]{10}$').hasMatch(code), isTrue, reason: code);
      }
    });

    test('التوليد العشوائي الآمن يعطي أكواداً مختلفة', () {
      expect(generateDeviceCode(), isNot(generateDeviceCode()));
    });

    test('العرض والتوحيد', () {
      expect(formatDeviceCode('K7QZ2MWD4A'), 'K7QZ2-MWD4A');
      expect(normalizeDeviceCode(' k7qz2-mwd4a '), 'K7QZ2MWD4A');
    });
  });

  group('بصمة الرمز', () {
    test('64 خانة سداسية، وتتجاهل التنسيق', () async {
      final a = await activationCodeHash(_code);
      final b = await activationCodeHash(
        _code.toLowerCase().replaceAll('-', ' '),
      );
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(a), isTrue);
      expect(a, b);
    });

    test('رمزان مختلفان لهما بصمتان مختلفتان', () async {
      final a = await activationCodeHash(_code);
      final b = await activationCodeHash('${_code}A');
      expect(a, isNot(b));
    });
  });
}
