import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/privacy.dart';
import 'package:makhbazak/features/privacy/privacy_screen.dart';
import 'package:makhbazak/features/privacy/privacy_text.dart';

/// موافقة الخصوصية: القيمة المحفوظة، ثم الشاشة (موافقة / رفض / قراءة).
void main() {
  group('الموافقة المحفوظة', () {
    final now = DateTime.utc(2026, 11, 24, 10, 30);

    test('الصيغة: رقم النسخة ثم الوقت بتوقيت UTC', () {
      expect(privacyConsentRecord(now), '$privacyPolicyVersion|2026-11-24T10:30:00.000Z');
    });

    test('ما يُحفظ يُقرأ كما هو', () {
      final parsed = parsePrivacyConsent(privacyConsentRecord(now));
      expect(parsed, isNotNull);
      expect(parsed!.isAtSameMomentAs(now), isTrue);
    });

    test('لا قيمة أو نسخة أقدم أو تالفة: لا موافقة', () {
      expect(parsePrivacyConsent(null), isNull);
      expect(parsePrivacyConsent(''), isNull);
      expect(parsePrivacyConsent('0|${now.toIso8601String()}'), isNull);
      expect(parsePrivacyConsent('${privacyPolicyVersion + 1}|${now.toIso8601String()}'), isNull);
      expect(parsePrivacyConsent('$privacyPolicyVersion|ليس-وقتاً'), isNull);
      expect(parsePrivacyConsent('$privacyPolicyVersion'), isNull);
      expect(parsePrivacyConsent('$privacyPolicyVersion|a|b'), isNull);
    });
  });

  group('النص', () {
    test('قسم واحد فقط لإخلاء المسؤولية، وكل قسم له بنود', () {
      expect(privacySections.where((s) => s.warning).length, 1);
      expect(privacySections.where((s) => s.warning).single.title, contains('إخلاء مسؤولية'));
      for (final section in privacySections) {
        expect(section.title.trim(), isNotEmpty);
        expect(section.points, isNotEmpty);
      }
    });
  });

  group('شاشة الموافقة', () {
    Future<void> show(
      WidgetTester tester, {
      Future<void> Function()? onAccept,
      DateTime? acceptedAt,
      VoidCallback? onExit,
    }) async {
      tester.view.physicalSize = const Size(800, 9000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: PrivacyScreen(onAccept: onAccept, acceptedAt: acceptedAt, onExit: onExit),
        ),
      );
      await tester.pump();
    }

    testWidgets('تعرض المعلومات المحفوظة وما لا يُجمع والإخلاء والموافقة', (tester) async {
      await show(tester, onAccept: () async {});

      for (final section in privacySections) {
        expect(find.text(section.title), findsOneWidget);
      }
      expect(find.text('المعلومات التي يحفظها التطبيق على هاتفك'), findsOneWidget);
      expect(find.text('ما لا يجمعه التطبيق'), findsOneWidget);
      expect(find.text('إخلاء مسؤولية المطوّر'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('privacy-accept')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('privacy-decline')), findsOneWidget);
    });

    testWidgets('«أوافق» يستدعي الحفظ مرة واحدة', (tester) async {
      var accepted = 0;
      await show(tester, onAccept: () async => accepted++);

      await tester.tap(find.byKey(const ValueKey<String>('privacy-accept')));
      await tester.pump();

      expect(accepted, 1);
    });

    testWidgets('فشل الحفظ يُظهر رسالة ويُبقي الزرين', (tester) async {
      await show(tester, onAccept: () async => throw StateError('عطل'));

      await tester.tap(find.byKey(const ValueKey<String>('privacy-accept')));
      await tester.pump();

      expect(find.textContaining('تعذر حفظ الموافقة'), findsOneWidget);
      final accept = tester.widget<FilledButton>(find.byKey(const ValueKey<String>('privacy-accept')));
      expect(accept.onPressed, isNotNull);
    });

    testWidgets('«لا أوافق» لا يحفظ شيئاً ويعرض أن التطبيق لا يعمل بلا موافقة', (tester) async {
      var accepted = 0;
      await show(tester, onAccept: () async => accepted++);

      await tester.tap(find.byKey(const ValueKey<String>('privacy-decline')));
      await tester.pump();

      expect(accepted, 0);
      expect(find.byKey(const ValueKey<String>('privacy-declined-title')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('privacy-accept')), findsNothing);
    });

    testWidgets('بعد الرفض: «مراجعة النص» يعود للنص، و«خروج» يستدعي الخروج', (tester) async {
      var exits = 0;
      await show(tester, onAccept: () async {}, onExit: () => exits++);

      await tester.tap(find.byKey(const ValueKey<String>('privacy-decline')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('privacy-exit')));
      await tester.pump();
      expect(exits, 1);

      await tester.tap(find.byKey(const ValueKey<String>('privacy-review')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('privacy-accept')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('privacy-declined-title')), findsNothing);
    });

    testWidgets('وضع القراءة: بلا أزرار موافقة، ويعرض تاريخ الموافقة', (tester) async {
      await show(tester, acceptedAt: DateTime(2026, 11, 24, 10));

      expect(find.byKey(const ValueKey<String>('privacy-accept')), findsNothing);
      expect(find.byKey(const ValueKey<String>('privacy-decline')), findsNothing);
      expect(find.text('وافقت على هذا النص بتاريخ 2026-11-24.'), findsOneWidget);
      expect(find.text('إخلاء مسؤولية المطوّر'), findsOneWidget);
    });

    testWidgets('وضع القراءة بلا تاريخ لا يعرض سطر الموافقة', (tester) async {
      await show(tester);

      expect(find.byKey(const ValueKey<String>('privacy-accepted-at')), findsNothing);
    });
  });
}
