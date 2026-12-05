import 'package:flutter/foundation.dart';

import '../../core/secret_store.dart';
import '../../core/update_check.dart';

/// حالة فحص التحديث.
enum UpdateStatus { idle, checking, upToDate, available, failed }

/// مفاتيح التخزين: التحقق التلقائي ('0' يوقفه)، آخر فحص ناجح، آخر ملف تحديث وُجد.
const String updateAutoKey = 'update_auto';
const String updateLastCheckKey = 'update_last_check';
const String updateFoundKey = 'update_found';

/// أقل فاصل بين فحصين تلقائيين.
const Duration autoCheckEvery = Duration(hours: 24);

/// فحص التحديث: يوازن رقم البناء الحالي بما في ملف التحديث، ويتذكر ما وجده
/// فيبقى الشريط ظاهراً بعد إعادة التشغيل حتى بلا إنترنت. لا يرمي أخطاء للواجهة،
/// وكل فشل رسالة في [error]. التنزيل والتثبيت بيد المستخدم دائماً.
class UpdateController extends ChangeNotifier {
  UpdateController({
    required this.checker,
    required this.secrets,
    required this.currentBuild,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final UpdateChecker checker;
  final SecretStore secrets;
  final int currentBuild;
  final DateTime Function() _clock;

  UpdateStatus status = UpdateStatus.idle;

  /// النسخة الأحدث المتاحة، أو null.
  UpdateManifest? manifest;

  /// سبب آخر فشل، أو null.
  String? error;

  /// التحقق التلقائي مرة كل يوم (يختاره المستخدم من شاشة التحديثات).
  bool autoEnabled = true;

  DateTime? lastChecked;
  bool _loaded = false;

  bool get isConfigured => checker.isConfigured;
  bool get isChecking => status == UpdateStatus.checking;
  bool get hasUpdate => manifest != null;

  Future<void> load() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    try {
      autoEnabled = (await secrets.read(updateAutoKey)) != '0';
      lastChecked = DateTime.tryParse(await secrets.read(updateLastCheckKey) ?? '');
      final found = await secrets.read(updateFoundKey);
      if (found != null) {
        try {
          final saved = parseUpdateManifest(found);
          if (saved.isNewerThan(currentBuild)) {
            manifest = saved;
            status = UpdateStatus.available;
          } else {
            await secrets.delete(updateFoundKey);
          }
        } on UpdateException {
          await secrets.delete(updateFoundKey);
        }
      }
    } on Object {
      // التخزين أفضل جهد: الفحص يعمل بالقيم الافتراضية.
    }
    notifyListeners();
  }

  /// عند فتح التطبيق وعند الرجوع إليه: يفحص إن كان مفعّلاً ومضى يوم على آخر فحص.
  Future<void> autoCheck() async {
    await load();
    if (!isConfigured || !autoEnabled || isChecking) {
      return;
    }
    final last = lastChecked;
    if (last != null) {
      final age = _clock().toUtc().difference(last);
      if (!age.isNegative && age < autoCheckEvery) {
        return;
      }
    }
    await check();
  }

  /// فحص الآن (زر «تحقق الآن»).
  Future<void> check() async {
    await load();
    if (!isConfigured || isChecking) {
      return;
    }
    status = UpdateStatus.checking;
    error = null;
    notifyListeners();
    var succeeded = false;
    try {
      final found = await checker.fetch();
      succeeded = true;
      if (found.isNewerThan(currentBuild)) {
        manifest = found;
        status = UpdateStatus.available;
        await _remember(() => secrets.write(updateFoundKey, found.toJson()));
      } else {
        manifest = null;
        status = UpdateStatus.upToDate;
        await _remember(() => secrets.delete(updateFoundKey));
      }
    } on UpdateException catch (e) {
      error = e.message;
      // ما وُجد سابقاً يبقى ظاهراً؛ وإلا فالحالة «فشل».
      status = manifest != null ? UpdateStatus.available : UpdateStatus.failed;
    }
    if (succeeded) {
      final now = _clock().toUtc();
      lastChecked = now;
      await _remember(() => secrets.write(updateLastCheckKey, now.toIso8601String()));
    }
    notifyListeners();
  }

  Future<void> setAutoEnabled(bool value) async {
    autoEnabled = value;
    notifyListeners();
    await _remember(() => secrets.write(updateAutoKey, value ? '1' : '0'));
  }

  Future<void> _remember(Future<void> Function() write) async {
    try {
      await write();
    } on Object {
      // التخزين أفضل جهد.
    }
  }
}
