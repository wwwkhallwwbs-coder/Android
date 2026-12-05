import 'package:url_launcher/url_launcher.dart';

/// واتساب المطوّر (بصيغة دولية).
const String developerWhatsAppDisplay = '+249993985323';

/// رابط واتساب المباشر: الرقم بلا «+».
final Uri developerWhatsAppUri = Uri.parse('https://wa.me/249993985323');

/// بريد المطوّر.
const String developerEmail = 'www.khallwwbs@gmail.com';

/// رابط البريد مع عنوان مبدئي للرسالة.
final Uri developerEmailUri = Uri(
  scheme: 'mailto',
  path: developerEmail,
  query: 'subject=${Uri.encodeComponent('مخبزك: استفسار')}',
);

/// قناة المطوّر على تلجرام (تحديثات التطبيق وإعلاناته).
const String developerTelegramDisplay = 't.me/makhbzak';

/// رابط القناة المباشر.
final Uri developerTelegramUri = Uri.parse('https://t.me/makhbzak');

/// واتساب المطوّر برسالة جاهزة (مثلاً فيها كود الجهاز عند طلب الاشتراك).
Uri developerWhatsAppMessageUri(String message) =>
    Uri.https('wa.me', '/249993985323', <String, String>{'text': message});

/// بريد المطوّر بعنوان ونص جاهزين.
Uri developerEmailMessageUri({required String subject, required String body}) => Uri(
      scheme: 'mailto',
      path: developerEmail,
      query: 'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}',
    );

/// فتح رابط خارجي (واتساب أو البريد).
///
/// واجهة مجردة ليستبدلها الاختبار ببديل لا يفتح تطبيقاً حقيقياً.
abstract interface class ExternalLinks {
  /// يفتح [uri] في التطبيق المناسب. يرجع false إن تعذّر (لا تطبيق يفتحه).
  Future<bool> open(Uri uri);
}

/// التنفيذ الحقيقي: `url_launcher`، ونطلب تطبيقاً خارجياً لا المتصفح الداخلي.
/// لا نستعمل `canLaunchUrl` لأنه يحتاج تصريحاً في manifest، فنجرّب الفتح مباشرة.
class DeviceExternalLinks implements ExternalLinks {
  const DeviceExternalLinks();

  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}
