import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:makhbazak/features/settings/settings_screen.dart';

import 'support/fakes.dart';

/// اختبارات شاشة الإعدادات على إعدادات في الذاكرة: تسمية العجين والخميرة لكل عجنة.
void main() {
  const batchKey = ValueKey<String>('settings-batch-size');
  const yeastKey = ValueKey<String>('settings-yeast-per-batch');
  const quarterDough = 'عجين إلا ربع\n37.5 كجم';
  const fullDough = 'عجين كامل\n50 كجم';
  const fullYeast = 'باكو كامل\n1';
  const quarterYeast = 'باكو إلا ربع\n0.75';

  late FakeSettings settings;
  bool? saved;

  setUp(() {
    settings = FakeSettings();
    saved = null;
  });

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

  /// يفتح الإعدادات كشاشة مدفوعة فوق شاشة أخرى (كما في التطبيق)، فيعمل «حفظ».
  Future<void> show(WidgetTester tester) async {
    useTallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => SettingsScreen(settings: settings),
                    ),
                  );
                },
                child: const Text('فتح الإعدادات'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('فتح الإعدادات'));
    await settle(tester);
  }

  double selected(WidgetTester tester, Key key) =>
      tester.widget<SegmentedButton<double>>(find.byKey(key)).selected.single;

  Future<void> tapSegment(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await settle(tester);
  }

  Future<void> fillRequired(WidgetTester tester) async {
    await tester.enterText(find.widgetWithText(TextField, 'سعر عيشة الشباك'), '100');
    await tester.enterText(find.widgetWithText(TextField, 'سعر عيشة التوزيع'), '90');
    await tester.enterText(find.widgetWithText(TextField, 'المستهدف لكل جوال'), '900');
  }

  testWidgets('حجم العجنة: «عجين إلا ربع» 37.5 كجم و«عجين كامل» 50 كجم', (tester) async {
    await show(tester);

    expect(find.text(quarterDough), findsOneWidget);
    expect(find.text(fullDough), findsOneWidget);
    // الافتراضي: عجين كامل.
    expect(selected(tester, batchKey), 50);
  });

  testWidgets('الخميرة في العجنة: باكو كامل (1) أو إلا ربع (0.75)، والافتراضي كامل', (tester) async {
    await show(tester);

    expect(find.text('الخميرة في العجنة الواحدة'), findsOneWidget);
    expect(find.text(fullYeast), findsOneWidget);
    expect(find.text(quarterYeast), findsOneWidget);
    expect(selected(tester, yeastKey), 1);
  });

  testWidgets('اختيار عجين إلا ربع يقترح خميرة إلا ربع ما لم يختر الوكيل غيرها', (tester) async {
    await show(tester);

    await tapSegment(tester, quarterDough);
    expect(selected(tester, batchKey), 37.5);
    expect(selected(tester, yeastKey), 0.75);

    await tapSegment(tester, fullDough);
    expect(selected(tester, yeastKey), 1);
  });

  testWidgets('خميرة اختارها الوكيل بنفسه لا يغيّرها تبديل حجم العجنة', (tester) async {
    await show(tester);

    await tapSegment(tester, quarterDough);
    await tapSegment(tester, fullYeast);
    expect(selected(tester, yeastKey), 1);

    await tapSegment(tester, fullDough);
    await tapSegment(tester, quarterDough);
    expect(selected(tester, batchKey), 37.5);
    expect(selected(tester, yeastKey), 1);
  });

  testWidgets('الحفظ يكتب حجم العجنة والخميرة لكل عجنة ويرجع true', (tester) async {
    await show(tester);
    await fillRequired(tester);
    await tapSegment(tester, quarterDough);

    await tester.tap(find.text('حفظ'));
    await settle(tester);

    expect(settings.saved[SettingKeys.batchSizeKg], 37.5);
    expect(settings.saved[SettingKeys.yeastPerBatch], 0.75);
    expect(settings.saved[SettingKeys.windowPrice], 100);
    expect(saved, isTrue);
  });

  testWidgets('المحفوظ سابقاً يُعرض: عجين إلا ربع مع باكو كامل', (tester) async {
    settings.saved[SettingKeys.batchSizeKg] = 37.5;
    settings.saved[SettingKeys.yeastPerBatch] = 1;
    await show(tester);

    expect(selected(tester, batchKey), 37.5);
    expect(selected(tester, yeastKey), 1);
    // الخميرة المحفوظة مخالفة لحجم العجنة فتُعدّ مختارة بيد الوكيل: لا تتبع التبديل.
    await tapSegment(tester, fullDough);
    await tapSegment(tester, quarterDough);
    expect(selected(tester, yeastKey), 1);
  });

  testWidgets('بلا خميرة محفوظة: تتبع حجم العجنة المحفوظ (37.5 ← إلا ربع)', (tester) async {
    settings.saved[SettingKeys.batchSizeKg] = 37.5;
    await show(tester);

    expect(selected(tester, yeastKey), 0.75);
  });
}
