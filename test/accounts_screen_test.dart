import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/remittance_repository.dart';
import 'package:makhbazak/features/accounts/accounts_controller.dart';
import 'package:makhbazak/features/accounts/accounts_screen.dart';
import 'package:makhbazak/features/accounts/receipt_photos.dart';
import 'package:makhbazak/features/production/production_controller.dart'
    show lockedDayMessage;

import 'support/fakes.dart';

const List<int> _specSacks = [905, 900, 910, 895, 902, 908, 899, 905, 903, 913];

const String _today = '2026-11-24';

/// اختبارات شاشة الحساب على بدائل في الذاكرة: أرقام التصميم (831,000 − 245,000
/// = 586,000) وتوريدة البنكجي وتنبيه الفرق، وحساب الوكيل (644,700) وتوريدته
/// والمرحَّل، وحفظ حساب اليوم بعد التأكيد.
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
  late FakeAccounts accounts;
  late FakeReceiptPhotos receipts;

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
    accounts = FakeAccounts(days);
    receipts = FakeReceiptPhotos();
  });

  Future<AccountsController> show(WidgetTester tester, {FakeReceiptPhotos? receiptsFake}) async {
    final controller = AccountsController(
      days: days,
      distribution: distribution,
      expenses: expenses,
      remittances: remittances,
      accounts: accounts,
      clock: () => DateTime(2026, 11, 24, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AccountsScreen(
          controller: controller,
          receipts: receiptsFake ?? receipts,
          onOpenSettings: () async {},
        ),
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
    expect(find.text('تعذر الحفظ: اكتب رقم العملية أو أرفق صورة الإشعار'), findsOneWidget);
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

  Future<void> openAgentTab(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('accounts-tab')),
        matching: find.text('حساب الوكيل'),
      ),
    );
    await settle(tester);
  }

  Future<void> closeDayWithConfirm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('close-day')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey<String>('close-confirm')));
    await settle(tester);
  }

  group('حساب الوكيل', () {
    testWidgets('586,000 + 65,700 + 0 − 7,000 = 644,700', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      await show(tester);
      await openAgentTab(tester);

      expect(textOf(tester, 'agent-bankaji'), '586,000');
      expect(textOf(tester, 'agent-distribution'), '65,700');
      expect(find.text('730 عيشة × 90'), findsOneWidget);
      expect(textOf(tester, 'agent-carry-in'), '0');
      expect(textOf(tester, 'agent-personal'), '7,000');
      expect(textOf(tester, 'agent-required'), '644,700');
      expect(textOf(tester, 'remit-required'), '644,700');
      expect(find.textContaining('تُجمع طوال الشهر'), findsOneWidget);
      expect(
        find.text('لم تُسجَّل توريدتك بعد. كل المطلوب سيُرحَّل إلى حساب الغد.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('agent-carry-out')), findsNothing);
      expect(find.byKey(const ValueKey<String>('close-day')), findsOneWidget);
    });

    testWidgets('المرحَّل من أمس يدخل في المطلوب', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      accounts.seedClosed('2026-11-23', 12000);
      await show(tester);
      await openAgentTab(tester);

      expect(textOf(tester, 'agent-carry-in'), '12,000');
      expect(textOf(tester, 'agent-required'), '656,700');
    });

    testWidgets('توريدة 600,000: يبقى 44,700 إلى حساب الغد', (tester) async {
      useTallScreen(tester);
      final day = seedDesignDay();
      await show(tester);
      await openAgentTab(tester);

      await tester.enterText(amountField(), '600000');
      await save(tester);

      expect((await remittances.forDay(day.id, RemittanceRole.agent))!.amount, 600000);
      expect(await remittances.forDay(day.id, RemittanceRole.bankaji), isNull);
      expect(
        find.text('المتبقي عليك 44,700 ينتقل إلى حساب الغد.'),
        findsOneWidget,
      );
    });

    testWidgets('توريدة بالمطلوب كاملاً: لا مرحَّل', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      await show(tester);
      await openAgentTab(tester);

      await tester.enterText(amountField(), '644700');
      await save(tester);

      expect(find.byKey(const ValueKey<String>('agent-carry-out')), findsNothing);
      expect(
        textOf(tester, 'remit-ok'),
        'تم حفظ توريدتك، وحسابك مصفّى: لا مرحَّل إلى الغد.',
      );
    });

    testWidgets('توريدة زائدة: تُخصم من حساب الغد', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      await show(tester);
      await openAgentTab(tester);

      await tester.enterText(amountField(), '650000');
      await save(tester);

      expect(
        find.text('ورَّدت زيادة 5,300، وتُخصم من حساب الغد.'),
        findsOneWidget,
      );
    });

    testWidgets('التوريدة المحفوظة تظهر في الخانة مع المرحَّل', (tester) async {
      useTallScreen(tester);
      final day = seedDesignDay();
      remittances.seed(day.id, RemittanceRole.agent, 600000);
      await show(tester);
      await openAgentTab(tester);

      expect(tester.widget<TextField>(amountField()).controller!.text, '600000');
      expect(
        find.text('المتبقي عليك 44,700 ينتقل إلى حساب الغد.'),
        findsOneWidget,
      );
    });

    testWidgets('تحويل بنكي للوكيل يلزمه رقم العملية', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      await show(tester);
      await openAgentTab(tester);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('remit-method')),
          matching: find.text('تحويل بنكي'),
        ),
      );
      await settle(tester);
      await tester.enterText(amountField(), '600000');
      await save(tester);

      expect(find.text('تعذر الحفظ: اكتب رقم العملية أو أرفق صورة الإشعار'), findsOneWidget);
      expect(remittances.last, isNull);
    });
  });

  group('حفظ حساب اليوم', () {
    testWidgets('التأكيد يعرض الملخص والتنبيهات ثم يقفل اليوم', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      await show(tester);

      await tester.tap(find.byKey(const ValueKey<String>('close-day')));
      await settle(tester);

      expect(find.text('حفظ حساب اليوم؟'), findsOneWidget);
      expect(find.text('لم تُسجَّل توريدة البنكجي.'), findsOneWidget);
      expect(find.text('لم تُسجَّل توريدة الوكيل.'), findsOneWidget);
      expect(find.text('لم يُسجَّل إنتاج اليوم.'), findsNothing);
      expect(find.text('لم تُسجَّل مصروفات عامة اليوم.'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('بكل أقسامه'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: find.text('644,700')),
        findsNWidgets(2),
      );
      expect(accounts.lastAccount, isNull);

      await tester.tap(find.byKey(const ValueKey<String>('close-confirm')));
      await settle(tester);

      expect(days.peek(_today)!.isLocked, isTrue);
      expect(accounts.lastAccount!.agentRequired, 644700);
      expect(accounts.carryByDate[_today], 644700);
      expect(textOf(tester, 'day-closed'), 'تم حفظ حساب اليوم وقُفل.');
      expect(find.byKey(const ValueKey<String>('close-day')), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(lockedDayMessage), findsOneWidget);
    });

    testWidgets('الرجوع من التأكيد لا يقفل شيئاً', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      await show(tester);

      await tester.tap(find.byKey(const ValueKey<String>('close-day')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey<String>('close-cancel')));
      await settle(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(days.peek(_today)!.isLocked, isFalse);
      expect(accounts.lastAccount, isNull);
      expect(find.byKey(const ValueKey<String>('close-day')), findsOneWidget);
    });

    testWidgets('يوم مكتمل: التأكيد بلا تنبيهات', (tester) async {
      useTallScreen(tester);
      final day = seedDesignDay();
      remittances
        ..seed(day.id, RemittanceRole.bankaji, 586000)
        ..seed(day.id, RemittanceRole.agent, 644700);
      await show(tester);

      await tester.tap(find.byKey(const ValueKey<String>('close-day')));
      await settle(tester);

      expect(find.textContaining('لم تُسجَّل'), findsNothing);
      expect(find.textContaining('لم يُسجَّل'), findsNothing);
    });

    testWidgets('لا يُقفل يوم وقبله يوم مفتوح: رسالة واضحة', (tester) async {
      useTallScreen(tester);
      days.seedDay('2026-11-23');
      seedDesignDay();
      await show(tester);

      await closeDayWithConfirm(tester);

      expect(find.textContaining('اقفل اليوم 2026-11-23 أولاً'), findsOneWidget);
      expect(days.peek(_today)!.isLocked, isFalse);
      expect(find.byKey(const ValueKey<String>('day-closed')), findsNothing);
    });

    testWidgets('اليوم المقفل: حالته فقط، وتبويب الوكيل للقراءة', (tester) async {
      useTallScreen(tester);
      final day = seedDesignDay(locked: true);
      remittances.seed(
        day.id,
        RemittanceRole.agent,
        600000,
        method: RemittanceMethod.bank,
        referenceNo: 'TX-3',
      );
      await show(tester);
      await openAgentTab(tester);

      expect(
        textOf(tester, 'day-closed'),
        'حساب هذا اليوم محفوظ ومقفل، للقراءة فقط.',
      );
      expect(find.byKey(const ValueKey<String>('close-day')), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(textOf(tester, 'remit-saved-amount'), '600,000');
      expect(find.text('تحويل بنكي · رقم العملية TX-3'), findsOneWidget);
      expect(
        find.text('المتبقي عليك 44,700 ينتقل إلى حساب الغد.'),
        findsOneWidget,
      );
    });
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

  group('صورة إشعار التحويل البنكي', () {
    const photo = '/r/a.jpg';

    Future<void> chooseBank(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('remit-method')),
          matching: find.text('تحويل بنكي'),
        ),
      );
      await settle(tester);
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await settle(tester);
    }

    testWidgets('أزرار الالتقاط والمعرض تظهر مع التحويل البنكي فقط', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      await show(tester, receiptsFake: receipts);

      expect(find.byKey(const ValueKey<String>('receipt-camera')), findsNothing);
      expect(find.byKey(const ValueKey<String>('receipt-gallery')), findsNothing);

      await chooseBank(tester);

      expect(find.text('صورة الإشعار'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('receipt-camera')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('receipt-gallery')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('receipt-thumb')), findsNothing);
    });

    testWidgets('التقاط صورة: تظهر مصغّرتها، ويُحفظ التحويل بها بلا رقم عملية', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      receipts.nextPath = photo;
      await show(tester, receiptsFake: receipts);
      await chooseBank(tester);

      await tapKey(tester, 'receipt-camera');

      expect(receipts.lastSource, ReceiptSource.camera);
      expect(find.byKey(const ValueKey<String>('receipt-thumb')), findsOneWidget);
      expect(textOf(tester, 'receipt-attached'), 'تم إرفاق الصورة');

      await tester.enterText(amountField(), '586000');
      await save(tester);

      expect(remittances.last!.method, RemittanceMethod.bank);
      expect(remittances.last!.receiptImagePath, photo);
      expect(remittances.last!.referenceNo, isNull);
      expect(textOf(tester, 'remit-ok'), 'تم حفظ التوريدة، وهي مطابقة للمطلوب.');
    });

    testWidgets('الاختيار من المعرض', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      receipts.nextPath = photo;
      await show(tester, receiptsFake: receipts);
      await chooseBank(tester);

      await tapKey(tester, 'receipt-gallery');

      expect(receipts.lastSource, ReceiptSource.gallery);
      expect(find.byKey(const ValueKey<String>('receipt-thumb')), findsOneWidget);
    });

    testWidgets('إلغاء الاختيار لا يرفق شيئاً', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      receipts.nextPath = null;
      await show(tester, receiptsFake: receipts);
      await chooseBank(tester);

      await tapKey(tester, 'receipt-camera');

      expect(receipts.pickCount, 1);
      expect(find.byKey(const ValueKey<String>('receipt-thumb')), findsNothing);
    });

    testWidgets('فشل الالتقاط (كاميرا غير متاحة): رسالة ولا إرفاق', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      receipts.failWith = StateError('no camera');
      await show(tester, receiptsFake: receipts);
      await chooseBank(tester);

      await tapKey(tester, 'receipt-camera');

      expect(find.textContaining('تعذر إرفاق الصورة'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('receipt-thumb')), findsNothing);
    });

    testWidgets('إزالة الصورة ثم الحفظ بلا رقم عملية يُرفض', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      receipts.nextPath = photo;
      await show(tester, receiptsFake: receipts);
      await chooseBank(tester);
      await tapKey(tester, 'receipt-camera');

      await tapKey(tester, 'receipt-remove');
      expect(find.byKey(const ValueKey<String>('receipt-thumb')), findsNothing);

      await tester.enterText(amountField(), '586000');
      await save(tester);

      expect(find.text('تعذر الحفظ: اكتب رقم العملية أو أرفق صورة الإشعار'), findsOneWidget);
      expect(remittances.last, isNull);
    });

    testWidgets('الرجوع إلى النقد: الحفظ لا يحمل الصورة', (tester) async {
      useTallScreen(tester);
      seedDesignDay();
      receipts.nextPath = photo;
      await show(tester, receiptsFake: receipts);
      await chooseBank(tester);
      await tapKey(tester, 'receipt-camera');

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('remit-method')),
          matching: find.text('نقداً'),
        ),
      );
      await settle(tester);
      await tester.enterText(amountField(), '586000');
      await save(tester);

      expect(remittances.last!.method, RemittanceMethod.cash);
      expect(remittances.last!.receiptImagePath, isNull);
    });

    testWidgets('التوريدة المحفوظة بصورة تظهر مصغّرتها، والضغط يكبّرها', (tester) async {
      useTallScreen(tester);
      final day = seedDesignDay();
      remittances.seed(
        day.id,
        RemittanceRole.bankaji,
        586000,
        method: RemittanceMethod.bank,
        receiptImagePath: photo,
      );
      await show(tester, receiptsFake: receipts);

      expect(find.byKey(const ValueKey<String>('receipt-thumb')), findsOneWidget);
      expect(textOf(tester, 'receipt-attached'), 'تم إرفاق الصورة');

      await tapKey(tester, 'receipt-thumb');
      expect(find.byKey(const ValueKey<String>('receipt-image-$photo-full')), findsOneWidget);

      await tapKey(tester, 'receipt-close');
      expect(find.byKey(const ValueKey<String>('receipt-image-$photo-full')), findsNothing);
    });

    testWidgets('اليوم المقفل: الصورة للعرض فقط بلا أزرار التقاط', (tester) async {
      useTallScreen(tester);
      final day = seedDesignDay(locked: true);
      remittances.seed(
        day.id,
        RemittanceRole.bankaji,
        586000,
        method: RemittanceMethod.bank,
        receiptImagePath: photo,
      );
      await show(tester, receiptsFake: receipts);

      expect(find.text('تحويل بنكي'), findsOneWidget);
      expect(textOf(tester, 'receipt-attached'), 'صورة الإشعار مرفقة');
      expect(find.byKey(const ValueKey<String>('receipt-camera')), findsNothing);
      expect(find.byKey(const ValueKey<String>('receipt-remove')), findsNothing);

      await tapKey(tester, 'receipt-thumb');
      expect(find.byKey(const ValueKey<String>('receipt-image-$photo-full')), findsOneWidget);
    });
  });
}
