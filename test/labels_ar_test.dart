import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/labels_ar.dart';

void main() {
  group('arabicDateLabel', () {
    test('يطابق التصميم: الخميس 19 نوفمبر 2026', () {
      expect(arabicDateLabel('2026-11-19'), 'الخميس 19 نوفمبر 2026');
    });

    test('أيام الأسبوع والأشهر الأخرى، وتُحذف الصفر من اليوم', () {
      expect(arabicDateLabel('2026-11-24'), 'الثلاثاء 24 نوفمبر 2026');
      expect(arabicDateLabel('2026-11-21'), 'السبت 21 نوفمبر 2026');
      expect(arabicDateLabel('2026-01-05'), 'الإثنين 5 يناير 2026');
      expect(arabicDateLabel('2026-12-31'), 'الخميس 31 ديسمبر 2026');
    });

    test('نص غير صالح يرجع كما هو', () {
      expect(arabicDateLabel('بلا تاريخ'), 'بلا تاريخ');
      expect(arabicDateLabel('2026-13-01'), '2026-13-01');
      expect(arabicDateLabel('2026-11-00'), '2026-11-00');
    });
  });

  test('sacksCountLabel', () {
    expect(sacksCountLabel(1), '1 جوال');
    expect(sacksCountLabel(2), '2 جوال');
    expect(sacksCountLabel(3), '3 جوالات');
    expect(sacksCountLabel(10), '10 جوالات');
    expect(sacksCountLabel(11), '11 جوال');
  });

  test('formatQuantity', () {
    expect(formatQuantity(0), '0');
    expect(formatQuantity(48), '48');
    expect(formatQuantity(33.5), '33.5');
    expect(formatQuantity(6.25), '6.25');
    expect(formatQuantity(2000), '2,000');
    expect(formatQuantity(1234.5), '1,234.5');
    expect(formatQuantity(0.333), '0.33');
    expect(formatQuantity(-0.5), '-0.5');
  });

  test('itemsCountLabel', () {
    expect(itemsCountLabel(0), '0 بند');
    expect(itemsCountLabel(1), '1 بند');
    expect(itemsCountLabel(2), '2 بند');
    expect(itemsCountLabel(7), '7 بنود');
    expect(itemsCountLabel(11), '11 بند');
  });

  test('defaultDistributorName', () {
    expect(defaultDistributorName(1), 'الموزع الأول');
    expect(defaultDistributorName(2), 'الموزع الثاني');
    expect(defaultDistributorName(10), 'الموزع العاشر');
    expect(defaultDistributorName(11), 'موزع 11');
  });

  group('الأيام السابقة', () {
    test('الشهر واليوم واسم اليوم بالعربية', () {
      expect(arabicMonthLabel('2026-11'), 'نوفمبر 2026');
      expect(arabicMonthLabel('2026-01'), 'يناير 2026');
      expect(arabicMonthLabel('2026-13'), '2026-13');
      expect(arabicMonthLabel('غير صالح'), 'غير صالح');
      expect(arabicDayMonthLabel('2026-11-18'), '18 نوفمبر');
      expect(arabicDayMonthLabel('2026-11-18x'), '2026-11-18x');
      // 18 نوفمبر 2026 الأربعاء، و14 نوفمبر 2026 السبت.
      expect(arabicWeekdayLabel('2026-11-18'), 'الأربعاء');
      expect(arabicWeekdayLabel('2026-11-14'), 'السبت');
      expect(arabicWeekdayLabel('غير صالح'), 'غير صالح');
    });

    test('عدد الأيام مع المعدود', () {
      expect(daysCountLabel(1), '1 يوم');
      expect(daysCountLabel(2), '2 يوم');
      expect(daysCountLabel(3), '3 أيام');
      expect(daysCountLabel(5), '5 أيام');
      expect(daysCountLabel(10), '10 أيام');
      expect(daysCountLabel(11), '11 يوم');
    });
  });

  group('نصوص الخميرة', () {
    test('تنبيه «العجانين عشقو» بالفرق بالباكو', () {
      expect(yeastShortfallMessage(1.5), 'العجانين عشقو ب 1.5 باكو');
      expect(yeastShortfallMessage(2), 'العجانين عشقو ب 2 باكو');
      expect(yeastShortfallMessage(0.25), 'العجانين عشقو ب 0.25 باكو');
    });

    test('الزيادة وسطر المستخدم التلقائي', () {
      expect(
        yeastSurplusMessage(1.5),
        'المتبقي الفعلي أكثر من المحسوب بـ 1.5 باكو. راجع الوارد.',
      );
      expect(yeastUsedNote(6, 0.75), 'المستخدم تلقائي: 6 عجنة × 0.75 باكو');
      expect(yeastUsedNote(10, 1), 'المستخدم تلقائي: 10 عجنة × 1 باكو');
    });
  });

  group('arabicFullDate', () {
    test('يوم وشهر بالعربية وسنة', () {
      expect(arabicFullDate('2026-12-31'), '31 ديسمبر 2026');
      expect(arabicFullDate('2027-02-09'), '9 فبراير 2027');
    });

    test('نص غير صالح يرجع كما هو', () {
      expect(arabicFullDate('غدا'), 'غدا');
      expect(arabicFullDate('2026-13-01'), '2026-13-01');
      expect(arabicFullDate('2026-12-00'), '2026-12-00');
    });
  });

  group('daysLeftLabel', () {
    test('اليوم ويوم واحد وعدة أيام', () {
      expect(daysLeftLabel(0), 'اليوم آخر يوم');
      expect(daysLeftLabel(-3), 'اليوم آخر يوم');
      expect(daysLeftLabel(1), 'باقي يوم واحد');
      expect(daysLeftLabel(2), 'باقي 2 يوم');
      expect(daysLeftLabel(5), 'باقي 5 أيام');
      expect(daysLeftLabel(27), 'باقي 27 يوم');
    });
  });
}
