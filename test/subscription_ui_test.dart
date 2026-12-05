import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/activation.dart';
import 'package:makhbazak/core/license.dart';
import 'package:makhbazak/features/contact/external_links.dart';
import 'package:makhbazak/features/subscription/license_banner.dart';
import 'package:makhbazak/features/subscription/subscription_panel.dart';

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

LicenseState _free({String today = '2026-12-04'}) =>
    evaluateLicense(today: today);

LicenseState _active({String today = '2027-01-15', String until = '2027-02-09'}) =>
    evaluateLicense(today: today, validUntil: until);

LicenseState _expired() => evaluateLicense(today: '2027-01-15');

/// شريط الترخيص ولوحة الاشتراك: حالة مجانية/فعّالة/منتهية، تواصل المطوّر
/// (واتساب وبريد وقناة تلجرام)، تفعيل الرمز، وتصدير البيانات.
void main() {
  group('LicenseBanner.textFor', () {
    test('مجاني: التاريخ والأيام المتبقية والتنبيه بالاشتراك', () {
      expect(
        LicenseBanner.textFor(_free()),
        'مجاني حتى 31 ديسمبر 2026 · باقي 27 يوم · بعدها يلزم اشتراك',
      );
    });

    test('اشتراك بعيد الانتهاء بلا شريط', () {
      expect(LicenseBanner.textFor(_active()), isNull);
    });

    test('اشتراك ينتهي قريباً وآخر يوم فيه', () {
      expect(
        LicenseBanner.textFor(_active(today: '2027-02-04')),
        'ينتهي اشتراكك بعد 5 أيام · اضغط للتجديد',
      );
      expect(
        LicenseBanner.textFor(_active(today: '2027-02-09')),
        'ينتهي اشتراكك اليوم · اضغط للتجديد',
      );
    });

    test('المنتهي بلا شريط (له شاشة القراءة فقط)', () {
      expect(LicenseBanner.textFor(_expired()), isNull);
    });
  });

  group('LicenseBanner', () {
    Future<void> show(WidgetTester tester, LicenseState state, VoidCallback onTap) async {
      tester.view.physicalSize = const Size(800, 9000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LicenseBanner(state: state, onTap: onTap))),
      );
      await tester.pump();
    }

    testWidgets('يظهر ويفتح الاشتراك باللمس', (tester) async {
      var taps = 0;
      await show(tester, _free(), () => taps++);

      expect(find.byKey(const ValueKey<String>('license-banner')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('license-banner')));
      expect(taps, 1);
    });

    testWidgets('لا يظهر للمنتهي ولا للاشتراك البعيد', (tester) async {
      await show(tester, _expired(), () {});
      expect(find.byKey(const ValueKey<String>('license-banner')), findsNothing);

      await show(tester, _active(), () {});
      expect(find.byKey(const ValueKey<String>('license-banner')), findsNothing);
    });
  });

  group('SubscriptionPanel', () {
    late List<String> clipboard;

    setUp(() {
      clipboard = <String>[];
    });

    Future<_FakeLinks> show(
      WidgetTester tester, {
      required LicenseState license,
      Future<String?> Function(String code)? onSubmit,
      bool firstRun = false,
      VoidCallback? onExport,
      bool linksSucceed = true,
    }) async {
      tester.view.physicalSize = const Size(800, 9000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SubscriptionPanel(
              license: license,
              deviceCode: 'K7QZ2MWD4A',
              onSubmit: onSubmit ?? (_) async => null,
              links: links,
              firstRun: firstRun,
              onExport: onExport,
            ),
          ),
        ),
      );
      await tester.pump();
      return links;
    }

    String textOf(WidgetTester tester, String key) =>
        tester.widget<SelectableText>(find.byKey(ValueKey<String>(key))).data!;

    testWidgets('المجاني: التاريخ ويُبقي كود الجهاز وكل وسائل التواصل', (tester) async {
      await show(tester, license: _free());

      expect(find.text('الاستخدام مجاني حتى 31 ديسمبر 2026'), findsOneWidget);
      expect(textOf(tester, 'device-code'), formatDeviceCode('K7QZ2MWD4A'));
      expect(find.byKey(const ValueKey<String>('subscribe-whatsapp')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('subscribe-email')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('subscribe-telegram')), findsOneWidget);
      final info = textOf(tester, 'subscribe-contact-info');
      expect(info, contains(developerWhatsAppDisplay));
      expect(info, contains(developerEmail));
      expect(info, contains(developerTelegramDisplay));
    });

    testWidgets('المنتهي: رسالة القراءة فقط، والجهاز الجديد رسالة أخرى', (tester) async {
      await show(tester, license: _expired());
      expect(find.text('انتهت صلاحية التطبيق'), findsOneWidget);

      await show(tester, license: _expired(), firstRun: true);
      expect(find.text('انتهت الفترة المجانية'), findsOneWidget);
    });

    testWidgets('بطاقة التصدير تظهر فقط حين يُمرَّر الإجراء', (tester) async {
      await show(tester, license: _expired());
      expect(find.byKey(const ValueKey<String>('subscribe-export')), findsNothing);

      var exports = 0;
      await show(tester, license: _expired(), onExport: () => exports++);
      await tester.tap(find.byKey(const ValueKey<String>('subscribe-export')));
      expect(exports, 1);
    });

    testWidgets('واتساب يفتح برسالة فيها كود الجهاز', (tester) async {
      final links = await show(tester, license: _expired());

      await tester.tap(find.byKey(const ValueKey<String>('subscribe-whatsapp')));
      await tester.pump();

      expect(links.opened.single.host, 'wa.me');
      expect(links.opened.single.queryParameters['text'], contains('K7QZ2-MWD4A'));
    });

    testWidgets('تلجرام يفتح القناة بلا كود الجهاز', (tester) async {
      final links = await show(tester, license: _expired());

      await tester.tap(find.byKey(const ValueKey<String>('subscribe-telegram')));
      await tester.pump();

      expect(links.opened, [developerTelegramUri]);
      expect(developerTelegramUri.toString(), 'https://t.me/makhbzak');
    });

    testWidgets('تعذّر فتح تلجرام ينسخ رابط القناة', (tester) async {
      await show(tester, license: _expired(), linksSucceed: false);

      await tester.tap(find.byKey(const ValueKey<String>('subscribe-telegram')));
      await tester.pump();

      expect(clipboard, ['https://t.me/makhbzak']);
      expect(find.byKey(const ValueKey<String>('subscribe-info')), findsOneWidget);
    });

    testWidgets('تعذّر فتح واتساب ينسخ كود الجهاز ويعرض أرقام التواصل', (tester) async {
      await show(tester, license: _expired(), linksSucceed: false);

      await tester.tap(find.byKey(const ValueKey<String>('subscribe-whatsapp')));
      await tester.pump();

      expect(clipboard, ['K7QZ2-MWD4A']);
      final info = tester.widget<Text>(find.byKey(const ValueKey<String>('subscribe-info'))).data!;
      expect(info, contains(developerWhatsAppDisplay));
    });

    testWidgets('رمز مرفوض يعرض رسالته ولا يمسح الحقل', (tester) async {
      await show(tester, license: _expired(), onSubmit: (_) async => 'رمز مرفوض');

      await tester.enterText(find.byKey(const ValueKey<String>('subscribe-code')), 'MKZ1-ABC');
      await tester.tap(find.byKey(const ValueKey<String>('subscribe-submit')));
      await tester.pump();

      expect(
        tester.widget<Text>(find.byKey(const ValueKey<String>('subscribe-error'))).data,
        'رمز مرفوض',
      );
      expect(find.text('MKZ1-ABC'), findsOneWidget);
    });

    testWidgets('رمز مقبول: رسالة نجاح ويُفرَّغ الحقل', (tester) async {
      final submitted = <String>[];
      await show(
        tester,
        license: _expired(),
        onSubmit: (code) async {
          submitted.add(code);
          return null;
        },
      );

      await tester.enterText(find.byKey(const ValueKey<String>('subscribe-code')), 'MKZ1-ABC');
      await tester.tap(find.byKey(const ValueKey<String>('subscribe-submit')));
      await tester.pump();

      expect(submitted, ['MKZ1-ABC']);
      expect(find.text('تم تفعيل الاشتراك'), findsOneWidget);
      expect(find.text('MKZ1-ABC'), findsNothing);
      expect(find.byKey(const ValueKey<String>('subscribe-error')), findsNothing);
    });
  });
}
