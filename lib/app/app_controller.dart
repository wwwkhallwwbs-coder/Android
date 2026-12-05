import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../core/activation.dart';
import '../core/license.dart';
import '../core/pin_service.dart';
import '../core/privacy.dart';
import '../core/secret_store.dart';
import '../core/update_check.dart';
import '../data/account_repository.dart';
import '../data/day_repository.dart';
import '../data/distribution_repository.dart';
import '../data/expense_repository.dart';
import '../data/export_repository.dart';
import '../data/history_repository.dart';
import '../data/device_repository.dart';
import '../data/models.dart';
import '../data/settings_repository.dart';
import '../data/remittance_repository.dart';
import '../data/stock_repository.dart';
import '../data/update_checker.dart';
import '../data/util.dart';
import '../features/update/update_controller.dart';
import 'diagnostics.dart';

/// مراحل التطبيق عند الفتح:
/// موافقة على الخصوصية ← (تفعيل: فقط بعد انتهاء الفترة المجانية) ← بيانات المخبز
/// والوكيل ← إنشاء PIN ← (قفل / مفتوح). الجهاز المنتهي ترخيصه يفتح للقراءة فقط.
enum AppStage { needsConsent, needsActivation, needsSetup, needsPin, locked, unlocked }

/// مفتاح كود الجهاز في [SecretStore].
const String deviceCodeKey = 'device_code';

/// رسالة موحدة لأي رمز مرفوض، فلا نكشف السبب لمن يجرّب.
const String invalidActivationMessage = 'الرمز غير صالح لهذا الجهاز';

/// حالة التطبيق: التفعيل والجهاز وقفل PIN. الشاشات تستدعيه ولا تلمس القاعدة.
class AppController extends ChangeNotifier {
  AppController._({
    required this.db,
    required this.secrets,
    required this.activationPublicKey,
    DateTime Function()? clock,
    UpdateChecker? updateChecker,
  })  : devices = DeviceRepository(db),
        pin = PinService(secrets, clock: clock),
        license = LicenseKeeper(secrets, clock: clock),
        updates = UpdateController(
          checker: updateChecker ?? const HttpUpdateChecker(),
          secrets: secrets,
          currentBuild: parseBuildNumber(appBuildLabel) ?? 0,
          clock: clock,
        );

  /// يجهّز المتحكم ويقرأ حالة الجهاز المحفوظة.
  static Future<AppController> open({
    required Database db,
    required SecretStore secrets,
    required List<int>? activationPublicKey,
    DateTime Function()? clock,
    UpdateChecker? updateChecker,
  }) async {
    final controller = AppController._(
      db: db,
      secrets: secrets,
      activationPublicKey: activationPublicKey,
      clock: clock,
      updateChecker: updateChecker,
    );
    await controller._load();
    return controller;
  }

  final Database db;
  final SecretStore secrets;

  /// المفتاح العام للتفعيل، أو null إن لم يُضبط في التطبيق بعد.
  final List<int>? activationPublicKey;
  final DeviceRepository devices;
  final PinService pin;

  /// الترخيص: مجاني حتى نهاية 2026 ثم اشتراك برمز بتاريخ انتهاء.
  final LicenseKeeper license;

  /// فحص التحديث (اختياري، يعمل فقط إن ضُبط عنوان الملف في `update_config.dart`).
  final UpdateController updates;

  /// حالة الترخيص الحالية (تُحدَّث عند الفتح وبعد كل رمز وعند [refreshLicense]).
  late LicenseState licenseState;

  late String deviceCode;
  DeviceInfo? device;
  String? bakeryName;
  bool _hasPin = false;
  bool _unlocked = false;
  DateTime? _consentAt;

