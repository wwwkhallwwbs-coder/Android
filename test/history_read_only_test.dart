import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/features/history/history_controller.dart';
import 'package:makhbazak/features/history/history_screen.dart';

import 'support/fakes.dart';

/// «الأيام السابقة» بعد انتهاء الاشتراك: تبقى للمراجعة، بلا أي زر طلب تعديل.
void main() {
  late FakeHistory repo;
  late HistoryController controller;

  setUp(() {
    repo = FakeHistory()..seedClosed('2026-11-18', bankajiRemitted: 500000);
    controller = HistoryController(
      history: repo,
      clock: () => DateTime(2026, 11, 24, 10),
    );
  });

  Future<void> show(WidgetTester tester, {required bool readOnly}) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryPanel(
            controller: controller,
            header: const SizedBox.shrink(),
            readOnly: readOnly,
          ),
        ),
      ),
    );
    unawaited(controller.ensureLoaded());
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> openDay(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('history-day-2026-11-18')));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('العادي: زر طلب التعديل وزر اليوم ظاهران', (tester) async {
    await show(tester, readOnly: false);
    expect(find.byKey(const ValueKey<String>('edit-request-open')), findsOneWidget);

    await openDay(tester);
    expect(find.byKey(const ValueKey<String>('day-sheet-request')), findsOneWidget);
  });

  testWidgets('القراءة فقط: الأيام والأرقام تُعرض وبلا أي زر طلب تعديل', (tester) async {
    await show(tester, readOnly: true);

    expect(find.byKey(const ValueKey<String>('history-day-2026-11-18')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('edit-request-open')), findsNothing);

    await openDay(tester);
    expect(find.byKey(const ValueKey<String>('day-sheet-title')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('day-sheet-request')), findsNothing);
  });
}
