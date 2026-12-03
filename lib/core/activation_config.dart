import 'dart:convert';

/// المفتاح العام لرمز التفعيل بصيغة Base64 (32 بايت).
///
/// المفتاح العام ليس سراً، ويوضع في التطبيق ويُرفع مع الكود. أما المفتاح
/// الخاص فيبقى عند المصمم وحده في tools/private/ ولا يدخل المستودع أبداً.
///
/// يُولَّد من صفحة tools/activation_generator.html (أو python3 tools/activation.py
/// keygen). المفتاح هنا أرسله المصمم (2026-12-02)، وتُظهر الصفحة «المفتاح العام
/// المقابل» عند كل إصدار رمز فيجب أن يطابقه. إن لم يطابقه فالمفتاح الذي وُضع
/// هنا ليس العام لمفتاحه الخاص الحالي ولا يقبل التطبيق رموزه.
const String activationPublicKeyBase64 =
    'S7WhjfqtXIFdEwvu/14uewC1eE2pVm9roIm43a0lThg=';

bool get isActivationConfigured => activationPublicKeyBase64.isNotEmpty;

/// المفتاح العام كبايتات، أو null إن لم يُضبط بعد.
List<int>? configuredActivationPublicKey() {
  if (!isActivationConfigured) {
    return null;
  }
  return base64.decode(activationPublicKeyBase64);
}