  Future<void> _load() async {
    var code = await runStage(
      'قراءة كود الجهاز من التخزين الآمن',
      () => secrets.read(deviceCodeKey),
    );
    if (code == null) {
      code = generateDeviceCode();
      final fresh = code;
      await runStage(
        'حفظ كود الجهاز في التخزين الآمن',
        () => secrets.write(deviceCodeKey, fresh),
      );
    }
    deviceCode = code;
    _consentAt = parsePrivacyConsent(
      await runStage(
        'قراءة موافقة الخصوصية',
        () => secrets.read(privacyConsentKey),
      ),
    );
    licenseState = await runStage('قراءة حالة الترخيص', license.current);
    await _applyWriteGate();
    device = await runStage('قراءة بيانات الجهاز', devices.current);
    _hasPin = await runStage('قراءة حالة رمز PIN', pin.isSet);
    await runStage('قراءة اسم المخبز', _loadBakeryName);
  }

  Future<void> _loadBakeryName() async {
    final bakeryId = device?.bakeryId;
    if (bakeryId == null) {
      bakeryName = null;
      return;
    }
    final rows = await db.query(
      'bakeries',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [bakeryId],
      limit: 1,
    );
    bakeryName = rows.isEmpty ? null : rows.first['name'] as String?;
  }

  /// وقت موافقة المستخدم على نص الخصوصية الحالي، أو null إن لم يوافق.
  DateTime? get privacyConsentAt => _consentAt;

  /// يحفظ موافقة المستخدم على نص الخصوصية وإخلاء المسؤولية ويكمل التطبيق.
  Future<void> acceptPrivacy({DateTime? now}) async {
    final time = now ?? DateTime.now();
    await secrets.write(privacyConsentKey, privacyConsentRecord(time));
    _consentAt = time;
    notifyListeners();
  }

  AppStage get stage {
    if (_consentAt == null) {
      return AppStage.needsConsent;
    }
    if (device == null) {
      // في الفترة المجانية يبدأ المستخدم بلا رمز؛ بعدها يلزمه رمز اشتراك.
      return licenseState.canWrite ? AppStage.needsSetup : AppStage.needsActivation;
    }
    if (!_hasPin) {
      return AppStage.needsPin;
    }
    return _unlocked ? AppStage.unlocked : AppStage.locked;
  }

  /// يتحقق من رمز التفعيل. يرجع رسالة الخطأ، أو null عند النجاح.
  Future<String?> submitActivationCode(String code) async {
    final key = activationPublicKey;
    if (key == null) {
      return 'التفعيل غير مُهيّأ في هذه النسخة. تواصل مع المصمم.';
    }
    try {
      final info = await verifyActivationCode(
        code: code,
        deviceCode: deviceCode,
        publicKey: key,
      );
      if (info.role != 'agent') {
        return 'هذا الرمز لتطبيق المالك، وهو غير متاح في هذه النسخة.';
      }
      licenseState = await license.grant(info, await activationCodeHash(code));
      await _applyWriteGate();
      notifyListeners();
      return null;
    } on ActivationException {
      return invalidActivationMessage;
    } on LicenseException catch (e) {
      return e.message;
    }
  }

  @override
  void dispose() {
    updates.dispose();
    super.dispose();
  }

  /// الجهاز في وضع القراءة فقط: انتهى المجان أو الاشتراك.
  bool get readOnly => licenseState.isExpired;

  /// يعيد حساب الترخيص (عند الرجوع للتطبيق ومرور الوقت)، ويُبلّغ إن تغيّر.
  Future<void> refreshLicense() async {
    final next = await license.current();
    if (next == licenseState) {
      return;
    }
    licenseState = next;
    await _applyWriteGate();
    notifyListeners();
  }

  /// حماية إضافية: عند انتهاء الترخيص تُغلق الكتابة في القاعدة نفسها
  /// (`PRAGMA query_only`)، فلا يكتب أي مسار بالخطأ. الواجهة لا تعرض إدخالاً أصلاً.
  Future<void> _applyWriteGate() async {
    try {
      await db.execute('PRAGMA query_only = ${licenseState.canWrite ? 'OFF' : 'ON'}');
    } on Object {
      // أفضل جهد: الحماية الأساسية في الواجهة، وهذه طبقة ثانية.
    }
  }

