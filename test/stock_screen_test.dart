import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:makhbazak/features/stock/stock_controller.dart';
import 'package:makhbazak/features/stock/stock_screen.dart';

import 'support/fakes.dart';

const String _today = '2026-11-24';

/// اختبارات شاشة المخزون على بدائل في الذاكرة (test/support): بلا قاعدة بيانات.
/// أرقام التصميم: الدقيق 40 + 20 − 2 − 10 = 48 شوال، عجنات 10 = 500 كجم.
/// العجنات تُسجَّل من شاشة الإنتاج، فهنا تظهر نتيجتها فقط (المعجون).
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
  late FakeStock stock;
  late FakeSettings settings;

  /// يوم مفتوح بأرقام التصميم. الخميرة: 12 − (10 عجنات × 0.75) = 4.5 باكو.
  DayRecord seedDesignDay({bool locked = false}) {
    final day = days.seedDay(_today, locked: locked);
    stock.yeastPerBatch = 0.75;
    settings.saved[SettingKeys.yeastPerBatch] = 0.75;
    stock
      ..seedLine(day.id, StockItem.flour, opening: 2000, incoming: 1000, outgoing: 100)
      ..seedLine(day.id, StockItem.yeast, opening: 12)
      ..seedLine(day.id, StockItem.gas, opening: 6, used: 1)
      ..seedBatches(day.id, 50, 10);
    return day;
  }

  setUp(() {
    days = FakeDays();
    stock = FakeStock();
    settings = FakeSettings();
  });

  Future<StockController> show(WidgetTester tester) async {
    final controller = StockController(
      days: days,
      stock: stock,
      settings: settings,
      clock: () => DateTime(2026, 11, 24, 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StockScreen(controller: controller, onOpenSettings: () async {}),
      ),
    );
    await settle(tester);
    return controller;
  }

  /// نص الرقم المعروض في عنصر مفتاحه [key] (أرقام التقارير والمتبقي).
  String shown(WidgetTester tester, String key) {
    final text = tester.widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.byType(Text),
      ),
    );
    return text.data!;
  }

  /// نص عنصر `Text` مفتاحه نفسه [key].
  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

  Finder fieldOf(String key) => find.descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.byType(TextField),
      );

  String fieldText(WidgetTester tester, String key) =>
      tester.widget<TextField>(fieldOf(key)).controller!.text;

  testWidgets('يعرض أرقام التصميم', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    expect(find.text('المخزون'), findsOneWidget);
    expect(find.text('الدقيق'), findsOneWidget);
    expect(find.text('الموجود أول اليوم'), findsOneWidget);
    expect(find.text('الوارد'), findsNWidgets(2));
    expect(find.text('الصادر (خارج المخبز)'), findsOneWidget);
    expect(find.text('الإنتاج (المعجون)'), findsOneWidget);
    expect(fieldText(tester, 'flour-opening'), '40');
    expect(fieldText(tester, 'flour-incoming'), '20');
    expect(fieldText(tester, 'flour-outgoing'), '2');
    expect(shown(tester, 'flour-used'), '10');
    expect(shown(tester, 'flour-closing'), '48');

    expect(textOf(tester, 'flour-used-kg'), 'المعجون 500 كجم');
    expect(find.text('العجنات اليوم'), findsNothing);
    expect(find.byKey(const ValueKey<String>('batch-plus')), findsNothing);
    expect(find.byKey(const ValueKey<String>('extra-batch')), findsNothing);

    expect(find.text('الخميرة'), findsOneWidget);
    expect(shown(tester, 'yeast-used'), '7.5');
    expect(shown(tester, 'yeast-closing'), '4.5');
    expect(find.text('الغاز'), findsOneWidget);
    expect(shown(tester, 'gas-closing'), '5');
  });

  testWidgets('كتابة الوارد تحدّث المتبقي فوراً', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    await tester.enterText(fieldOf('flour-incoming'), '25');
    await settle(tester);

    expect(shown(tester, 'flour-closing'), '53');
  });

  testWidgets('الكسر العشري مقبول: صادر نصف شوال', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    await tester.enterText(fieldOf('flour-outgoing'), '0.5');
    await settle(tester);

    expect(shown(tester, 'flour-closing'), '49.5');
  });

  testWidgets('شوال 25 كجم: الأعداد تتضاعف والمتبقي بالشوال الجديد', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('sack-size')),
        matching: find.text('25 كجم'),
      ),
    );
    await settle(tester);

    expect(fieldText(tester, 'flour-incoming'), '40');
    expect(shown(tester, 'flour-closing'), '96');
    expect(shown(tester, 'flour-used'), '20');
    expect(textOf(tester, 'flour-used-kg'), 'المعجون 500 كجم');
  });

  testWidgets('عجنة 25 كجم من الإنتاج تظهر هنا نصف شوال معجون', (tester) async {
    useTallScreen(tester);
    final day = seedDesignDay();
    stock.seedBatches(day.id, 25, 1);
    await show(tester);

    expect(shown(tester, 'flour-used'), '10.5');
    expect(textOf(tester, 'flour-used-kg'), 'المعجون 525 كجم');
    expect(shown(tester, 'flour-closing'), '47.5');
  });

  testWidgets('الموجود المرحَّل من أمس: للقراءة فقط مع إشارة', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    stock.carriedItems = {StockItem.flour, StockItem.yeast};
    await show(tester);

    expect(fieldOf('flour-opening'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('flour-opening')),
        matching: find.text('40'),
      ),
      findsOneWidget,
    );
    expect(find.text('من متبقي أمس تلقائياً'), findsOneWidget);
    expect(fieldOf('yeast-opening'), findsNothing);
    expect(find.text('الموجود: من متبقي أمس تلقائياً'), findsOneWidget);
    // الغاز لم يُرحَّل (أول يوم له): يُكتب يدوياً.
    expect(fieldOf('gas-opening'), findsOneWidget);
    expect(find.text('كان: من متبقي أمس تلقائياً'), findsNothing);
    // الوارد والصادر يبقيان قابلين للكتابة.
    expect(fieldOf('flour-incoming'), findsOneWidget);
    expect(fieldOf('yeast-incoming'), findsOneWidget);
  });

  testWidgets('الخميرة المستخدمة تلقائية من العجنات: بلا خانة، مع سطر الشرح', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    expect(fieldOf('yeast-used'), findsNothing);
    expect(shown(tester, 'yeast-used'), '7.5');
    expect(textOf(tester, 'yeast-used-note'), 'المستخدم تلقائي: 10 عجنة × 0.75 باكو');
  });

  testWidgets('المتبقي الفعلي أقل من المحسوب: تنبيه «العجانين عشقو» بالفرق', (tester) async {
    useTallScreen(tester);
    final day = seedDesignDay();
    await show(tester);

    // لا عدّ بعد: خانة فارغة ولا تنبيه.
    expect(fieldText(tester, 'yeast-counted'), '');
    expect(find.byKey(const ValueKey<String>('yeast-shortfall')), findsNothing);

    await tester.enterText(fieldOf('yeast-counted'), '3');
    await settle(tester);

    // المحسوب 4.5، والفعلي 3: الفرق 1.5.
    expect(find.text('العجانين عشقو ب 1.5 باكو'), findsOneWidget);
    expect(shown(tester, 'yeast-closing'), '4.5');

    await tester.enterText(fieldOf('yeast-counted'), '0');
    await settle(tester);
    expect(find.text('العجانين عشقو ب 4.5 باكو'), findsOneWidget);

    await tester.enterText(fieldOf('yeast-counted'), '4.5');
    await settle(tester);
    expect(find.byKey(const ValueKey<String>('yeast-shortfall')), findsNothing);

    await tester.enterText(fieldOf('yeast-counted'), '4.25');
    await settle(tester);
    expect(find.text('العجانين عشقو ب 0.25 باكو'), findsOneWidget);

    await tester.enterText(fieldOf('yeast-counted'), '');
    await settle(tester);
    expect(find.byKey(const ValueKey<String>('yeast-shortfall')), findsNothing);
    final saved = (await stock.lines(day.id)).firstWhere((l) => l.item == StockItem.yeast);
    expect(saved.counted, isNull);
  });

  testWidgets('المتبقي الفعلي أكثر من المحسوب: ملاحظة هادئة لا تحذير', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    await tester.enterText(fieldOf('yeast-counted'), '6');
    await settle(tester);

    expect(find.byKey(const ValueKey<String>('yeast-shortfall')), findsNothing);
    expect(
      textOf(tester, 'yeast-surplus'),
      'المتبقي الفعلي أكثر من المحسوب بـ 1.5 باكو. راجع الوارد.',
    );
  });

  testWidgets('يوم مقفل: المتبقي الفعلي المحفوظ يُعرض للقراءة مع التنبيه', (tester) async {
    useTallScreen(tester);
    final day = seedDesignDay(locked: true);
    stock.seedCounted(day.id, StockItem.yeast, 3);
    await show(tester);

    expect(find.byType(TextField), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('yeast-counted')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    expect(find.text('العجانين عشقو ب 1.5 باكو'), findsOneWidget);
  });

  testWidgets('يوم مقفل بلا عدّ: لا صف للمتبقي الفعلي', (tester) async {
    useTallScreen(tester);
    seedDesignDay(locked: true);
    await show(tester);

    expect(find.byKey(const ValueKey<String>('yeast-counted')), findsNothing);
    expect(find.text('المتبقي الفعلي'), findsNothing);
  });

  testWidgets('أول يوم: كل «الموجود» قابل للكتابة بلا إشارة', (tester) async {
    useTallScreen(tester);
    seedDesignDay();
    await show(tester);

    expect(fieldOf('flour-opening'), findsOneWidget);
    expect(fieldOf('yeast-opening'), findsOneWidget);
    expect(fieldOf('gas-opening'), findsOneWidget);
    expect(find.text('من متبقي أمس تلقائياً'), findsNothing);
  });

  testWidgets('متبقٍ سالب يُظهر تنبيهاً', (tester) async {
    useTallScreen(tester);
    final day = days.seedDay(_today);
    stock.seedBatches(day.id, 50, 3);
    await show(tester);

    expect(
      find.text('متبقي أحد الأصناف أقل من صفر. راجع الأرقام المدخلة.'),
      findsOneWidget,
    );
  });

  testWidgets('اليوم المقفل للقراءة فقط: بلا خانات ومفاتيح معطلة', (tester) async {
    useTallScreen(tester);
    seedDesignDay(locked: true);
    await show(tester);

    expect(find.text('اليوم مقفل: للقراءة فقط'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(shown(tester, 'flour-closing'), '48');
  });

  testWidgets('يوم غير مفتوح: زر فتح اليوم ثم تظهر البطاقات', (tester) async {
    useTallScreen(tester);
    await show(tester);

    expect(find.text('لم يُفتح هذا اليوم بعد'), findsOneWidget);
    expect(find.text('الدقيق'), findsNothing);

    await tester.tap(find.text('فتح اليوم'));
    await settle(tester);

    expect(find.text('الدقيق'), findsOneWidget);
    expect(shown(tester, 'flour-used'), '0');
  });
}
