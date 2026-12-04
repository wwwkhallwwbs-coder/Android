/// موافقة المستخدم على نص الخصوصية وإخلاء المسؤولية.
///
/// تُحفظ في التخزين الآمن (لا في قاعدة البيانات) لأنها تُطلب قبل التفعيل وقبل
/// وجود أي صف للجهاز. القيمة المحفوظة `<رقم النسخة>|<وقت الموافقة>`.
library;

/// رقم نسخة النص. يُرفع عند أي تغيير جوهري في النص فتُطلب الموافقة من جديد.
const int privacyPolicyVersion = 1;

/// مفتاح الموافقة في التخزين الآمن.
const String privacyConsentKey = 'privacy_consent';

/// القيمة التي تُحفظ عند الموافقة في [now].
String privacyConsentRecord(DateTime now) {
  return '$privacyPolicyVersion|${now.toUtc().toIso8601String()}';
}

/// وقت الموافقة إن كانت المحفوظة [stored] على النسخة الحالية من النص، وإلا null
/// (لا موافقة، أو موافقة على نسخة أقدم، أو قيمة تالفة).
DateTime? parsePrivacyConsent(String? stored) {
  if (stored == null) {
    return null;
  }
  final parts = stored.split('|');
  if (parts.length != 2 || int.tryParse(parts[0]) != privacyPolicyVersion) {
    return null;
  }
  return DateTime.tryParse(parts[1]);
}