  /// يكمل التفعيل: ينشئ المخبز والوكيل والجهاز في القاعدة.
  ///
  /// بداية الوكيل في المخبز تُضبط على أول الشهر الحالي، فيمكن إدخال أيام سابقة
  /// من هذا الشهر (لا يُنشأ يوم قبل هذا التاريخ).
  Future<void> completeSetup({
    required String bakeryName,
    required String agentName,
    String? phone,
    DateTime? now,
  }) async {
    if (!licenseState.canWrite) {
      throw StateError('لم يتم التحقق من رمز التفعيل بعد');
    }
    final bakery = bakeryName.trim();
    final agent = agentName.trim();
    if (bakery.isEmpty || agent.isEmpty) {
      throw ArgumentError('اسم المخبز واسم الوكيل مطلوبان');
    }
    final time = now ?? DateTime.now();
    final phoneText = phone?.trim();
    device = await devices.activateAsAgent(
      codeHash: await license.codeHash() ?? freePeriodCodeHash,
      bakeryName: bakery,
      agentName: agent,
      agentPhone: (phoneText == null || phoneText.isEmpty) ? null : phoneText,
      startedAt: formatDate(DateTime(time.year, time.month, 1)),
      now: time,
    );
    await _loadBakeryName();
    notifyListeners();
  }

  /// ينشئ رمز PIN ويفتح التطبيق.
  Future<void> createPin(String value) async {
    await pin.setPin(value);
    _hasPin = true;
    _unlocked = true;
    notifyListeners();
  }

  /// يفحص PIN، وعند النجاح يفتح التطبيق.
  Future<PinCheck> unlock(String value) async {
    final result = await pin.check(value);
    if (result.isOk) {
      await refreshLicense();
      _unlocked = true;
      notifyListeners();
    }
    return result;
  }

  void lock() {
    if (_unlocked) {
      _unlocked = false;
      notifyListeners();
    }
  }

  DeviceInfo _activatedDevice() {
    final info = device;
    if (info == null || info.bakeryId == null || info.agentId == null) {
      throw StateError('الجهاز غير مُفعَّل');
    }
    return info;
  }

  SettingsRepository get settings {
    final info = _activatedDevice();
    return SettingsRepository(
      db,
      bakeryId: info.bakeryId!,
      deviceId: info.id,
    );
  }

  DistributionRepository get distribution {
    final info = _activatedDevice();
    return DistributionRepository(
      db,
      bakeryId: info.bakeryId!,
      deviceId: info.id,
    );
  }

  ExpenseRepository get expenses {
    final info = _activatedDevice();
    return ExpenseRepository(
      db,
      bakeryId: info.bakeryId!,
      agentId: info.agentId!,
      deviceId: info.id,
    );
  }

  AccountRepository get accounts {
    final info = _activatedDevice();
    return AccountRepository(
      db,
      bakeryId: info.bakeryId!,
      deviceId: info.id,
    );
  }

  /// تجهيز نسخة البيانات للتصدير (للقراءة فقط، يعمل بعد انتهاء الاشتراك أيضاً).
  ExportRepository get exporter {
    final info = _activatedDevice();
    return ExportRepository(db, bakeryId: info.bakeryId!);
  }

  HistoryRepository get history {
    final info = _activatedDevice();
    return HistoryRepository(
      db,
      bakeryId: info.bakeryId!,
      agentId: info.agentId!,
      deviceId: info.id,
    );
  }

  RemittanceRepository get remittances {
    final info = _activatedDevice();
    return RemittanceRepository(
      db,
      bakeryId: info.bakeryId!,
      deviceId: info.id,
    );
  }

  StockRepository get stock {
    final info = _activatedDevice();
    return StockRepository(
      db,
      bakeryId: info.bakeryId!,
      deviceId: info.id,
    );
  }

  DayRepository get days {
    final info = _activatedDevice();
    return DayRepository(
      db,
      bakeryId: info.bakeryId!,
      agentId: info.agentId!,
      deviceId: info.id,
    );
  }
}
