import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/util.dart';

/// صور إشعارات التحويل: اختيار الصورة وحفظها على الجهاز، وعرضها.
///
/// الصورة تُختار من المعرض فقط (لا كاميرا: فتحها لم يعمل على الأجهزة، والمستخدم
/// يلتقط الإشعار بتطبيق البنك أو الكاميرا ثم يختاره من المعرض).
/// واجهة مجردة ليستبدلها الاختبار ببديل لا يلمس المعرض ولا الملفات.
abstract class ReceiptPhotos {
  /// يختار صورة من المعرض ويحفظ نسخة دائمة منها، ويرجع مسارها،
  /// أو null إن ألغى المستخدم.
  Future<String?> pick();

  /// الصورة المحفوظة في [path]: مصغّرة مربعة إن حُدد [size]، وإلا بكامل العرض.
  Widget image(String path, {double? size});
}

/// التنفيذ الحقيقي: `image_picker` (المعرض فقط)، والنسخ إلى مجلد التطبيق الدائم
/// (الملف المؤقت الذي يرجعه المنتقي قد يُمسح).
class DeviceReceiptPhotos implements ReceiptPhotos {
  DeviceReceiptPhotos({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> pick() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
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
