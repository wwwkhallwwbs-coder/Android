import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/features/contact/contact_screen.dart';
import 'package:makhbazak/features/contact/external_links.dart';

/// بديل لا يفتح تطبيقاً حقيقياً: يسجّل الروابط ويرجع نجاحاً أو فشلاً.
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

/// شاشة التواصل: أرقام المطوّر، فتح واتساب والبريد، والنسخ عند تعذّر الفتح.
void main() {
  late List<String> clipboard;

  setUp(() {
    clipboard = <String>[];
  });

  Future<_FakeLinks> show(WidgetTester tester, {bool succeeds = true}) async {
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
    final links = _FakeLinks(succeeds: succeeds);
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ContactScreen(links: links)));
    await tester.pump();
    return links;
  }

  String shown(WidgetTester tester, String key) =>
      tester.widget<SelectableText>(find.byKey(ValueKey<String>(key))).data!;

  test('بيانات المطوّر كما طلبها صاحب التطبيق', () {
    expect(developerWhatsAppDisplay, '+249993985323');
    expect(developerWhatsAppUri.toString(), 'https://wa.me/249993985323');
    expect(developerEmail, 'www.khallwwbs@gmail.com');
    expect(developerEmailUri.scheme, 'mailto');
    expect(developerEmailUri.toString(), startsWith('mailto:www.khallwwbs@gmail.com'));
    expect(developerTelegramUri.toString(), 'https://t.me/makhbzak');
  });

  testWidgets('تعرض رقم واتساب والبريد وقناة تلجرام', (tester) async {
    await show(tester);

    expect(find.text('التواصل مع المطور'), findsOneWidget);
    expect(shown(tester, 'contact-whatsapp-value'), '+249993985323');
    expect(shown(tester, 'contact-email-value'), 'www.khallwwbs@gmail.com');
    expect(shown(tester, 'contact-telegram-value'), 't.me/makhbzak');
    expect(find.byKey(const ValueKey<String>('contact-message')), findsNothing);
  });

  testWidgets('«فتح واتساب» يفتح الرابط المباشر بلا رسالة', (tester) async {
    final links = await show(tester);

    await tester.tap(find.byKey(const ValueKey<String>('contact-whatsapp')));
    await tester.pump();

    expect(links.opened, [developerWhatsAppUri]);
    expect(find.byKey(const ValueKey<String>('contact-message')), findsNothing);
    expect(clipboard, isEmpty);
  });

  testWidgets('«إرسال بريد» يفتح رابط mailto', (tester) async {
    final links = await show(tester);

    await tester.tap(find.byKey(const ValueKey<String>('contact-email')));
    await tester.pump();

    expect(links.opened, [developerEmailUri]);
    expect(clipboard, isEmpty);
  });

  testWidgets('«فتح القناة» يفتح رابط تلجرام، وإن تعذّر ينسخه', (tester) async {
    final links = await show(tester);
    await tester.tap(find.byKey(const ValueKey<String>('contact-telegram')));
    await tester.pump();
    expect(links.opened, [developerTelegramUri]);
    expect(clipboard, isEmpty);

    final failing = await show(tester, succeeds: false);
    await tester.tap(find.byKey(const ValueKey<String>('contact-telegram')));
    await tester.pump();
    expect(failing.opened, [developerTelegramUri]);
    expect(clipboard, ['https://t.me/makhbzak']);
    expect(find.textContaining('تعذر فتح تلجرام'), findsOneWidget);
  });

  testWidgets('تعذّر فتح واتساب: ينسخ الرقم ويشرح', (tester) async {
    final links = await show(tester, succeeds: false);

    await tester.tap(find.byKey(const ValueKey<String>('contact-whatsapp')));
    await tester.pump();

    expect(links.opened, [developerWhatsAppUri]);
    expect(clipboard, ['+249993985323']);
    expect(find.textContaining('تعذر فتح واتساب'), findsOneWidget);
  });

  testWidgets('تعذّر فتح البريد: ينسخ العنوان ويشرح', (tester) async {
    await show(tester, succeeds: false);

    await tester.tap(find.byKey(const ValueKey<String>('contact-email')));
    await tester.pump();

    expect(clipboard, ['www.khallwwbs@gmail.com']);
    expect(find.textContaining('تعذر فتح تطبيق البريد'), findsOneWidget);
  });

  testWidgets('أزرار النسخ تنسخ دون فتح أي تطبيق', (tester) async {
    final links = await show(tester);

    await tester.tap(find.byKey(const ValueKey<String>('contact-whatsapp-copy')));
    await tester.pump();
    expect(clipboard, ['+249993985323']);
    expect(find.text('تم نسخ الرقم'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('contact-email-copy')));
    await tester.pump();
    expect(clipboard, ['+249993985323', 'www.khallwwbs@gmail.com']);
    expect(find.text('تم نسخ العنوان'), findsOneWidget);

    expect(links.opened, isEmpty);
  });

  testWidgets('نجاح الفتح بعد فشل يخفي الرسالة القديمة', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const ValueKey<String>('contact-whatsapp-copy')));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('contact-message')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('contact-whatsapp')));
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('contact-message')), findsNothing);
  });
}
