import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// ملف جاهز للمشاركة.
class ExportFile {
  const ExportFile({required this.name, required this.mimeType, required this.content});

  final String name;
  final String mimeType;
  final String content;
}

/// مشاركة الملفات (واتساب، بريد، حفظ في «الملفات»…).
///
/// واجهة مجردة ليستبدلها الاختبار ببديل لا يفتح شاشة المشاركة.
abstract interface class DataSharer {
  Future<void> share(List<ExportFile> files, {required String subject});
}

/// التنفيذ الحقيقي: يكتب الملفات في مجلد مؤقت ثم يفتح شاشة المشاركة في أندرويد.
class DeviceDataSharer implements DataSharer {
  const DeviceDataSharer();

  @override
  Future<void> share(List<ExportFile> files, {required String subject}) async {
    final dir = await getTemporaryDirectory();
    final shared = <XFile>[];
    for (final file in files) {
      final target = File('${dir.path}${Platform.pathSeparator}${file.name}');
      await target.writeAsString(file.content, flush: true);
      shared.add(XFile(target.path, mimeType: file.mimeType, name: file.name));
    }
    await Share.shareXFiles(shared, subject: subject);
  }
}
