/// نصوص وأرقام العرض بالعربية (الأرقام بالصيغة الغربية 9,040 كما في التصميم).

/// تجميع الآلاف بفاصلة: 9040 ← 9,040 ، -86000 ← -86,000.
String formatThousands(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}

/// السطر تحت المجموع الكلي في شاشة الإنتاج.
String productionDiffLabel(int diff) {
  if (diff > 0) {
    return 'إنتاج اليوم زائد عن القطعية بـ ${formatThousands(diff)} عيشة';
  }
  if (diff < 0) {
    return 'إنتاج اليوم ناقص عن القطعية بـ ${formatThousands(-diff)} عيشة';
  }
  return 'إنتاج اليوم مطابق للمفروض';
}

/// تنبيه فرق البنكجي (يظهر فقط إذا اختلفت التوريدة عن المطلوب).
String bankajiDiffLabel(int diff) {
  if (diff == 0) {
    return '';
  }
  if (diff > 0) {
    return 'تنبيه: على البنكجي فرق ${formatThousands(diff)}';
  }
  return 'تنبيه: البنكجي ورَّد زيادة ${formatThousands(-diff)}';
}

/// المتوسط للجوال: عدد صحيح إن لم يكن فيه كسر (904)، وإلا بخانة عشرية واحدة (903.5).
String formatAverage(double value) {
  final rounded = (value * 10).round() / 10;
  if (rounded == rounded.roundToDouble()) {
    return formatThousands(rounded.round());
  }
  return rounded.toStringAsFixed(1);
}

const List<String> _weekdaysAr = [
  'الإثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

const List<String> _monthsAr = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

final RegExp _isoDateParts = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// التاريخ بالعربية كما في التصميم: `2026-11-19` ← «الخميس 19 نوفمبر 2026».
/// الأرقام غربية. نص غير صالح يرجع كما هو.
String arabicDateLabel(String isoDate) {
  final match = _isoDateParts.firstMatch(isoDate);
  if (match == null) {
    return isoDate;
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return isoDate;
  }
  final weekday = DateTime.utc(year, month, day).weekday;
  return '${_weekdaysAr[weekday - 1]} $day ${_monthsAr[month - 1]} $year';
}

/// التاريخ الكامل بلا اسم اليوم: `2026-12-31` ← «31 ديسمبر 2026». نص غير صالح يرجع كما هو.
String arabicFullDate(String isoDate) {
  final match = _isoDateParts.firstMatch(isoDate);
  if (match == null) {
    return isoDate;
  }
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return isoDate;
  }
  return '$day ${_monthsAr[month - 1]} ${int.parse(match.group(1)!)}';
}

/// الأيام المتبقية بعبارة تامة: «اليوم آخر يوم» «باقي يوم واحد» «باقي 5 أيام».
String daysLeftLabel(int days) {
  if (days <= 0) {
    return 'اليوم آخر يوم';
  }
  if (days == 1) {
    return 'باقي يوم واحد';
  }
  return 'باقي ${daysCountLabel(days)}';
}

/// الشهر بالعربية كما في التصميم: `2026-11` ← «نوفمبر 2026». نص غير صالح يرجع كما هو.
String arabicMonthLabel(String month) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(month);
  if (match == null) {
    return month;
  }
  final number = int.parse(match.group(2)!);
  if (number < 1 || number > 12) {
    return month;
  }
  return '${_monthsAr[number - 1]} ${match.group(1)}';
}

/// اليوم والشهر دون السنة: `2026-11-18` ← «18 نوفمبر». نص غير صالح يرجع كما هو.
String arabicDayMonthLabel(String isoDate) {
  final match = _isoDateParts.firstMatch(isoDate);
  if (match == null) {
    return isoDate;
  }
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return isoDate;
  }
  return '$day ${_monthsAr[month - 1]}';
}

/// اسم اليوم من الأسبوع: `2026-11-18` ← «الأربعاء». نص غير صالح يرجع كما هو.
String arabicWeekdayLabel(String isoDate) {
  final match = _isoDateParts.firstMatch(isoDate);
  if (match == null) {
    return isoDate;
  }
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return isoDate;
  }
  final weekday = DateTime.utc(int.parse(match.group(1)!), month, day).weekday;
  return _weekdaysAr[weekday - 1];
}

/// عدد الأيام مع المعدود: «5 أيام» (من 3 إلى 10)، وغير ذلك «يوم» (1 يوم، 2 يوم، 11 يوم).
String daysCountLabel(int count) {
  final isFew = count >= 3 && count <= 10;
  return '$count ${isFew ? 'أيام' : 'يوم'}';
}

/// عدد الجوالات مع المعدود: «1 جوال» «2 جوال» «3 جوالات» … «10 جوالات» «11 جوال».
String sacksCountLabel(int count) {
  final isFew = count >= 3 && count <= 10;
  return '$count ${isFew ? 'جوالات' : 'جوال'}';
}

/// كمية بكسر اختياري: 48 أو 33.5 أو 6.25 (خانتان عشريتان على الأكثر).
String formatQuantity(double value) {
  final hundredths = (value * 100).round();
  final negative = hundredths < 0;
  final absolute = hundredths.abs();
  var text = formatThousands(absolute ~/ 100);
  final cents = absolute % 100;
  if (cents != 0) {
    var fraction = cents.toString().padLeft(2, '0');
    if (fraction.endsWith('0')) {
      fraction = fraction.substring(0, 1);
    }
    text = '$text.$fraction';
  }
  return negative ? '-$text' : text;
}

/// تنبيه الخميرة: المتبقي الفعلي أقل من المحسوب، والفرق [packs] باكو.
String yeastShortfallMessage(double packs) => 'العجانين عشقو ب ${formatQuantity(packs)} باكو';

/// المتبقي الفعلي أكثر من المحسوب (غالباً وارد لم يُسجَّل).
String yeastSurplusMessage(double packs) =>
    'المتبقي الفعلي أكثر من المحسوب بـ ${formatQuantity(packs)} باكو. راجع الوارد.';

/// سطر شرح «المستخدم» من الخميرة: عدد العجنات × الخميرة لكل عجنة.
String yeastUsedNote(int batches, double perBatch) =>
    'المستخدم تلقائي: $batches عجنة × ${formatQuantity(perBatch)} باكو';

/// «7 بنود»: من 3 إلى 10 بنود، وغير ذلك «بند» (1 بند، 2 بند، 11 بند).
String itemsCountLabel(int count) {
  final isFew = count >= 3 && count <= 10;
  return '$count ${isFew ? 'بنود' : 'بند'}';
}

const List<String> _ordinalsAr = [
  'الأول',
  'الثاني',
  'الثالث',
  'الرابع',
  'الخامس',
  'السادس',
  'السابع',
  'الثامن',
  'التاسع',
  'العاشر',
];

/// الاسم المبدئي لموزع جديد: «الموزع الأول» … «الموزع العاشر»، ثم «موزع 11».
/// يغيّره الوكيل بالضغط على الاسم.
String defaultDistributorName(int n) {
  if (n >= 1 && n <= _ordinalsAr.length) {
    return 'الموزع ${_ordinalsAr[n - 1]}';
  }
  return 'موزع $n';
}
