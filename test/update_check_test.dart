import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/app/diagnostics.dart';
import 'package:makhbazak/core/secret_store.dart';
import 'package:makhbazak/core/update_check.dart';
import 'package:makhbazak/data/update_checker.dart';
import 'package:makhbazak/features/contact/external_links.dart';
import 'package:makhbazak/features/update/update_banner.dart';
import 'package:makhbazak/features/update/update_controller.dart';
import 'package:makhbazak/features/update/update_screen.dart';

class _FakeChecker implements UpdateChecker {
  _FakeChecker({this.configured = true, this.manifest, this.error});

  final bool configured;
  UpdateManifest? manifest;
  String? error;
  int fetches = 0;

  @override
  bool get isConfigured => configured;

  @override
  Future<UpdateManifest> fetch() async {
    fetches++;
    final message = error;
    if (message != null) {
      throw UpdateException(message);
    }
    return manifest!;
  }
}

class _FakeLinks implements ExternalLinks {
  _FakeLinks({this.succeeds = true});

  final bool succeeds;
  final List<Uri> opened = <Uri>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return succeeds;
  }
}

const UpdateManifest _newer = UpdateManifest(
  build: 3,
  name: '1.0.2',
  url: 'https://example.com/makhbazak-1.0.2.apk',
  notes: 'إصلاحات',
);

String _json({Object? build = 3, Object? name = '1.0.2', Object? url = 'https://example.com/a.apk', Object? notes}) {
  return jsonEncode(<String, Object?>{'build': build, 'name': name, 'url': url, 'notes': notes});
}

