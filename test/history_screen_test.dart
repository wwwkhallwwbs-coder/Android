import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/features/accounts/accounts_controller.dart';
import 'package:makhbazak/features/accounts/accounts_screen.dart';
import 'package:makhbazak/features/history/history_controller.dart';

import 'support/fakes.dart';

const String _today = '2026-11-24';

/// اختبارات «الأيام السابقة» (الشاشة 12) كتبويب ثالث في قسم الحساب، على بدائل
/// في الذاكرة: جدول الأيام المقفلة، إجمالي الأيام، حساب الشهر، تفاصيل اليوم،
/// وطلب تعديل يوم مقفل.
void main() {
  void useTallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  late FakeDays days;
  late FakeHistory repo;

  /// يومان مقفلان متتاليان بمرحَّل متسلسل:
  /// 18 نوفمبر: مطلوب بنكجي 586,000 ورُوِّد 500,000 (فرق 86,000)، شخصية 12,000،
  ///   المرحَّل للغد 39,700.
  /// 19 نوفمبر: 9,210 عيشة، مطلوب بنكجي 598,000 ورُوِّد كاملاً، المرحَّل للغد 203,400.
  void seedMonth() {
    repo
      ..seedClosed(
        '2026-11-18',
        bankajiRemitted: 500000,
        personal: 12000,
        agentRemitted: 600000,
      )
      ..seedClosed(
        '2026-11-19',
        total: 9210,
        expenses: 250000,
        bankajiRemitted: 598000,
        carryIn: 39700,
        agentRemitted: 500000,
      );
  }

  setUp(() {
    days = FakeDays();
    repo = FakeHistory();
    days.seedDay(_today);
  });

  Future<HistoryController> show(WidgetTester tester, {bool withHistory = true}) async {
    final history = HistoryController(
      history: repo,
      clock: () => DateTime(2026, 11, 24, 10),
    );
    final controller = AccountsController(
      days: days,
      distribution: FakeDistribution(),
      expenses: FakeExpenses(),
      remittances: FakeRemittances(),
      accounts: FakeAccounts(days),
      clock: () => DateTime(2026, 11, 24, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AccountsScreen(
          controller: controller,
          receipts: FakeReceiptPhotos(),
          history: withHistory ? history : null,
          onOpenSettings: () async {},
        ),
      ),
    );
    await settle(tester);
    return history;
  }

  Future<void> openHistoryTab(WidgetTester tester) async {
    await tester.tap(find.text('الأيام السابقة'));
    await settle(tester);
  }

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

  testWidgets('بلا متحكم الأيام السابقة لا يظهر التبويب الثالث', (tester) async {
    useTallScreen(tester);
    await show(tester, withHistory: false);

    expect(find.text('حساب البنكجي'), findsWidgets);
    expect(find.text('الأيام السابقة'), findsNothing);
  });

  testWidgets('التبويب الثالث: ترويسة الشهر والأيام الأحدث أولاً بأرقامها', (tester) async {
    useTallScreen(tester);
    seedMonth();
    await show(tester);

    await openHistoryTab(tester);

    // الترويسة: العنوان والشهر.
    expect(find.text('الأيام السابقة'), findsNWidgets(2));
    expect(find.text('نوفمبر 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('history-info')), findsOneWidget);

    // الصفوف: 19 قبل 18.
    final nineteenth = find.byKey(const ValueKey<String>('history-day-2026-11-19'));
    final eighteenth = find.byKey(const ValueKey<String>('history-day-2026-11-18'));
    expect(nineteenth, findsOneWidget);
    expect(eighteenth, findsOneWidget);
    expect(
      tester.getTopLeft(nineteenth).dy < tester.getTopLeft(eighteenth).dy,
      isTrue,
    );
    expect(
      find.descendant(of: eighteenth, matching: find.text('18 نوفمبر')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: eighteenth, matching: find.text('الأربعاء')),
      findsOneWidget,
    );
    expect(find.descendant(of: eighteenth, matching: find.text('9,040')), findsOneWidget);
    expect(find.descendant(of: eighteenth, matching: find.text('586,000')), findsOneWidget);
    expect(find.descendant(of: nineteenth, matching: find.text('9,210')), findsOneWidget);
    expect(find.descendant(of: nineteenth, matching: find.text('598,000')), findsOneWidget);

    // الإجمالي.
    expect(textOf(tester, 'history-total-label'), 'إجمالي 2 يوم');
    expect(textOf(tester, 'history-total-loaves'), '18,250');
    expect(textOf(tester, 'history-total-bankaji'), '1,184,000');
  });

  testWidgets('حساب الشهر: البنكجي والوكيل ومصروفاته الشخصية والمتبقي', (tester) async {
    useTallScreen(tester);
    seedMonth();
    await show(tester);
    await openHistoryTab(tester);

    expect(find.text('حساب الشهر · نوفمبر 2026'), findsOneWidget);
    expect(textOf(tester, 'month-days'), 'من الأيام المقفلة فقط (2 يوم)');
    // 831,000 + 848,000 ، 245,000 + 250,000
    expect(textOf(tester, 'month-revenue'), '1,679,000');
    expect(textOf(tester, 'month-expenses'), '495,000');
    expect(textOf(tester, 'month-bankaji'), '1,184,000');
    expect(textOf(tester, 'month-bankaji-remitted'), '1,098,000');
    expect(find.text('تنبيه: على البنكجي فرق 86,000'), findsOneWidget);

    expect(textOf(tester, 'month-opening'), '0');
    expect(textOf(tester, 'month-agent-bankaji'), '1,184,000');
    expect(textOf(tester, 'month-distribution'), '131,400');
    expect(textOf(tester, 'month-personal'), '12,000');
    expect(find.text('تُخصم من راتبه آخر الشهر'), findsOneWidget);
    // 0 + 1,184,000 + 131,400 − 12,000
    expect(textOf(tester, 'month-due'), '1,303,400');
    expect(textOf(tester, 'month-agent-remitted'), '1,100,000');
    expect(textOf(tester, 'month-carry-out'), '203,400');
  });

  testWidgets('بلا فرق بنكجي لا يظهر التنبيه', (tester) async {
    useTallScreen(tester);
    repo.seedClosed('2026-11-18');
    await show(tester);
    await openHistoryTab(tester);

    expect(find.byKey(const ValueKey<String>('month-bankaji-diff')), findsNothing);
    expect(textOf(tester, 'history-total-label'), 'إجمالي 1 يوم');
  });

  testWidgets('شهر بلا أيام مقفلة: رسالة فارغة وبلا حساب شهر', (tester) async {
    useTallScreen(tester);
    repo.seedClosed('2026-10-30');
    await show(tester);
    await openHistoryTab(tester);

    expect(find.byKey(const ValueKey<String>('history-empty')), findsOneWidget);
    expect(find.text('لا توجد أيام مقفلة في هذا الشهر بعد.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('month-bankaji')), findsNothing);
    expect(find.byKey(const ValueKey<String>('history-total-label')), findsNothing);
  });

  testWidgets('سهم الشهر السابق ينقل إلى شهر فيه أيام ثم يعود', (tester) async {
    useTallScreen(tester);
    repo
      ..seedClosed('2026-10-30')
      ..seedClosed('2026-11-18');
    await show(tester);
    await openHistoryTab(tester);
    expect(find.text('نوفمبر 2026'), findsOneWidget);

    await tester.tap(find.byTooltip('الشهر السابق'));
    await settle(tester);

    expect(find.text('أكتوبر 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('history-day-2026-10-30')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('history-day-2026-11-18')), findsNothing);

    await tester.tap(find.byTooltip('الشهر التالي'));
    await settle(tester);

    expect(find.text('نوفمبر 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('history-day-2026-11-18')), findsOneWidget);
  });

  testWidgets('فشل التحميل: زر إعادة المحاولة يعيد الأيام', (tester) async {
    useTallScreen(tester);
    seedMonth();
    repo.failReadsWith = Exception('عطل');
    await show(tester);
    await openHistoryTab(tester);

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('history-day-2026-11-18')), findsNothing);

    repo.failReadsWith = null;
    await tester.tap(find.text('إعادة المحاولة'));
    await settle(tester);

    expect(find.byKey(const ValueKey<String>('history-day-2026-11-18')), findsOneWidget);
  });

  group('تفاصيل اليوم', () {
    testWidgets('ضغطة على اليوم تفتح لقطته للقراءة فقط', (tester) async {
      useTallScreen(tester);
      seedMonth();
      await show(tester);
      await openHistoryTab(tester);

      await tester.tap(find.byKey(const ValueKey<String>('history-day-2026-11-18')));
      await settle(tester);

      expect(textOf(tester, 'day-sheet-title'), 'الأربعاء 18 نوفمبر 2026');
      expect(textOf(tester, 'day-total'), '9,040');
      expect(find.text('إنتاج اليوم زائد عن القطعية بـ 40 عيشة'), findsOneWidget);
      expect(textOf(tester, 'day-window-loaves'), '8,310');
      expect(textOf(tester, 'day-revenue'), '831,000');
      expect(textOf(tester, 'day-expenses'), '245,000');
      expect(textOf(tester, 'day-bankaji'), '586,000');
      expect(textOf(tester, 'day-bankaji-remitted'), '500,000');
      expect(find.text('تنبيه: على البنكجي فرق 86,000'), findsWidgets);
      expect(textOf(tester, 'day-distribution'), '65,700');
      expect(textOf(tester, 'day-personal'), '12,000');
      // 586,000 + 65,700 + 0 − 12,000
      expect(textOf(tester, 'day-agent-required'), '639,700');
      expect(textOf(tester, 'day-agent-remitted'), '600,000');
      expect(textOf(tester, 'day-carry-out'), '39,700');
    });
  });

  group('طلب تعديل يوم مقفل', () {
    Finder reasonField() => find.byKey(const ValueKey<String>('edit-reason'));

    testWidgets('من تفاصيل اليوم: اليوم محدد مسبقاً ويُسجَّل الطلب معلّقاً', (tester) async {
      useTallScreen(tester);
      seedMonth();
      await show(tester);
      await openHistoryTab(tester);
      await tester.tap(find.byKey(const ValueKey<String>('history-day-2026-11-18')));
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey<String>('day-sheet-request')));
      await settle(tester);

      expect(find.text('طلب تعديل يوم مقفل'), findsWidgets);
      final chip = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey<String>('edit-day-2026-11-18')),
      );
      expect(chip.selected, isTrue);

      await tester.enterText(reasonField(), 'خطأ في كمية أحد الموزعين');
      await tester.tap(find.byKey(const ValueKey<String>('edit-send')));
      await settle(tester);

      // أُغلقت النافذة وسُجّل الطلب وظهرت الرسالة وبطاقة طلباتي.
      expect(reasonField(), findsNothing);
      expect(repo.lastRequest!.dayId, 'day-2026-11-18');
      expect(repo.lastRequest!.reason, 'خطأ في كمية أحد الموزعين');
      expect(find.text(editRequestSavedMessage), findsOneWidget);
      expect(find.text('طلباتي'), findsOneWidget);
      expect(find.text('خطأ في كمية أحد الموزعين'), findsOneWidget);
      expect(find.text('بانتظار موافقة صاحب المخبز'), findsOneWidget);
    });

    testWidgets('من الزر العام: اختيار اليوم من أيام الشهر', (tester) async {
      useTallScreen(tester);
      seedMonth();
      await show(tester);
      await openHistoryTab(tester);

      await tester.tap(find.byKey(const ValueKey<String>('edit-request-open')));
      await settle(tester);
      // الافتراضي أحدث يوم؛ نختار 18.
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey<String>('edit-day-2026-11-19')))
            .selected,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey<String>('edit-day-2026-11-18')));
      await settle(tester);
      await tester.enterText(reasonField(), 'سبب');
      await tester.tap(find.byKey(const ValueKey<String>('edit-send')));
      await settle(tester);

      expect(repo.lastRequest!.dayId, 'day-2026-11-18');
    });

    testWidgets('سبب فارغ: تبقى النافذة وتظهر رسالة الخطأ', (tester) async {
      useTallScreen(tester);
      seedMonth();
      await show(tester);
      await openHistoryTab(tester);
      await tester.tap(find.byKey(const ValueKey<String>('edit-request-open')));
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey<String>('edit-send')));
      await settle(tester);

      expect(textOf(tester, 'edit-error'), 'اكتب سبب التعديل');
      expect(reasonField(), findsOneWidget);
      expect(repo.lastRequest, isNull);
    });

    testWidgets('طلب ثانٍ لليوم نفسه يُرفض برسالة', (tester) async {
      useTallScreen(tester);
      seedMonth();
      repo.seedRequest('2026-11-19', 'طلب سابق');
      await show(tester);
      await openHistoryTab(tester);
      // الطلب السابق ظاهر في «طلباتي».
      expect(find.text('طلب سابق'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('edit-request-open')));
      await settle(tester);
      await tester.enterText(reasonField(), 'مرة ثانية');
      await tester.tap(find.byKey(const ValueKey<String>('edit-send')));
      await settle(tester);

      expect(textOf(tester, 'edit-error'), 'يوجد طلب معلّق لهذا اليوم');
    });

    testWidgets('شهر بلا أيام مقفلة: لا يمكن الإرسال', (tester) async {
      useTallScreen(tester);
      repo.seedClosed('2026-10-30');
      await show(tester);
      await openHistoryTab(tester);

      await tester.tap(find.byKey(const ValueKey<String>('edit-request-open')));
      await settle(tester);

      expect(find.byKey(const ValueKey<String>('edit-no-days')), findsOneWidget);
      final send = tester.widget<FilledButton>(find.byKey(const ValueKey<String>('edit-send')));
      expect(send.onPressed, isNull);
    });
  });

  testWidgets('العودة إلى تبويب الحساب ثم الأيام السابقة تحدّث القائمة', (tester) async {
    useTallScreen(tester);
    repo.seedClosed('2026-11-18');
    await show(tester);
    await openHistoryTab(tester);
    expect(find.byKey(const ValueKey<String>('history-day-2026-11-18')), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('accounts-tab')),
        matching: find.text('حساب البنكجي'),
      ),
    );
    await settle(tester);
    repo.seedClosed('2026-11-19');
    await openHistoryTab(tester);

    expect(find.byKey(const ValueKey<String>('history-day-2026-11-19')), findsOneWidget);
  });
}
