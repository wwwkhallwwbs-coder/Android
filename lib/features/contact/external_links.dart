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
