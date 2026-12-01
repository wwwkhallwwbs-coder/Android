import 'package:flutter/foundation.dart';

/// ما يحتاجه الشريط السفلي من متحكم أي شاشة يومية (الإنتاج والتوزيع والمصروفات
/// والمخزون): قراءة تاريخها المعروض، وتحميل تاريخ آخر، وتحديث صامت.
///
/// بهذا يبقى التاريخ مشتركاً بين الأقسام: ينتقل الوكيل إلى يوم سابق في قسم
/// فيجد القسم الآخر على اليوم نفسه، وتتحدث الأرقام التي غيّرها قسم آخر.
abstract interface class DayScreenController implements Listenable {
  /// التاريخ المعروض `YYYY-MM-DD` (فارغ قبل أول تحميل).
  String get date;

  /// يضبط التاريخ قبل أول تحميل، فيُحمَّل هو بدل اليوم.
  set date(String value);

  /// يحمّل [targetDate] (أو اليوم المعروض) مع شاشة التحميل.
  Future<void> load([String? targetDate]);

  /// يعيد قراءة اليوم المعروض بصمت: بلا شاشة تحميل فلا يضيع موضع التمرير.
  Future<void> refresh();
}

/// يعرض [wanted] في [controller]: تحميل إن اختلف التاريخ، وإلا تحديث صامت.
Future<void> showDateIn(DayScreenController controller, String? wanted) {
  if (wanted == null || controller.date.isEmpty || wanted == controller.date) {
    return controller.refresh();
  }
  return controller.load(wanted);
}
