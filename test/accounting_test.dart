import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/accounting.dart';
import 'package:makhbazak/core/labels_ar.dart';

/// كل الأرقام هنا هي أمثلة المواصفة الفنية النهائية (§4) نفسها.
void main() {
  const loaves = [890, 880, 920, 905, 915, 898, 910, 925, 897, 900];

  group('الإنتاج اليومي §4.1', () {
    test('المجموع والمتوسط والفرق عن القطعية', () {
      final summary = summarizeProduction(
        loavesPerSack: loaves,
        targetPerSack: 900,
      );
      expect(summary.sacks, 10);
      expect(summary.total, 9040);
      expect(summary.expected, 9000);
      expect(summary.diff, 40);
      expect(summary.average, 904);
    });

    test('عجنة 25 كجم تضيف نصف جوال للقطعية وتدخل المجموع دون المتوسط', () {
      final summary = summarizeProduction(
        loavesPerSack: loaves,
        targetPerSack: 900,
        extraLoaves: 460,
      );
      expect(summary.sacks, 10);
      expect(summary.extraExpected, 450);
      expect(summary.expected, 9450);
      expect(summary.total, 9500);
      expect(summary.diff, 50);
      expect(summary.average, 904);
    });

    test('حصة عجنة 25 كجم تتبع حجم العجنة الثابت: 37.5 كجم يعني 600', () {
      final summary = summarizeProduction(
        loavesPerSack: const [900],
        targetPerSack: 900,
        extraLoaves: 0,
        batchSizeKg: 37.5,
      );
      expect(summary.extraExpected, 600);
      expect(summary.expected, 1500);
    });

    test('بدون قطعية للعجنة الإضافية لا تدخل القطعية', () {
      final summary = summarizeProduction(
        loavesPerSack: loaves,
        targetPerSack: 900,
      );
      expect(summary.extraLoaves, isNull);
      expect(summary.extraExpected, 0);
      expect(summary.expected, 9000);
    });

    test('بدون جوالات لا قسمة على صفر', () {
      final summary = summarizeProduction(
        loavesPerSack: const [],
        targetPerSack: 900,
      );
      expect(summary.total, 0);
      expect(summary.expected, 0);
      expect(summary.diff, 0);
      expect(summary.average, 0);
    });
  });

  group('الشباك والتوزيع §4.2', () {
    const lines = [
      DistributorLine(name: 'أ', loaves: 250, paid: 22500, distributionPrice: 90),
      DistributorLine(name: 'ب', loaves: 300, paid: 20000, distributionPrice: 90),
      DistributorLine(name: 'ج', loaves: 180, paid: 10000, distributionPrice: 90),
    ];

    test('مستحق ومتبقي كل موزع', () {
      expect(lines[0].due, 22500);
      expect(lines[0].remaining, 0);
      expect(lines[1].due, 27000);
      expect(lines[1].remaining, 7000);
      expect(lines[2].due, 16200);
      expect(lines[2].remaining, 6200);
    });

    test('حساب الشباك: 9,040 − 730 = 8,310 عيشة بإيراد 831,000', () {
      final window = computeWindowAccount(
        totalLoaves: 9040,
        distributedLoaves: 730,
        windowPrice: 100,
      );
      expect(window.totalLoaves, 9040);
      expect(window.distributedLoaves, 730);
      expect(window.windowLoaves, 8310);
      expect(window.windowRevenue, 831000);
    });

    test('الموزَّع أكبر من الإنتاج يعطي عيش شباك سالباً (لينبّه التطبيق)', () {
      final window = computeWindowAccount(
        totalLoaves: 500,
        distributedLoaves: 600,
        windowPrice: 100,
      );
      expect(window.windowLoaves, -100);
      expect(window.windowRevenue, -10000);
    });

    test('إجمالي الموزعين', () {
      final totals = totalDistribution(lines);
      expect(totals.loaves, 730);
      expect(totals.due, 65700);
      expect(totals.paid, 52500);
      expect(totals.remaining, 13200);
    });
  });

  group('حساب اليوم §4.2 و §4.5', () {
    final account = computeDayAccount(
      totalLoaves: 9040,
      distributedLoaves: 730,
      windowPrice: 100,
      distributionPrice: 90,
      generalExpenses: 245000, // ثابتة 220,000 + متحركة 25,000
      bankajiRemitted: 500000,
      agentCarryIn: 0,
      agentRemitted: 600000,
    );

    test('الشباك وحساب البنكجي', () {
      expect(account.windowLoaves, 8310);
      expect(account.windowRevenue, 831000);
      expect(account.bankajiRequired, 586000);
    });

    test('فرق البنكجي', () {
      expect(account.bankajiDiff, 86000);
      expect(account.hasBankajiDiff, isTrue);
    });

    test('المطلوب من الوكيل والمرحَّل للغد', () {
      expect(account.distributionTotal, 65700);
      expect(account.agentRequired, 651700);
      expect(account.agentCarryOut, 51700);
    });

    test('الرصيد المرحَّل يدخل في المطلوب ولا يتكرر دين الموزعين', () {
      final next = computeDayAccount(
        totalLoaves: 9000,
        distributedLoaves: 0,
        windowPrice: 100,
        distributionPrice: 90,
        generalExpenses: 245000,
        bankajiRemitted: 655000,
        agentCarryIn: account.agentCarryOut,
        agentRemitted: 0,
      );
      expect(next.bankajiRequired, 655000);
      expect(next.bankajiDiff, 0);
      expect(next.hasBankajiDiff, isFalse);
      expect(next.agentRequired, 655000 + 51700);
    });
  });

  group('مصروفات الوكيل الشخصية تُنقص المطلوب منه', () {
    DayAccount day({int personal = 0, int carryIn = 0, int remitted = 600000}) {
      return computeDayAccount(
        totalLoaves: 9040,
        distributedLoaves: 730,
        windowPrice: 100,
        distributionPrice: 90,
        generalExpenses: 245000,
        bankajiRemitted: 500000,
        agentCarryIn: carryIn,
        agentRemitted: remitted,
        agentPersonalExpenses: personal,
      );
    }

    test('بلا مصروفات شخصية: 651,700 كما في المواصفة', () {
      final account = day();
      expect(account.agentPersonalExpenses, 0);
      expect(account.agentRequired, 651700);
      expect(account.agentCarryOut, 51700);
    });

    test('12,000 شخصية تُنقص المطلوب إلى 639,700 والمرحَّل إلى 39,700', () {
      final account = day(personal: 12000);
      expect(account.agentPersonalExpenses, 12000);
      expect(account.agentRequired, 639700);
      expect(account.agentCarryOut, 39700);
    });

    test('لا تغيّر حساب البنكجي ولا فرقه', () {
      final account = day(personal: 12000);
      expect(account.generalExpenses, 245000);
      expect(account.bankajiRequired, 586000);
      expect(account.bankajiDiff, 86000);
    });

    test('مع المرحَّل من أمس', () {
      final account = day(personal: 12000, carryIn: 51700);
      expect(account.agentRequired, 639700 + 51700);
      expect(account.agentCarryOut, 639700 + 51700 - 600000);
    });

    test('إن زادت على المطلوب يصير المرحَّل سالباً (للوكيل)', () {
      final account = day(personal: 700000, remitted: 0);
      expect(account.agentRequired, 651700 - 700000);
      expect(account.agentCarryOut, -48300);
    });
  });

  group('حساب البنكجي §4.2', () {
    test('إيراد الشباك − المصروفات العامة = المطلوب توريده', () {
      final account = computeBankajiAccount(
        windowRevenue: 831000,
        generalExpenses: 245000,
      );
      expect(account.required, 586000);
      expect(account.remitted, 0);
      expect(account.diff, 586000);
    });

    test('فرق البنكجي: 586,000 مطلوب و500,000 مورَّد', () {
      final account = computeBankajiAccount(
        windowRevenue: 831000,
        generalExpenses: 245000,
        remitted: 500000,
      );
      expect(account.diff, 86000);
      expect(account.hasDiff, isTrue);
    });

    test('تساوي المورَّد والمطلوب: لا فرق', () {
      final account = computeBankajiAccount(
        windowRevenue: 831000,
        generalExpenses: 245000,
        remitted: 586000,
      );
      expect(account.diff, 0);
      expect(account.hasDiff, isFalse);
    });

    test('المورَّد أكبر من المطلوب: فرق سالب', () {
      final account = computeBankajiAccount(
        windowRevenue: 100000,
        generalExpenses: 20000,
        remitted: 90000,
      );
      expect(account.diff, -10000);
    });

    test('المصروفات أكبر من الإيراد: المطلوب سالب', () {
      final account = computeBankajiAccount(
        windowRevenue: 10000,
        generalExpenses: 30000,
      );
      expect(account.required, -20000);
    });

    test('يطابق حساب اليوم الكامل', () {
      final day = computeDayAccount(
        totalLoaves: 9040,
        distributedLoaves: 730,
        windowPrice: 100,
        distributionPrice: 90,
        generalExpenses: 245000,
        bankajiRemitted: 500000,
        agentCarryIn: 0,
        agentRemitted: 0,
      );
      final bankaji = computeBankajiAccount(
        windowRevenue: day.windowRevenue,
        generalExpenses: day.generalExpenses,
        remitted: 500000,
      );
      expect(bankaji.required, day.bankajiRequired);
      expect(bankaji.diff, day.bankajiDiff);
    });
  });

  group('المخزون §4.4', () {
    test('الدقيق المعجون: 10 عجنات × 50 كجم', () {
      final kg = kneadedFlourKg(const [BatchLine(sizeKg: 50, count: 10)]);
      expect(kg, 500);
      expect(kgToSacks(kg, 50), 10);
    });

    test('عجنة 37.5 كجم وعجنة أخيرة 25 كجم', () {
      final kg = kneadedFlourKg(const [
        BatchLine(sizeKg: 37.5, count: 8),
        BatchLine(sizeKg: 25, count: 1),
      ]);
      expect(kg, 325);
    });

    test('المتبقي: دقيق 48 شوال، خميرة 9، غاز 5', () {
      // دقيق بالشوال (50 كجم): 40 + 20 − 2 − 10 = 48
      expect(
        stockClosing(opening: 40, incoming: 20, outgoing: 2, used: 10),
        48,
      );
      expect(
        stockClosing(opening: 12, incoming: 0, outgoing: 0, used: 3),
        9,
      );
      expect(
        stockClosing(opening: 6, incoming: 0, outgoing: 0, used: 1),
        5,
      );
    });
  });

  group('نصوص العرض', () {
    test('تجميع الآلاف', () {
      expect(formatThousands(0), '0');
      expect(formatThousands(999), '999');
      expect(formatThousands(1000), '1,000');
      expect(formatThousands(9040), '9,040');
      expect(formatThousands(831000), '831,000');
      expect(formatThousands(-86000), '-86,000');
    });

    test('سطر الفرق عن القطعية', () {
      expect(
        productionDiffLabel(40),
        'إنتاج اليوم زائد عن القطعية بـ 40 عيشة',
      );
      expect(
        productionDiffLabel(-1250),
        'إنتاج اليوم ناقص عن القطعية بـ 1,250 عيشة',
      );
      expect(productionDiffLabel(0), 'إنتاج اليوم مطابق للمفروض');
    });

    test('المتوسط للجوال', () {
      expect(formatAverage(904), '904');
      expect(formatAverage(903.5), '903.5');
      expect(formatAverage(904.33), '904.3');
      expect(formatAverage(0), '0');
    });

    test('تنبيه فرق البنكجي يختفي عند التطابق', () {
      expect(bankajiDiffLabel(0), '');
      expect(bankajiDiffLabel(86000), 'تنبيه: على البنكجي فرق 86,000');
    });
  });

  group('حساب العمال (عجنات × أجر العجنة)', () {
    test('أجر العجنة الواحدة: عجانان + فران + طاولجي', () {
      expect(
        workersPayPerBatch(kneaderRate: 1000, bakerRate: 1500, tawaljiRate: 1000),
        4500,
      );
      expect(
        workersPayPerBatch(kneaderRate: 0, bakerRate: 0, tawaljiRate: 0),
        0,
      );
    });

    test('6 عجنات × 4,500 = 27,000، وصفر عجنات = صفر', () {
      expect(
        computeWorkersPay(batches: 6, kneaderRate: 1000, bakerRate: 1500, tawaljiRate: 1000),
        27000,
      );
      expect(
        computeWorkersPay(batches: 0, kneaderRate: 1000, bakerRate: 1500, tawaljiRate: 1000),
        0,
      );
    });

    test('يدخل في الثابتة وفي مصروفات البنكجي (فيقلّ حساب البنكجي)', () {
      final totals = summarizeExpenses(
        fixed: [220000],
        variable: [25000],
        personal: [7000],
        workersPay: 27000,
      );
      expect(totals.workers, 27000);
      expect(totals.fixed, 247000);
      expect(totals.variable, 25000);
      expect(totals.general, 272000);
      expect(totals.personal, 7000);

      final bankaji = computeBankajiAccount(
        windowRevenue: 831000,
        generalExpenses: totals.general,
      );
      expect(bankaji.required, 559000);
    });

    test('بلا حساب عمال: المجاميع كما كانت', () {
      final totals = summarizeExpenses(fixed: [220000], variable: [25000]);
      expect(totals.workers, 0);
      expect(totals.fixed, 220000);
      expect(totals.general, 245000);
    });
  });
  group('حساب الشهر', () {
    // يومان مقفلان متتاليان: الثاني يبدأ بمرحَّل الأول.
    DayFigures day({
      required int totalLoaves,
      required int distributed,
      required int expenses,
      required int bankajiRemitted,
      required int carryIn,
      required int agentRemitted,
      int personal = 0,
    }) {
      return DayFigures(
        totalLoaves: totalLoaves,
        account: computeDayAccount(
          totalLoaves: totalLoaves,
          distributedLoaves: distributed,
          windowPrice: 100,
          distributionPrice: 90,
          generalExpenses: expenses,
          bankajiRemitted: bankajiRemitted,
          agentCarryIn: carryIn,
          agentRemitted: agentRemitted,
          agentPersonalExpenses: personal,
        ),
      );
    }

    test('يجمع الأيام، والمرحَّل الافتتاحي من الأول والختامي من الأخير', () {
      final first = day(
        totalLoaves: 9040,
        distributed: 730,
        expenses: 245000,
        bankajiRemitted: 500000,
        carryIn: 10000,
        agentRemitted: 600000,
        personal: 84000,
      );
      final second = day(
        totalLoaves: 9210,
        distributed: 600,
        expenses: 250000,
        bankajiRemitted: 603000,
        carryIn: first.account.agentCarryOut,
        agentRemitted: 580000,
        personal: 6000,
      );
      final month = summarizeMonth([first, second]);
      expect(month.days, 2);
      expect(month.totalLoaves, 18250);
      expect(month.windowRevenue, 831000 + 861000);
      expect(month.generalExpenses, 495000);
      expect(month.bankajiRequired, 586000 + 611000);
      expect(month.bankajiRemitted, 1103000);
      expect(month.bankajiDiff, (586000 - 500000) + (611000 - 603000));
      expect(month.hasBankajiDiff, isTrue);
      expect(month.distributionTotal, (730 + 600) * 90);
      expect(month.agentPersonalExpenses, 90000);
      expect(month.agentRemitted, 1180000);
      expect(month.agentOpeningCarry, 10000);
      expect(month.agentCarryOut, second.account.agentCarryOut);
    });

    test('المستحق − التوريدات = المتبقي في آخر الشهر', () {
      final first = day(
        totalLoaves: 9040,
        distributed: 730,
        expenses: 245000,
        bankajiRemitted: 586000,
        carryIn: 0,
        agentRemitted: 600000,
        personal: 84000,
      );
      final second = day(
        totalLoaves: 9000,
        distributed: 500,
        expenses: 240000,
        bankajiRemitted: 600000,
        carryIn: first.account.agentCarryOut,
        agentRemitted: 400000,
      );
      final month = summarizeMonth([first, second]);
      expect(month.agentDue - month.agentRemitted, month.agentCarryOut);
    });

    test('شهر بلا أيام مقفلة: كله صفر', () {
      final month = summarizeMonth(const <DayFigures>[]);
      expect(month.days, 0);
      expect(month.bankajiRequired, 0);
      expect(month.agentDue, 0);
      expect(month.agentCarryOut, 0);
      expect(month.hasBankajiDiff, isFalse);
    });

    test('يوم واحد: مجاميعه هي أرقامه', () {
      final only = day(
        totalLoaves: 9040,
        distributed: 730,
        expenses: 245000,
        bankajiRemitted: 586000,
        carryIn: 0,
        agentRemitted: 651700,
      );
      final month = summarizeMonth([only]);
      expect(month.bankajiRequired, 586000);
      expect(month.hasBankajiDiff, isFalse);
      expect(month.agentCarryOut, 0);
      expect(month.agentDue, 651700);
    });
  });

  group('الخميرة: باكو كامل أو إلا ربع', () {
    test('الخميرة لكل عجنة: المحفوظ إن كان 1 أو 0.75، وإلا تتبع حجم العجنة', () {
      expect(yeastPerBatchOf(stored: 1, batchKg: 37.5), 1);
      expect(yeastPerBatchOf(stored: 0.75, batchKg: 50), 0.75);
      expect(yeastPerBatchOf(stored: null, batchKg: 37.5), 0.75);
      expect(yeastPerBatchOf(stored: null, batchKg: 50), 1);
      expect(yeastPerBatchOf(stored: null, batchKg: null), 1);
      // قيمة غير معتمدة تُهمل وتتبع حجم العجنة.
      expect(yeastPerBatchOf(stored: 0.5, batchKg: 37.5), 0.75);
      expect(yeastPerBatchOf(stored: 2, batchKg: 50), 1);
    });

    test('المستخدم = عدد العجنات × الخميرة لكل عجنة', () {
      expect(yeastUsedPacks(batches: 6, perBatch: 0.75), 4.5);
      expect(yeastUsedPacks(batches: 10, perBatch: 1), 10);
      expect(yeastUsedPacks(batches: 0, perBatch: 0.75), 0);
    });

    test('عدد العجنات الكلي من كل الأحجام', () {
      expect(totalBatchCount(const <BatchLine>[]), 0);
      expect(
        totalBatchCount(const [
          BatchLine(sizeKg: 50, count: 6),
          BatchLine(sizeKg: 25, count: 1),
        ]),
        7,
      );
    });

    test('العجز: المحسوب − الفعلي إن نقص، وصفر إن لم ينقص', () {
      expect(yeastShortfall(expectedClosing: 5.5, counted: 4), 1.5);
      expect(yeastShortfall(expectedClosing: 5.5, counted: 0), 5.5);
      expect(yeastShortfall(expectedClosing: 5.5, counted: 5.5), 0);
      expect(yeastShortfall(expectedClosing: 5.5, counted: 7), 0);
      // لا يظهر كسر عائم: 0.3 − 0.1 = 0.19999999999999998 في الحساب العائم.
      expect(yeastShortfall(expectedClosing: 0.3, counted: 0.1), 0.2);
    });
  });
}
