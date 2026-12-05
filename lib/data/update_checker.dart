import 'dart:convert';
import 'dart:io';

import '../core/update_check.dart';
import '../core/update_config.dart';

/// يقرأ ملف التحديث بطلب GET واحد على https، بلا أي بيانات من المستخدم.
/// أي فشل (لا إنترنت، مهلة، رد غير 200) يصير [UpdateException] برسالة عربية.
class HttpUpdateChecker implements UpdateChecker {
  const HttpUpdateChecker({
    this.url = updateManifestUrl,
    this.timeout = const Duration(seconds: 8),
  });

  final String url;
  final Duration timeout;

  @override
  bool get isConfigured => url.isNotEmpty;

  @override
  Future<UpdateManifest> fetch() async {
    if (!isConfigured) {
      throw const UpdateException('فحص التحديث غير مفعّل في هذه النسخة');
    }
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = 'makhbazak';
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw const UpdateException('تعذر قراءة ملف التحديث من الخادم');
      }
      final body = await response.transform(utf8.decoder).join().timeout(timeout);
      return parseUpdateManifest(body);
    } on UpdateException {
      rethrow;
    } on Object {
      throw const UpdateException('تعذر الاتصال بالإنترنت');
    } finally {
      client.close(force: true);
    }
  }
}