/// فحص التحديث: تحليل الملف، المتحكم (يوم بين فحصين، تذكّر ما وُجد، الفشل)،
/// والشريط والشاشة. لا اتصال حقيقي: الجالب مزيّف.
void main() {
  group('parseBuildNumber', () {
    test('رقم البناء بعد علامة +', () {
      expect(parseBuildNumber('1.0.0+1'), 1);
      expect(parseBuildNumber('2.3.4+17'), 17);
    });

    test('بلا + أو رقم غير صالح ← null', () {
      expect(parseBuildNumber('1.0.0'), isNull);
      expect(parseBuildNumber('1.0.0+x'), isNull);
      expect(parseBuildNumber('1.0.0+0'), isNull);
    });

    test('نسخة التطبيق الحالية فيها رقم بناء', () {
      expect(parseBuildNumber(appBuildLabel), isNotNull);
    });
  });

  group('parseUpdateManifest', () {
    test('ملف صالح', () {
      final manifest = parseUpdateManifest(_json(notes: '  ميزة جديدة  '));
      expect(manifest.build, 3);
      expect(manifest.name, '1.0.2');
      expect(manifest.url, 'https://example.com/a.apk');
      expect(manifest.notes, 'ميزة جديدة');
    });

    test('notes اختياري', () {
      expect(parseUpdateManifest(_json()).notes, '');
      final noKey = parseUpdateManifest('{"build":2,"name":"1.0.1","url":"https://a.b/c"}');
      expect(noKey.notes, '');
    });

    test('الملاحظات الطويلة تُقصّ', () {
      expect(parseUpdateManifest(_json(notes: 'ا' * 900)).notes.length, 400);
    });

    test('ما يُرفض', () {
      for (final bad in <String>[
        'ليس json',
        '[1,2]',
        '"نص"',
        _json(build: 0),
        _json(build: '3'),
        _json(build: 2.5),
        _json(build: null),
        _json(name: ''),
        _json(name: '  '),
        _json(name: 7),
        _json(name: 'ا' * 41),
        _json(url: 'http://example.com/a.apk'),
        _json(url: 'ftp://example.com/a.apk'),
        _json(url: 'https://'),
        _json(url: ''),
        _json(url: null),
      ]) {
        expect(() => parseUpdateManifest(bad), throwsA(isA<UpdateException>()), reason: bad);
      }
    });

    test('الملف الكبير يُرفض', () {
      expect(
        () => parseUpdateManifest(_json(notes: 'x' * (maxManifestChars + 1))),
        throwsA(isA<UpdateException>()),
      );
    });

    test('toJson يُقرأ كما هو', () {
      final back = parseUpdateManifest(_newer.toJson());
      expect(back.build, _newer.build);
      expect(back.name, _newer.name);
      expect(back.url, _newer.url);
      expect(back.notes, _newer.notes);
    });

    test('isNewerThan يقارن رقم البناء فقط', () {
      expect(_newer.isNewerThan(2), isTrue);
      expect(_newer.isNewerThan(3), isFalse);
      expect(_newer.isNewerThan(9), isFalse);
    });
  });

  group('HttpUpdateChecker', () {
    test('بلا عنوان غير مهيّأ ولا يفحص', () async {
      const checker = HttpUpdateChecker();
      expect(checker.isConfigured, isFalse);
      await expectLater(checker.fetch(), throwsA(isA<UpdateException>()));
    });

    test('بعنوان يصير مهيّأً', () {
      expect(const HttpUpdateChecker(url: 'https://example.com/v.json').isConfigured, isTrue);
    });
  });

  group('UpdateController', () {
    late MemorySecretStore secrets;
    late DateTime now;

    setUp(() {
      secrets = MemorySecretStore();
      now = DateTime.utc(2027, 1, 10, 8);
    });

    UpdateController make(_FakeChecker checker, {int build = 1, MemorySecretStore? store}) {
      return UpdateController(
        checker: checker,
        secrets: store ?? secrets,
        currentBuild: build,
        clock: () => now,
      );
    }

    test('غير مهيّأ: لا فحص ولا شيء ظاهر', () async {
      final checker = _FakeChecker(configured: false);
      final updates = make(checker);

      await updates.autoCheck();
      await updates.check();

      expect(checker.fetches, 0);
      expect(updates.isConfigured, isFalse);
      expect(updates.hasUpdate, isFalse);
      expect(updates.status, UpdateStatus.idle);
    });

    test('التحقق التلقائي الموقوف لا يفحص، واليدوي يعمل', () async {
      await secrets.write(updateAutoKey, '0');
      final checker = _FakeChecker(manifest: _newer);
      final updates = make(checker);

      await updates.autoCheck();
      expect(checker.fetches, 0);
      expect(updates.autoEnabled, isFalse);

      await updates.check();
      expect(checker.fetches, 1);
      expect(updates.hasUpdate, isTrue);
    });

    test('فحص تلقائي واحد كل يوم', () async {
      final checker = _FakeChecker(manifest: _newer);
      final updates = make(checker);

      await updates.autoCheck();
      expect(checker.fetches, 1);

      now = now.add(const Duration(hours: 5));
      await updates.autoCheck();
      expect(checker.fetches, 1);

      now = now.add(const Duration(hours: 20));
      await updates.autoCheck();
      expect(checker.fetches, 2);
    });

    test('آخر فحص في المستقبل (ساعة تغيّرت) لا يمنع الفحص', () async {
      await secrets.write(updateLastCheckKey, now.add(const Duration(days: 30)).toIso8601String());
      final checker = _FakeChecker(manifest: _newer);

      await make(checker).autoCheck();

      expect(checker.fetches, 1);
    });

    test('نسخة أحدث: تظهر وتبقى بعد إعادة التشغيل بلا إنترنت', () async {
      final updates = make(_FakeChecker(manifest: _newer));

      await updates.check();

      expect(updates.status, UpdateStatus.available);
      expect(updates.hasUpdate, isTrue);
      expect(updates.manifest!.name, '1.0.2');
      expect(updates.error, isNull);
      expect(updates.lastChecked, now);

      final offline = make(_FakeChecker(error: 'لا إنترنت'));
      await offline.load();
      expect(offline.hasUpdate, isTrue);
      expect(offline.status, UpdateStatus.available);
    });

    test('بعد تثبيت التحديث يختفي ما كان محفوظاً', () async {
      await make(_FakeChecker(manifest: _newer)).check();

      final installed = make(_FakeChecker(error: 'x'), build: 3);
      await installed.load();

      expect(installed.hasUpdate, isFalse);
      expect(await secrets.read(updateFoundKey), isNull);
    });

    test('نفس النسخة أو أقدم: «على آخر نسخة» ويمسح المحفوظ', () async {
      await make(_FakeChecker(manifest: _newer)).check();
      final updates = make(_FakeChecker(manifest: _newer), build: 3);

      await updates.check();

      expect(updates.status, UpdateStatus.upToDate);
      expect(updates.hasUpdate, isFalse);
      expect(await secrets.read(updateFoundKey), isNull);
    });

    test('الفشل: رسالة ولا يُسجَّل كفحص ناجح (يُعاد تلقائياً)', () async {
      final checker = _FakeChecker(error: 'تعذر الاتصال بالإنترنت');
      final updates = make(checker);

      await updates.autoCheck();

      expect(updates.status, UpdateStatus.failed);
      expect(updates.error, 'تعذر الاتصال بالإنترنت');
      expect(updates.lastChecked, isNull);
      expect(await secrets.read(updateLastCheckKey), isNull);

      now = now.add(const Duration(minutes: 5));
      await updates.autoCheck();
      expect(checker.fetches, 2);
    });

    test('فشل بعد أن وُجد تحديث: يبقى التحديث ظاهراً مع رسالة الفشل', () async {
      final checker = _FakeChecker(manifest: _newer);
      final updates = make(checker);
      await updates.check();

      checker.error = 'تعذر الاتصال بالإنترنت';
      await updates.check();

      expect(updates.status, UpdateStatus.available);
      expect(updates.hasUpdate, isTrue);
      expect(updates.error, 'تعذر الاتصال بالإنترنت');
    });

    test('إيقاف التحقق التلقائي يُحفظ', () async {
      final updates = make(_FakeChecker(manifest: _newer));
      await updates.load();

      await updates.setAutoEnabled(false);

      expect(updates.autoEnabled, isFalse);
      expect(await secrets.read(updateAutoKey), '0');
      final again = make(_FakeChecker(manifest: _newer));
      await again.load();
      expect(again.autoEnabled, isFalse);

      await again.setAutoEnabled(true);
      expect(await secrets.read(updateAutoKey), '1');
    });
  });

  group('الواجهة', () {
    late MemorySecretStore secrets;
    late List<String> clipboard;

    setUp(() {
      secrets = MemorySecretStore();
      clipboard = <String>[];
    });

    UpdateController make(_FakeChecker checker) => UpdateController(
          checker: checker,
          secrets: secrets,
          currentBuild: 1,
          clock: () => DateTime.utc(2027, 1, 10, 8),
        );

    void bigSurface(WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 9000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    Future<_FakeLinks> showScreen(
      WidgetTester tester,
      UpdateController updates, {
      bool linksSucceed = true,
    }) async {
      bigSurface(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final arguments = call.arguments as Map<Object?, Object?>;
            clipboard.add(arguments['text']! as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final links = _FakeLinks(succeeds: linksSucceed);
      await tester.pumpWidget(MaterialApp(home: UpdateScreen(updates: updates, links: links)));
      await tester.pump();
      await tester.pump();
      return links;
    }

    testWidgets('الشريط: مخفي بلا تحديث، وظاهر مع اسم النسخة ويفتح عند اللمس', (tester) async {
      bigSurface(tester);
      final updates = make(_FakeChecker(manifest: _newer));
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: UpdateBanner(updates: updates, onTap: () => taps++)),
        ),
      );
      expect(find.byKey(const ValueKey<String>('update-banner')), findsNothing);

      await updates.check();
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('update-banner')), findsOneWidget);
      expect(find.textContaining('1.0.2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('update-banner')));
      expect(taps, 1);
    });

    testWidgets('غير مهيّأة: شرح وتلجرام بلا أزرار فحص', (tester) async {
      await showScreen(tester, make(_FakeChecker(configured: false)));

      expect(find.byKey(const ValueKey<String>('update-disabled')), findsOneWidget);
      expect(find.textContaining('t.me/makhbzak'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('update-check')), findsNothing);
      expect(find.byKey(const ValueKey<String>('update-auto')), findsNothing);
      expect(
        tester.widget<SelectableText>(find.byKey(const ValueKey<String>('update-current'))).data,
        appBuildLabel,
      );
    });

    testWidgets('«تحقق الآن» بلا جديد: أنت على آخر نسخة', (tester) async {
      final checker = _FakeChecker(manifest: const UpdateManifest(build: 1, name: '1.0.0', url: 'https://a.b/c'));
      await showScreen(tester, make(checker));
      expect(find.text('لم يتم الفحص بعد.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('update-check')));
      await tester.pump();
      await tester.pump();

      expect(checker.fetches, 1);
      expect(find.text('أنت على آخر نسخة.'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('update-available')), findsNothing);
    });

    testWidgets('نسخة جديدة: بطاقة بالملاحظات وزر تنزيل يفتح الرابط', (tester) async {
      final links = await showScreen(tester, make(_FakeChecker(manifest: _newer)));

      await tester.tap(find.byKey(const ValueKey<String>('update-check')));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('update-available')), findsOneWidget);
      expect(find.text('نسخة جديدة متاحة: 1.0.2'), findsOneWidget);
      expect(find.text('إصلاحات'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('update-download')));
      await tester.pump();

      expect(links.opened.single.toString(), 'https://example.com/makhbazak-1.0.2.apk');
      expect(find.byKey(const ValueKey<String>('update-info')), findsNothing);
    });

    testWidgets('تعذّر فتح الرابط: يُنسخ للحافظة', (tester) async {
      await showScreen(tester, make(_FakeChecker(manifest: _newer)), linksSucceed: false);
      await tester.tap(find.byKey(const ValueKey<String>('update-check')));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('update-download')));
      await tester.pump();

      expect(clipboard, ['https://example.com/makhbazak-1.0.2.apk']);
      expect(find.byKey(const ValueKey<String>('update-info')), findsOneWidget);
    });

    testWidgets('فشل الفحص يعرض رسالته', (tester) async {
      await showScreen(tester, make(_FakeChecker(error: 'تعذر الاتصال بالإنترنت')));

      await tester.tap(find.byKey(const ValueKey<String>('update-check')));
      await tester.pump();
      await tester.pump();

      expect(find.text('تعذر الاتصال بالإنترنت'), findsOneWidget);
    });

    testWidgets('مفتاح التحقق التلقائي يحفظ اختيار المستخدم', (tester) async {
      await showScreen(tester, make(_FakeChecker(manifest: _newer)));
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey<String>('update-auto'))).value, isTrue);

      await tester.tap(find.byKey(const ValueKey<String>('update-auto')));
      await tester.pump();
      await tester.pump();

      expect(await secrets.read(updateAutoKey), '0');
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey<String>('update-auto'))).value, isFalse);
    });
  });
}
