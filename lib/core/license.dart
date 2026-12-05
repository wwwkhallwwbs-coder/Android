/// ترخيص الاستخدام: مجاني حتى نهاية 2026، ثم اشتراك برمز تفعيل له تاريخ انتهاء.
///
/// ثلاث حالات ([LicenseStatus]):
/// - مجاني: حتى [freePeriodEnd] بلا أي رمز.
/// - اشتراك فعّال: رمز موقّع لم يصل تاريخ انتهائه.
/// - منتهٍ: لا مجاني ولا اشتراك. يمنع الإدخال، وتبقى القراءة والتصدير.
///
/// لا خادم، فالتاريخ من ساعة الهاتف، ويحميها [LicenseKeeper] بحارس بسيط:
/// نحفظ أعلى تاريخ شوهد، ولا نقبل ساعة أقدم منه. تغيير الساعة للخلف لا يفيد،
/// وهو حماية جزئية تكتمل لاحقاً بالسيرفر. انظر docs/ACTIVATION.md.
library;

import 'activation.dart';
import 'secret_store.dart';

/// آخر يوم مجاني (شامل). بعده يلزم اشتراك.
const String freePeriodEnd = '2026-12-31';

/// تاريخ هذا الإصدار: ساعة أقدم منه تُعدّ خاطئة.
const String licenseBaseline = '2026-12-04';

/// قبل كم يوماً من الانتهاء يظهر تنبيه «ينتهي قريباً».
const int licenseWarnDays = 7;

/// قيمة بصمة الرمز لجهاز بدأ في الفترة المجانية بلا رمز (العمود NOT NULL).
const String freePeriodCodeHash = 'free-period';

/// مفاتيح التخزين الآمن.
const String licenseValidUntilKey = 'license_valid_until';
const String licenseIssuedKey = 'license_issued';
const String licenseCodeHashKey = 'license_code_hash';
const String licenseLastSeenKey = 'license_last_seen';

enum LicenseStatus { free, active, expired }

/// حالة الترخيص في يوم معيّن.
class LicenseState {
  const LicenseState({
    required this.status,
    required this.today,
    required this.endsOn,
    required this.daysLeft,
  });

  final LicenseStatus status;

  /// اليوم المعتمد `YYYY-MM-DD` بعد حارس الساعة.
  final String today;

  /// آخر يوم صالح (شامل): نهاية المجان أو الاشتراك. للمنتهي: آخر يوم كان صالحاً.
  final String endsOn;

  /// الأيام المتبقية بعد اليوم (0 = اليوم آخر يوم). 0 للمنتهي.
  final int daysLeft;

  bool get canWrite => status != LicenseStatus.expired;
  bool get isExpired => status == LicenseStatus.expired;

  /// قريب الانتهاء (مجاني أو اشتراك) فيستحق تنبيهاً ملوّناً.
  bool get endingSoon => canWrite && daysLeft <= licenseWarnDays;

  @override
  bool operator ==(Object other) =>
      other is LicenseState &&
      other.status == status &&
      other.today == today &&
      other.endsOn == endsOn &&
      other.daysLeft == daysLeft;

  @override
  int get hashCode => Object.hash(status, today, endsOn, daysLeft);
}

/// رمز مرفوض بسبب يخص الترخيص (لا التوقيع): الرسالة تُعرض للمستخدم.
class LicenseException implements Exception {
  const LicenseException(this.message);

  final String message;

  @override
  String toString() => 'LicenseException: $message';
}

DateTime _parse(String isoDate) {
  final parts = isoDate.split('-');
  return DateTime.utc(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
}

String _format(DateTime utc) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-${two(utc.day)}';
}

final RegExp _isoPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// عدد الأيام من [from] إلى [to] (موجب إن كان [to] بعد [from]).
int daysBetween(String from, String to) => _parse(to).difference(_parse(from)).inDays;

/// `20270209` ← `2027-02-09`.
String dashedDate(String compact) =>
    '${compact.substring(0, 4)}-${compact.substring(4, 6)}-${compact.substring(6, 8)}';

String _max(String a, String b) => a.compareTo(b) >= 0 ? a : b;

