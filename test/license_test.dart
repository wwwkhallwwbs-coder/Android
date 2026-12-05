import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/activation.dart';
import 'package:makhbazak/core/license.dart';
import 'package:makhbazak/core/secret_store.dart';

/// ساعة اختبار قابلة للتحريك.
class _Clock {
  _Clock(this.now);

  DateTime now;

  DateTime call() => now;
}

ActivationInfo _info(String issued, [String? validUntil]) => ActivationInfo(
      role: 'agent',
      device: 'K7QZ2MWD4A',
      issued: issued,
      validUntil: validUntil,
    );

void main() {
  group('evaluateLicense', () {
    test('مجاني قبل نهاية 2026، وآخر يوم مجاني ما زال مجانياً', () {
      final early = evaluateLicense(today: '2026-12-04');
      expect(early.status, LicenseStatus.free);
      expect(early.endsOn, '2026-12-31');
      expect(early.daysLeft, 27);
      expect(early.canWrite, isTrue);

      final last = evaluateLicense(today: '2026-12-31');
      expect(last.status, LicenseStatus.free);
      expect(last.daysLeft, 0);
      expect(last.endingSoon, isTrue);
    });

    test('1 يناير 2027 بلا اشتراك: منتهٍ، ويمنع الكتابة', () {
      final state = evaluateLicense(today: '2027-01-01');
      expect(state.status, LicenseStatus.expired);
      expect(state.isExpired, isTrue);
      expect(state.canWrite, isFalse);
      expect(state.endsOn, '2026-12-31');
      expect(state.daysLeft, 0);
      expect(state.endingSoon, isFalse);
    });

    test('الاشتراك الفعّال يتقدم على المجاني، وآخر يوم فيه صالح', () {
      final state = evaluateLicense(today: '2027-01-15', validUntil: '2027-02-09');
      expect(state.status, LicenseStatus.active);
      expect(state.daysLeft, 25);
      expect(state.endingSoon, isFalse);

      final last = evaluateLicense(today: '2027-02-09', validUntil: '2027-02-09');
      expect(last.status, LicenseStatus.active);
      expect(last.daysLeft, 0);
      expect(last.endingSoon, isTrue);

      final after = evaluateLicense(today: '2027-02-10', validUntil: '2027-02-09');
      expect(after.status, LicenseStatus.expired);
      expect(after.endsOn, '2027-02-09');
    });

    test('تنبيه قبل 7 أيام من الانتهاء لا قبله', () {
      expect(
        evaluateLicense(today: '2027-02-02', validUntil: '2027-02-09').endingSoon,
        isTrue,
      );
      expect(
        evaluateLicense(today: '2027-02-01', validUntil: '2027-02-09').endingSoon,
        isFalse,
      );
    });

    test('اشتراك مبكر ينتهي داخل المجان: يبقى مجانياً حتى نهاية العام', () {
      final state = evaluateLicense(today: '2026-12-25', validUntil: '2026-12-20');
      expect(state.status, LicenseStatus.free);
      expect(state.endsOn, '2026-12-31');
    });

    test('فروق الأيام عبر الأشهر والسنوات والكبيسة', () {
      expect(daysBetween('2026-12-31', '2027-01-01'), 1);
      expect(daysBetween('2028-02-28', '2028-03-01'), 2);
      expect(daysBetween('2027-02-28', '2027-03-01'), 1);
      expect(daysBetween('2027-02-09', '2027-01-10'), -30);
      expect(dashedDate('20270209'), '2027-02-09');
    });
  });

  group('LicenseKeeper', () {
    late MemorySecretStore store;
    late _Clock clock;
    late LicenseKeeper keeper;

    setUp(() {
      store = MemorySecretStore();
      clock = _Clock(DateTime(2026, 12, 10, 9));
      keeper = LicenseKeeper(store, clock: clock.call);
    });

    test('أول مرة: مجاني، ويحفظ أعلى تاريخ شوهد', () async {
      final state = await keeper.current();
      expect(state.status, LicenseStatus.free);
      expect(state.today, '2026-12-10');
      expect(await store.read(licenseLastSeenKey), '2026-12-10');
      expect(await keeper.codeHash(), isNull);
    });

    test('ساعة أقدم من تاريخ الإصدار تُعامل كتاريخ الإصدار', () async {
      clock.now = DateTime(2020, 5, 1);
      final state = await keeper.current();
      expect(state.today, licenseBaseline);
      expect(state.status, LicenseStatus.free);
    });

    test('إرجاع الساعة للخلف لا يعيد المجان بعد نهايته', () async {
      clock.now = DateTime(2027, 1, 5);
      expect((await keeper.current()).status, LicenseStatus.expired);

      clock.now = DateTime(2026, 12, 15);
      final state = await keeper.current();
      expect(state.status, LicenseStatus.expired);
      expect(state.today, '2027-01-05');
    });

    test('الساعة تتقدم عادياً بين الفتحات', () async {
      await keeper.current();
      clock.now = DateTime(2026, 12, 20);
      final state = await keeper.current();
      expect(state.today, '2026-12-20');
      expect(state.daysLeft, 11);
    });

    test('قيمة تالفة في التخزين تُهمل', () async {
      await store.write(licenseLastSeenKey, 'تالف');
      await store.write(licenseValidUntilKey, '2027-99-99x');
      final state = await keeper.current();
      expect(state.status, LicenseStatus.free);
      expect(state.today, '2026-12-10');
    });

    test('رمز اشتراك صالح يفعّل الاشتراك ويحفظ بصمته', () async {
      clock.now = DateTime(2027, 1, 15);
      expect((await keeper.current()).status, LicenseStatus.expired);

      final state = await keeper.grant(_info('20270110', '20270209'), 'hash-jan');
      expect(state.status, LicenseStatus.active);
      expect(state.endsOn, '2027-02-09');
      expect(state.daysLeft, 25);
      expect(await keeper.codeHash(), 'hash-jan');
    });

    test('الرمز نفسه لا يُدخَل مرتين', () async {
      clock.now = DateTime(2027, 1, 15);
      await keeper.grant(_info('20270110', '20270209'), 'hash-jan');
      await expectLater(
        keeper.grant(_info('20270110', '20270209'), 'hash-jan'),
        throwsA(isA<LicenseException>()),
      );
    });

    test('رمز أقدم من رمز سبق قبوله يُرفض (يمنع إعادة الاستعمال)', () async {
      clock.now = DateTime(2027, 2, 9);
      await keeper.grant(_info('20270208', '20270310'), 'hash-feb');
      await expectLater(
        keeper.grant(_info('20270110', '20270209'), 'hash-jan'),
        throwsA(isA<LicenseException>()),
      );
      expect((await keeper.current()).endsOn, '2027-03-10');
    });

    test('التجديد بالتسلسل يمدد الاشتراك', () async {
      clock.now = DateTime(2027, 2, 8);
      await keeper.grant(_info('20270110', '20270209'), 'hash-jan');
      final state = await keeper.grant(_info('20270208', '20270310'), 'hash-feb');
      expect(state.endsOn, '2027-03-10');
      expect(state.daysLeft, 30);
    });

    test('رمز منتهٍ لا يُقبل ولا يغيّر شيئاً', () async {
      clock.now = DateTime(2027, 1, 15);
      await expectLater(
        keeper.grant(_info('20270101', '20270105'), 'hash-expired'),
        throwsA(isA<LicenseException>()),
      );
      expect(await keeper.codeHash(), isNull);
      expect((await keeper.current()).status, LicenseStatus.expired);
    });

    test('الرمز القديم بلا انتهاء يمنح حتى نهاية المجان فقط', () async {
      final state = await keeper.grant(_info('20261121'), 'hash-legacy');
      expect(state.endsOn, '2026-12-31');
      clock.now = DateTime(2027, 1, 2);
      expect((await keeper.current()).status, LicenseStatus.expired);
    });

    test('ساعة خاطئة للأمام ثم صُحّحت: الرمز الأحدث يصلح الحارس', () async {
      clock.now = DateTime(2027, 6, 1);
      expect((await keeper.current()).status, LicenseStatus.expired);

      // الساعة صُحّحت إلى التاريخ الحقيقي، لكن أعلى تاريخ شوهد بقي في يونيو.
      clock.now = DateTime(2027, 1, 12);
      expect((await keeper.current()).today, '2027-06-01');

      final state = await keeper.grant(_info('20270112', '20270211'), 'hash-fix');
      expect(state.status, LicenseStatus.active);
      expect(state.today, '2027-01-12');
    });

    test('رمز منتهٍ يُرفض ولا يخفض أعلى تاريخ شوهد ولا يمدد شيئاً', () async {
      clock.now = DateTime(2027, 2, 12);
      await keeper.current();
      await expectLater(
        keeper.grant(_info('20270110', '20270209'), 'hash-jan'),
        throwsA(isA<LicenseException>()),
      );
      clock.now = DateTime(2027, 1, 20);
      expect((await keeper.current()).status, LicenseStatus.expired);
    });
  });
}
