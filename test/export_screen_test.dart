import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/export_repository.dart';
import 'package:makhbazak/features/export/data_sharer.dart';
import 'package:makhbazak/features/export/export_screen.dart';
import 'package:sqflite/sqflite.dart';

class _NoDatabase extends Fake implements Database {}

class _FakeExport extends ExportRepository {
  _FakeExport({this.fail = false}) : super(_NoDatabase(), bakeryId: 'bakery');

  final bool fail;
  int builds = 0;

  @override
  Future<ExportBundle> build({required DateTime now, required String appVersion}) async {
    builds++;
    if (fail) {
      throw StateError('عطل تجريبي');
    }
    return const ExportBundle(
      json: '{"format":"makhbazak-backup"}',
      csv: '﻿x',
      closedDays: 3,
      rows: 42,
    );
  }
}

class _FakeSharer implements DataSharer {
  _FakeSharer({this.fail = false});

  final bool fail;
  final List<List<ExportFile>> shared = <List<ExportFile>>[];
  final List<String> subjects = <String>[];

  @override
  Future<void> share(List<ExportFile> files, {required String subject}) async {
    if (fail) {
      throw StateError('تعذرت المشاركة');
    }
    shared.add(files);
    subjects.add(subject);
  }
}

/// شاشة «تصدير البيانات»: تجهّز ملفي JSON وCSV وتسلّمهما للمشاركة، وتعرض الخطأ.
void main() {
  Future<void> show(WidgetTester tester, _FakeExport export, _FakeSharer sharer) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ExportScreen(
          export: export,
          sharer: sharer,
          clock: () => DateTime(2027, 1, 15, 10),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> run(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('export-button')));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('تشرح الملفين قبل التصدير ولا تصدّر من تلقاء نفسها', (tester) async {
    final export = _FakeExport();
    await show(tester, export, _FakeSharer());

    expect(find.text('نسخة كاملة (JSON)'), findsOneWidget);
    expect(find.text('حسابات الأيام (CSV)'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('export-message')), findsNothing);
    expect(export.builds, 0);
  });

  testWidgets('التصدير يسلّم ملفين باسمين بتاريخ اليوم ويعرض الملخص', (tester) async {
    final export = _FakeExport();
    final sharer = _FakeSharer();
    await show(tester, export, sharer);

    await run(tester);

    expect(export.builds, 1);
    final files = sharer.shared.single;
    expect(files.map((f) => f.name), [
      'makhbazak-backup-2027-01-15.json',
      'makhbazak-days-2027-01-15.csv',
    ]);
    expect(files.map((f) => f.mimeType), ['application/json', 'text/csv']);
    expect(files.first.content, '{"format":"makhbazak-backup"}');
    expect(sharer.subjects.single, contains('2027-01-15'));
    final message =
        tester.widget<Text>(find.byKey(const ValueKey<String>('export-message'))).data!;
    expect(message, contains('3 أيام'));
    expect(message, contains('42 صفاً'));
  });

  testWidgets('فشل التجهيز يعرض رسالة ولا يشارك شيئاً', (tester) async {
    final sharer = _FakeSharer();
    await show(tester, _FakeExport(fail: true), sharer);

    await run(tester);

    expect(sharer.shared, isEmpty);
    final message =
        tester.widget<Text>(find.byKey(const ValueKey<String>('export-message'))).data!;
    expect(message, startsWith('تعذر التصدير'));
    expect(message, contains('عطل تجريبي'));
  });

  testWidgets('فشل المشاركة يعرض رسالة، ويمكن المحاولة من جديد', (tester) async {
    final export = _FakeExport();
    await show(tester, export, _FakeSharer(fail: true));

    await run(tester);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey<String>('export-message'))).data,
      startsWith('تعذر التصدير'),
    );

    await run(tester);
    expect(export.builds, 2);
  });
}
