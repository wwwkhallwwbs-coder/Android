import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/util.dart';

/// من أين تؤخذ صورة إشعار التحويل البنكي.
enum ReceiptSource { camera, gallery }

/// صور إشعارات التحويل: اختيار الصورة وحفظها على الجهاز، وعرضها.
///
/// واجهة مجردة ليستبدلها الاختبار ببديل لا يلمس الكاميرا ولا الملفات.
abstract class ReceiptPhotos {
  /// يلتقط صورة أو يختارها من المعرض ويحفظ نسخة دائمة منها، ويرجع مسارها،
  /// أو null إن ألغى المستخدم.
  Future<String?> pick(ReceiptSource source);

  /// الصورة المحفوظة في [path]: مصغّرة مربعة إن حُدد [size]، وإلا بكامل العرض.
  Widget image(String path, {double? size});
}

/// التنفيذ الحقيقي: `image_picker` للالتقاط، والنسخ إلى مجلد التطبيق الدائم
/// (الملف المؤقت الذي يرجعه المنتقي قد يُمسح).
class DeviceReceiptPhotos implements ReceiptPhotos {
  DeviceReceiptPhotos({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> pick(ReceiptSource source) async {
    final picked = await _picker.pickImage(
      source: source == ReceiptSource.camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 75,
    );
    if (picked == null) {
      return null;
    }
    final base = await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(base.path, 'receipts'));
    await folder.create(recursive: true);
    final target = p.join(folder.path, '${newId()}.jpg');
    await File(picked.path).copy(target);
    return target;
  }

  @override
  Widget image(String path, {double? size}) {
    final broken = Icon(Icons.broken_image_outlined, size: size ?? 48);
    return Image.file(
      File(path),
      width: size,
      height: size,
      fit: size == null ? BoxFit.contain : BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => broken,
    );
  }
}
