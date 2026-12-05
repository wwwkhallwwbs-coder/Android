import 'dart:convert';

/// رقم البناء من نص النسخة مثل `1.0.0+3` ← 3، أو null إن لم يوجد.
/// أندرويد يقارن هذا الرقم وحده عند التحديث.
int? parseBuildNumber(String label) {
  final plus = label.indexOf('+');
  if (plus < 0) {
    return null;
  }
  final number = int.tryParse(label.substring(plus + 1).trim());
  return number != null && number >= 1 ? number : null;
}

/// خطأ في الفحص برسالة عربية تُعرض للمستخدم.
class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// ما في ملف التحديث: آخر رقم بناء واسمه ورابط التنزيل وملاحظات اختيارية.
class UpdateManifest {
  const UpdateManifest({
    required this.build,
    required this.name,
    required this.url,
    this.notes = '',
  });

  final int build;
  final String name;
  final String url;
  final String notes;

  bool isNewerThan(int currentBuild) => build > currentBuild;

  String toJson() => jsonEncode(<String, Object>{
        'build': build,
        'name': name,
        'url': url,
        'notes': notes,
      });
}

/// أكبر حجم مقبول لملف التحديث (حرف).
const int maxManifestChars = 20000;

const int _maxNameChars = 40;
const int _maxNotesChars = 400;

/// يقرأ ملف التحديث ويتحقق منه. أي خلل يرمي [UpdateException].
///
/// الصيغة: `{"build": 2, "name": "1.0.1", "url": "https://...", "notes": "..."}`
/// (`notes` اختياري). الرابط يجب أن يكون https.
UpdateManifest parseUpdateManifest(String text) {
  if (text.length > maxManifestChars) {
    throw const UpdateException('ملف التحديث كبير بصورة غير متوقعة');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const UpdateException('ملف التحديث غير مقروء');
  }
  if (decoded is! Map<String, Object?>) {
    throw const UpdateException('ملف التحديث غير مقروء');
  }
  final build = decoded['build'];
  final name = decoded['name'];
  final url = decoded['url'];
  final notes = decoded['notes'];
  if (build is! int || build < 1) {
    throw const UpdateException('رقم النسخة في ملف التحديث غير صالح');
  }
  if (name is! String || name.trim().isEmpty || name.length > _maxNameChars) {
    throw const UpdateException('اسم النسخة في ملف التحديث غير صالح');
  }
  final uri = url is String ? Uri.tryParse(url) : null;
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw const UpdateException('رابط التنزيل في ملف التحديث غير صالح');
  }
  var cleanNotes = notes is String ? notes.trim() : '';
  if (cleanNotes.length > _maxNotesChars) {
    cleanNotes = cleanNotes.substring(0, _maxNotesChars);
  }
  return UpdateManifest(
    build: build,
    name: name.trim(),
    url: url! as String,
    notes: cleanNotes,
  );
}

/// جالب ملف التحديث (يستبدله الاختبار).
abstract interface class UpdateChecker {
  /// false إن لم يُضبط عنوان الملف: لا فحص ولا عناصر في الواجهة.
  bool get isConfigured;

  /// يجلب الملف ويحلله، أو يرمي [UpdateException].
  Future<UpdateManifest> fetch();
}
