import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/app/app_controller.dart';
import 'package:makhbazak/core/privacy.dart';
import 'package:makhbazak/core/license.dart';
import 'package:makhbazak/core/pin_service.dart';
import 'package:makhbazak/core/secret_store.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/activation_vectors.dart';

// متجهات التفعيل في support/activation_vectors.dart: رموز مربوطة بكود الجهاز K7QZ2MWD4A.
// الجهاز هنا بعد انتهاء المجان (يناير 2027) ما لم يُذكر غير ذلك.
const String _publicKey = vectorPublicKey;
const String _device = vectorDevice;
const String _code = vectorJan; // صالح حتى 2027-02-09

void main() {
  sqfliteFfiInit();

  late Database db;
  late MemorySecretStore secrets;
  late DateTime now;
  late String schemaSql;

  setUpAll(() {
    schemaSql = File('assets/db/schema.sql').readAsStringSync();
  });

  setUp(() async {
    db = await openAppDatabase(
      schemaSql: schemaSql,
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    now = DateTime(2027, 1, 15, 10);
    // المستخدم وافق على الخصوصية مسبقاً في أغلب الاختبارات.
    secrets = MemorySecretStore({
      deviceCodeKey: _device,
      privacyConsentKey: privacyConsentRecord(now),
    });
  });

  tearDown(() async {
    await db.close();
  });

  Future<AppController> openController({List<int>? key}) => AppController.open(
        db: db,
        secrets: secrets,
        activationPublicKey: key ?? base64.decode(_publicKey),
        clock: () => now,
      );

  test('أول تشغيل: يحتاج تفعيلاً، ويولّد كود جهاز ويحفظه', () async {
    secrets = MemorySecretStore({privacyConsentKey: privacyConsentRecord(now)});
    final first = await openController();
    expect(first.stage, AppStage.needsActivation);
    expect(RegExp(r'^[A-Z2-7]{10}$').hasMatch(first.deviceCode), isTrue);

    // إعادة الفتح تعطي الكود نفسه، فلا يتغير على المستخدم.
    final second = await openController();
    expect(second.deviceCode, first.deviceCode);
  });

  test('أول تشغيل بلا موافقة: تُطلب الخصوصية قبل التفعيل', () async {
    secrets = MemorySecretStore();
    final controller = await openController();
    expect(controller.stage, AppStage.needsConsent);
    expect(controller.privacyConsentAt, isNull);
  });

  test('الموافقة تُحفظ ثم تنقل التطبيق إلى التفعيل، وتبقى بعد إعادة الفتح', () async {
    secrets = MemorySecretStore();
    final controller = await openController();
    var notifications = 0;
    controller.addListener(() => notifications++);

    await controller.acceptPrivacy(now: now);

    expect(controller.stage, AppStage.needsActivation);
    expect(controller.privacyConsentAt, now);
    expect(notifications, 1);
    expect(
      await secrets.read(privacyConsentKey),
      privacyConsentRecord(now),
    );

    final reopened = await openController();
    expect(reopened.stage, AppStage.needsActivation);
    expect(reopened.privacyConsentAt?.toUtc(), now.toUtc());
  });

  test('موافقة على نسخة أقدم من النص أو تالفة تُطلب من جديد', () async {
    secrets = MemorySecretStore({privacyConsentKey: '0|${now.toUtc().toIso8601String()}'});
    expect((await openController()).stage, AppStage.needsConsent);

    secrets = MemorySecretStore({privacyConsentKey: 'تالف'});
    expect((await openController()).stage, AppStage.needsConsent);
  });

  test('الرفض لا يحفظ شيئاً: يبقى التطبيق عند الموافقة', () async {
    secrets = MemorySecretStore();
    final controller = await openController();
    expect(controller.stage, AppStage.needsConsent);
    expect(await secrets.read(privacyConsentKey), isNull);
    // لا يمكن تفعيل ولا فتح مستودعات قبل الموافقة.
    expect(() => controller.settings, throwsStateError);
  });

  test('رمز خاطئ يُرفض برسالة موحدة ولا تتغير المرحلة', () async {
    final controller = await openController();
    final error = await controller.submitActivationCode('MKZ1-AAAAA-AAAAA');
    expect(error, invalidActivationMessage);
    expect(controller.stage, AppStage.needsActivation);
  });

  test('رمز مربوط بجهاز آخر يُرفض بنفس الرسالة', () async {
    secrets = MemorySecretStore({
      deviceCodeKey: 'K7QZ2MWD4B',
      privacyConsentKey: privacyConsentRecord(now),
    });
    final controller = await openController();
    expect(await controller.submitActivationCode(_code), invalidActivationMessage);
    expect(controller.stage, AppStage.needsActivation);
  });

  test('بدون مفتاح عام مضبوط لا يُقبل أي رمز', () async {
    final controller = await AppController.open(
      db: db,
      secrets: secrets,
      activationPublicKey: null,
      clock: () => now,
    );
    final error = await controller.submitActivationCode(_code);
    expect(error, isNotNull);
    expect(error, isNot(invalidActivationMessage));
    expect(controller.stage, AppStage.needsActivation);
  });

  test('المسار الكامل: تفعيل ← بيانات ← PIN ← قفل ← فتح', () async {
    final controller = await openController();
    var notifications = 0;
    controller.addListener(() => notifications++);

    expect(await controller.submitActivationCode(_code), isNull);
    expect(controller.stage, AppStage.needsSetup);

    await controller.completeSetup(
      bakeryName: '  مخبز النور ',
      agentName: 'أحمد',
      phone: '0912345678',
      now: now,
    );
    expect(controller.stage, AppStage.needsPin);
    expect(controller.bakeryName, 'مخبز النور');

    await controller.createPin('1234');
    expect(controller.stage, AppStage.unlocked);
    expect(notifications, greaterThanOrEqualTo(3));

    controller.lock();
    expect(controller.stage, AppStage.locked);

    expect((await controller.unlock('0000')).status, PinStatus.wrong);
    expect(controller.stage, AppStage.locked);
    expect((await controller.unlock('1234')).isOk, isTrue);
    expect(controller.stage, AppStage.unlocked);
  });

  test('الجهاز المُفعَّل يحفظ بصمة الرمز لا الرمز نفسه، وبداية الوكيل أول الشهر', () async {
    final controller = await openController();
    await controller.submitActivationCode(_code);
    await controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);

    final device = await db.query('device');
    expect(device.length, 1);
    final hash = device.first['activation_code_hash'] as String;
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(hash), isTrue);

    final link = await db.query('agent_bakery');
    expect(link.first['started_at'], '2027-01-01');
  });

  test('إعادة فتح التطبيق بعد الإعداد تطلب PIN، والبيانات محفوظة', () async {
    final first = await openController();
    await first.submitActivationCode(_code);
    await first.completeSetup(bakeryName: 'مخبز النور', agentName: 'أحمد', now: now);
    await first.createPin('1234');

    final reopened = await openController();
    expect(reopened.stage, AppStage.locked);
    expect(reopened.bakeryName, 'مخبز النور');
    expect((await reopened.unlock('1234')).isOk, isTrue);
  });

  test('الإغلاق بعد إنشاء الجهاز وقبل إنشاء PIN يرجع لإنشاء PIN', () async {
    final first = await openController();
    await first.submitActivationCode(_code);
    await first.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);

    final reopened = await openController();
    expect(reopened.stage, AppStage.needsPin);
  });

  test('بيانات ناقصة أو إعداد قبل التفعيل مرفوضان', () async {
    final controller = await openController();
    await expectLater(
      controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل'),
      throwsStateError,
    );
    await controller.submitActivationCode(_code);
    await expectLater(
      controller.completeSetup(bakeryName: '  ', agentName: 'وكيل'),
      throwsArgumentError,
    );
    expect(controller.stage, AppStage.needsSetup);
  });

  test('لا طريق لتخطي التفعيل: بلا رمز صالح يبقى التطبيق في مرحلة التفعيل', () async {
    final controller = await openController();
    expect(controller.stage, AppStage.needsActivation);
    final error = await controller.submitActivationCode('MKZ1-AAAAA-AAAAA');
    expect(error, invalidActivationMessage);
    expect(controller.stage, AppStage.needsActivation);
    await expectLater(
      controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now),
      throwsStateError,
    );
    expect(controller.stage, AppStage.needsActivation);
  });

  test('بعد الإعداد تعمل الإعدادات والأيام على مخبز الجهاز', () async {
    final controller = await openController();
    await controller.submitActivationCode(_code);
    await controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);

    await controller.settings.set(SettingKeys.windowPrice, 100);
    await controller.settings.set(SettingKeys.distributionPrice, 90);
    // اليوم داخل الشهر الذي بدأ فيه الوكيل (أول الشهر الحالي).
    final day = await controller.days.getOrCreate('2027-01-03');
    expect(day.windowPrice, 100);
    expect(day.targetPerSack, 900);
  });

  group('الفترة المجانية والاشتراك', () {
    Future<AppController> openAt(DateTime time, {Map<String, String>? extra}) {
      now = time;
      secrets = MemorySecretStore({
        deviceCodeKey: _device,
        privacyConsentKey: privacyConsentRecord(time),
        ...?extra,
      });
      return openController();
    }

    test('داخل المجان: يبدأ المستخدم بلا رمز، والجهاز يحمل بصمة المجان', () async {
      final controller = await openAt(DateTime(2026, 12, 10, 10));
      expect(controller.stage, AppStage.needsSetup);
      expect(controller.licenseState.status, LicenseStatus.free);
      expect(controller.readOnly, isFalse);

      await controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);
      expect(controller.stage, AppStage.needsPin);
      final rows = await db.query('device');
      expect(rows.single['activation_code_hash'], freePeriodCodeHash);

      await controller.createPin('1234');
      expect(controller.stage, AppStage.unlocked);
    });

    test('آخر يوم مجاني ما زال مجانياً، وأول يناير يبدأ بالقراءة فقط', () async {
      final last = await openAt(DateTime(2026, 12, 31, 23, 30));
      expect(last.licenseState.status, LicenseStatus.free);
      expect(last.stage, AppStage.needsSetup);

      final first = await openAt(DateTime(2027, 1, 1, 0, 5));
      expect(first.licenseState.status, LicenseStatus.expired);
      expect(first.stage, AppStage.needsActivation);
    });

    test('انتهاء المجان بعد الإعداد: قراءة فقط، والكتابة مغلقة في القاعدة نفسها', () async {
      final controller = await openAt(DateTime(2026, 12, 20, 10));
      await controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);
      await controller.createPin('1234');
      await controller.settings.set(SettingKeys.windowPrice, 100);

      var notified = 0;
      controller.addListener(() => notified++);
      now = DateTime(2027, 1, 1, 8);
      await controller.refreshLicense();

      expect(controller.readOnly, isTrue);
      expect(controller.stage, AppStage.unlocked);
      expect(notified, 1);
      // القراءة تعمل والكتابة مرفوضة من القاعدة.
      expect(await controller.settings.getInt(SettingKeys.windowPrice), 100);
      await expectLater(
        controller.settings.set(SettingKeys.windowPrice, 120),
        throwsA(isA<DatabaseException>()),
      );
      expect(await controller.settings.getInt(SettingKeys.windowPrice), 100);

      // لا إشعار جديد ما دامت الحالة نفسها.
      await controller.refreshLicense();
      expect(notified, 1);

      // رمز اشتراك يعيد الكتابة فوراً.
      now = DateTime(2027, 1, 15, 10);
      expect(await controller.submitActivationCode(_code), isNull);
      expect(controller.readOnly, isFalse);
      expect(controller.licenseState.status, LicenseStatus.active);
      await controller.settings.set(SettingKeys.windowPrice, 120);
      expect(await controller.settings.getInt(SettingKeys.windowPrice), 120);
    });

    test('فتح التطبيق بعد انتهاء المجان يبدأ مقفلاً للقراءة، ويُفتح بعد PIN', () async {
      var controller = await openAt(DateTime(2026, 12, 20, 10));
      await controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);
      await controller.createPin('1234');

      now = DateTime(2027, 1, 3, 9);
      controller = await openController();
      expect(controller.readOnly, isTrue);
      expect(controller.stage, AppStage.locked);
      expect((await controller.unlock('1234')).isOk, isTrue);
      expect(controller.stage, AppStage.unlocked);
      expect(controller.readOnly, isTrue);
    });

    test('الفتح بالـ PIN يعيد حساب الترخيص بعد مرور الوقت', () async {
      final controller = await openAt(DateTime(2026, 12, 30, 10));
      await controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);
      await controller.createPin('1234');
      controller.lock();
      expect(controller.readOnly, isFalse);

      now = DateTime(2027, 1, 2, 10);
      expect((await controller.unlock('1234')).isOk, isTrue);
      expect(controller.readOnly, isTrue);
    });

    test('الاشتراك يبقى بعد إعادة التشغيل فلا يُطلب الرمز ثانية', () async {
      final first = await openController();
      expect(await first.submitActivationCode(_code), isNull);

      final reopened = await openController();
      expect(reopened.licenseState.status, LicenseStatus.active);
      expect(reopened.stage, AppStage.needsSetup);
    });

    test('تجديد الاشتراك لجهاز يعمل يمدد المدة', () async {
      final controller = await openController();
      await controller.submitActivationCode(_code);
      await controller.completeSetup(bakeryName: 'مخبز', agentName: 'وكيل', now: now);
      await controller.createPin('1234');

      now = DateTime(2027, 2, 8, 10);
      expect(await controller.submitActivationCode(vectorFeb), isNull);
      expect(controller.licenseState.endsOn, '2027-03-10');
      expect(controller.licenseState.status, LicenseStatus.active);
    });

    test('رمز منتهٍ أو قديم أو لمالك: رسائل واضحة ولا تتغير المرحلة', () async {
      final controller = await openController();

      final expired = await controller.submitActivationCode(vectorExpired);
      expect(expired, contains('انتهت صلاحية'));
      expect(controller.stage, AppStage.needsActivation);

      final owner = await controller.submitActivationCode(vectorOwner);
      expect(owner, contains('المالك'));
      expect(controller.stage, AppStage.needsActivation);

      expect(await controller.submitActivationCode(_code), isNull);
      final repeated = await controller.submitActivationCode(_code);
      expect(repeated, contains('مُدخَل من قبل'));
      final old = await controller.submitActivationCode(vectorOld);
      expect(old, contains('أقدم'));
      expect(controller.licenseState.endsOn, '2027-02-09');
    });

    test('إرجاع ساعة الهاتف لا يعيد المجان ولا الاشتراك المنتهي', () async {
      final controller = await openAt(DateTime(2027, 1, 20, 10));
      expect(controller.readOnly, isFalse == false);
      now = DateTime(2026, 12, 15, 10);
      await controller.refreshLicense();
      expect(controller.readOnly, isTrue);
      expect(controller.licenseState.today, '2027-01-20');
    });
  });

  test('المستودعات غير متاحة قبل التفعيل', () async {
    final controller = await openController();
    expect(() => controller.settings, throwsStateError);
    expect(() => controller.days, throwsStateError);
  });
}