/// يحسب حالة الترخيص في [today] لاشتراك صالح حتى [validUntil] (أو بلا اشتراك).
/// دالة صرفة بلا تخزين، وهي المرجع المختبَر.
LicenseState evaluateLicense({
  required String today,
  String? validUntil,
  String freeEnd = freePeriodEnd,
}) {
  if (validUntil != null && today.compareTo(validUntil) <= 0) {
    return LicenseState(
      status: LicenseStatus.active,
      today: today,
      endsOn: validUntil,
      daysLeft: daysBetween(today, validUntil),
    );
  }
  if (today.compareTo(freeEnd) <= 0) {
    return LicenseState(
      status: LicenseStatus.free,
      today: today,
      endsOn: freeEnd,
      daysLeft: daysBetween(today, freeEnd),
    );
  }
  return LicenseState(
    status: LicenseStatus.expired,
    today: today,
    endsOn: validUntil == null ? freeEnd : _max(validUntil, freeEnd),
    daysLeft: 0,
  );
}

/// يحفظ ما يلزم للترخيص في [SecretStore] ويطبّق عليه حارس الساعة.
class LicenseKeeper {
  LicenseKeeper(this._store, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final SecretStore _store;
  final DateTime Function() _clock;

  Future<String?> _readDate(String key) async {
    final value = await _store.read(key);
    return (value != null && _isoPattern.hasMatch(value)) ? value : null;
  }

  /// تاريخ اليوم من الساعة كما يراه المستخدم (محلي، لا UTC).
  String get clockToday {
    final now = _clock();
    return _format(DateTime.utc(now.year, now.month, now.day));
  }

  /// أعلى تاريخ شوهد بعد تحديثه بساعة اليوم. لا ينزل أبداً إلا برمز أحدث ([grant]).
  Future<String> _advanceLastSeen(String today) async {
    final stored = await _readDate(licenseLastSeenKey);
    final lastSeen = _max(stored ?? licenseBaseline, licenseBaseline);
    final candidate = _max(lastSeen, today);
    if (candidate != stored) {
      await _store.write(licenseLastSeenKey, candidate);
    }
    return candidate;
  }

  /// حالة الترخيص الآن.
  Future<LicenseState> current() async {
    final today = clockToday;
    final lastSeen = await _advanceLastSeen(today);
    final effective = _max(today, lastSeen);
    return evaluateLicense(
      today: effective,
      validUntil: await _readDate(licenseValidUntilKey),
    );
  }

  /// بصمة آخر رمز مقبول، أو null إن لم يُدخَل رمز (مجاني فقط).
  Future<String?> codeHash() => _store.read(licenseCodeHashKey);

  /// يقبل رمزاً سليم التوقيع ومربوطاً بهذا الجهاز ويسجّل اشتراكه.
  ///
  /// يرفع [LicenseException] إن كان الرمز مُدخَلاً من قبل، أو أقدم من رمز سبق
  /// قبوله (يمنع إعادة استعمال رمز قديم بعد إرجاع الساعة)، أو منتهياً.
  /// الرمز الأحدث يخفض «أعلى تاريخ شوهد» إلى تاريخ إصداره إن كان أكبر منه، فيُصلح
  /// حالة ساعة خاطئة للأمام ثم صُحِّحت.
  Future<LicenseState> grant(ActivationInfo info, String codeHash) async {
    final issued = dashedDate(info.issued);
    final validUntil = info.validUntil == null ? freePeriodEnd : dashedDate(info.validUntil!);

    final lastHash = await _store.read(licenseCodeHashKey);
    if (lastHash == codeHash) {
      throw const LicenseException('هذا الرمز مُدخَل من قبل على هذا الجهاز.');
    }
    final lastIssued = await _readDate(licenseIssuedKey);
    if (lastIssued != null && issued.compareTo(lastIssued) < 0) {
      throw const LicenseException(
        'هذا الرمز أقدم من رمز سبق إدخاله. استعمل أحدث رمز أرسله لك المطور.',
      );
    }

    final today = clockToday;
    final stored = await _readDate(licenseLastSeenKey);
    var lastSeen = _max(stored ?? licenseBaseline, licenseBaseline);
    if (issued.compareTo(lastSeen) < 0) {
      lastSeen = _max(issued, licenseBaseline);
    }
    final effective = _max(today, lastSeen);
    if (validUntil.compareTo(effective) < 0) {
      throw const LicenseException('انتهت صلاحية هذا الرمز. اطلب من المطور رمز تجديد.');
    }

    await _store.write(licenseValidUntilKey, validUntil);
    await _store.write(licenseIssuedKey, issued);
    await _store.write(licenseCodeHashKey, codeHash);
    await _store.write(licenseLastSeenKey, lastSeen);
    return current();
  }
}
