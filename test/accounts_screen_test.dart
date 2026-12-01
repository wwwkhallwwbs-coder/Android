import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/remittance_repository.dart';
import 'package:makhbazak/features/accounts/accounts_controller.dart';
import 'package:makhbazak/features/accounts/accounts_screen.dart';
import 'package:makhbazak/features/production/production_controller.dart'
    show lockedDayMessage;

import 'support/fakes.dart';

const List<int> _specSacks = [905, 900, 910, 895, 902, 908, 899, 905, 903, 913];

const String _today = '2026-11-24';

/// اختبارات شاشة الحساب على بدائل في الذاكرة: أرقام التصميم (831,000 − 245,000
/// = 586,000) وتوريدة البنكجي وتنبيه الفرق.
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
  late FakeDistribution distribution;
  late FakeExpenses expenses;
  late FakeRemittances remittances;

  /// يوم مفتوح بأرقام التصميم: 9,040 عيشة، 730 موزعة، مصروفات 245,000.
  DayRecord seedDesignDay({bool locked = false}) {
    final day = days.seedDay(_today, loaves: _specSacks, locked: locked);
    final person = distribution.seed('أحمد');
    distribution.seedLoaves(day.id, person.id, 730);
    expenses
      ..seed(day.id, ExpenseKind.fixed, 'إيجار', 220000)
      ..seed(day.id, ExpenseKind.variable, 'كهرباء', 25000)
      ..seed(day.id, ExpenseKind.personal, 'غداء', 7000);
    return day;
  }

  setUp(() {
    days = FakeDays();
    distribution = FakeDistribution();
    expenses = FakeExpenses();
    remittances = FakeRemittances();
  });

  Future<AccountsController> show(WidgetTester tester) async {
    final controller = AccountsController(
      days: days,
      distribution: distribution,
      expenses: expenses,
      remittances: remittances,
      clock: () => DateTime(2026, 11, 24, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AccountsScreen(controller: controller, onOpenSettings: () async {}),
      ),
    );
    await settle(tester);
    return controller;
  }

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

  Finder amountField() => find.byKey(const ValueKey<String>('remit-amount'));

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('remit-save')));
    await settle(tester);
  }

  testWidgets('يعرض أرقام التصميم: 831,000 − 245,000 = 586,000', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    expect(find.text('الحساب'), findsOneWidget);
    expect(find.text('حساب البنكجي'), findsNWidgets(3));
    expect(find.text('إيراد الشباك'), findsOneWidget);
    expect(find.text('8,310 عيشة × 100'), findsOneWidget);
    expect(textOf(tester, 'window-revenue'), '831,000');
    expect(find.text('مصروفات البنكجي'), findsOneWidget);
    expect(textOf(tester, 'general-expenses'), '245,000');
    expect(textOf(tester, 'bankaji-required'), '586,000');
    expect(find.text('المصروفات الشخصية للوكيل لا تدخل هنا.'), findsOneWidget);

    expect(find.text('توريدة اليوم للبنكجي'), findsOneWidget);
    expect(find.text('المطلوب توريده من البنكجي'), findsOneWidget);
    expect(textOf(tester, 'remit-required'), '586,000');
    expect(find.text('لم تُسجَّل توريدة اليوم بعد.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bankaji-diff')), findsNothing);
  });

  testWidgets('توريدة 500,000: ينبّه بفرق 86,000', (tester) async {
    useTallScreen(tester);
    final day = seedDesignDay();
    await show(tester);

    await tester.enterText(amountField(), '500000');
    await save(tester);

    expect(remittances.last!.amount, 500000);
    expect((await remittances.forDay(day.id, RemittanceRole.bankaji))!.amount, 500000);
    expect(find.textContaining('تنبيه: على البنكجي فرق 86,000'), findsOneWidget);
    expect(find.textContaining('المورَّد 500,000 والمطلوب 586,000'), findsOneWidget);
    expect(find.text('لم تُسجَّل توريدة اليوم بعد.'), findsNothing);
  });

  testWidgets('توريدة بالمطلوب كاملاً: لا تنبيه ويظهر تأكيد المطابقة', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    await tester.enterText(amountField(), '586000');
    await save(tester);

    expect(find.byKey(const ValueKey<String>('bankaji-diff')), findsNothing);
    expect(find.textContaining('تنبيه'), findsNothing);
    expect(textOf(tester, 'remit-ok'), 'تم حفظ التوريدة، وهي مطابقة للمطلوب.');
  });

  testWidgets('تحويل بنكي: خانة رقم العملية تظهر وتلزم', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);
    expect(find.byKey(const ValueKey<String>('remit-reference')), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('remit-method')),
        matching: find.text('تحويل بنكي'),
      ),
    );
    await settle(tester);
    expect(find.byKey(const ValueKey<String>('remit-reference')), findsOneWidget);

    await tester.enterText(amountField(), '586000');
    await save(tester);
    expect(find.text('تعذر الحفظ: اكتب رقم عملية التحويل'), findsOneWidget);
    expect(remittances.last, isNull);

    await tester.enterText(
      find.byKey(const ValueKey<String>('remit-reference')),
      'TX-5',
    );
    await save(tester);

    expect(remittances.last!.method, RemittanceMethod.bank);
    expect(remittances.last!.referenceNo, 'TX-5');
    expect(textOf(tester, 'remit-ok'), 'تم حفظ التوريدة، وهي مطابقة للمطلوب.');
  });

  testWidgets('مبلغ فارغ أو غير رقمي: رسالة ولا حفظ', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    await save(tester);
    expect(find.text('اكتب المبلغ المورَّد بالأرقام'), findsOneWidget);
    expect(remittances.last, isNull);

    await tester.enterText(amountField(), 'abc');
    await save(tester);
    expect(find.text('اكتب المبلغ المورَّد بالأرقام'), findsOneWidget);
    expect(remittances.last, isNull);
  });

  testWidgets('التوريدة المحفوظة تظهر في الخانة مع تنبيه فرقها', (tester) async {
    useTallScreen(tester);
    final day = seedDesignDay();
    remittances.seed(day.id, RemittanceRole.bankaji, 500000);
    await show(tester);

    expect(tester.widget<TextField>(amountField()).controller!.text, '500000');
    expect(find.textContaining('تنبيه: على البنكجي فرق 86,000'), findsOneWidget);
  });

  testWidgets('التوريدة الزائدة: تنبيه بالزيادة', (tester) async {
    useTallScreen(tester);
    final day = seedDesignDay();
    remittances.seed(day.id, RemittanceRole.bankaji, 600000);
    await show(tester);

    expect(find.textContaining('البنكجي ورَّد زيادة 14,000'), findsOneWidget);
  });

  testWidgets('اليوم المقفل: قراءة فقط بلا خانات ولا زر حفظ', (tester) async {
    useTallScreen(tester);
    final day = seedDesignDay(locked: true);
    remittances.seed(
      day.id,
      RemittanceRole.bankaji,
      500000,
      method: RemittanceMethod.bank,
      referenceNo: 'TX-9',
    );
    await show(tester);

    expect(find.text(lockedDayMessage), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey<String>('remit-save')), findsNothing);
    expect(textOf(tester, 'remit-saved-amount'), '500,000');
    expect(find.text('تحويل بنكي · رقم العملية TX-9'), findsOneWidget);
    expect(find.textContaining('تنبيه: على البنكجي فرق 86,000'), findsOneWidget);
  });

  testWidgets('حساب الوكيل: قريباً مع قاعدة المصروفات الشخصية', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('accounts-tab')),
        matching: find.text('حساب الوكيل'),
      ),
    );
    await settle(tester);

    expect(find.textContaining('قريباً: المطلوب من الوكيل'), findsOneWidget);
    expect(find.textContaining('تُخصم من حساب الوكيل'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('remit-save')), findsNothing);
  });

  testWidgets('يوم غير مفتوح: زر فتح اليوم ثم تظهر البطاقات', (tester) async {
    useTallScreen(tester);
    await show(tester);

    expect(find.text('لم يُفتح هذا اليوم بعد'), findsOneWidget);
    expect(find.text('توريدة اليوم للبنكجي'), findsNothing);

    await tester.tap(find.text('فتح اليوم'));
    await settle(tester);

    expect(find.text('توريدة اليوم للبنكجي'), findsOneWidget);
    expect(textOf(tester, 'bankaji-required'), '0');
  });
}
