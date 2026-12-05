import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/features/common/day_screen_controller.dart';
import 'package:makhbazak/features/common/day_widgets.dart';
import 'package:makhbazak/features/home/app_shell.dart';

/// متحكم يومي مزيَّف يسجّل ما طلبه الشريط منه.
class _FakeDayController extends ChangeNotifier implements DayScreenController {
  _FakeDayController([this.date = '']);

  @override
  String date;

  final List<String> calls = <String>[];

  @override
  Future<void> load([String? targetDate]) async {
    calls.add('load:${targetDate ?? ''}');
    if (targetDate != null) {
      date = targetDate;
    }
    notifyListeners();
  }

  @override
  Future<void> refresh() async {
    calls.add('refresh');
  }
}

/// اختبارات الشريط السفلي: بناء كسول، تاريخ مشترك، تحديث عند الرجوع، القائمة.
void main() {
  late List<String> created;
  late _FakeDayController first;
  late _FakeDayController second;
  late int settingsCalls;
  late int subscriptionCalls;
  late int exportCalls;
  late int updatesCalls;
  late int contactCalls;
  late int privacyCalls;
  late int lockCalls;

  ShellTab tab(String label, AccentColors accent, _FakeDayController? controller) {
    return ShellTab(
      label: label,
      icon: Icons.circle_outlined,
      selectedIcon: Icons.circle,
      accent: accent,
      create: () {
        created.add(label);
        return ShellPage(
          widget: Scaffold(
            appBar: AppBar(actions: const [ShellMenuButton()]),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [Text('صفحة $label'), const NextSectionButton()],
              ),
            ),
          ),
          controller: controller,
        );
      },
    );
  }

  setUp(() {
    created = <String>[];
    first = _FakeDayController('2026-11-24');
    second = _FakeDayController();
    settingsCalls = 0;
    subscriptionCalls = 0;
    exportCalls = 0;
    updatesCalls = 0;
    contactCalls = 0;
    privacyCalls = 0;
    lockCalls = 0;
  });

  Future<void> show(
    WidgetTester tester, {
    bool withSettings = true,
    bool withUpdates = false,
    Widget? banner,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          bakeryName: 'مخبز التجربة',
          onSettings: withSettings
              ? () async {
                  settingsCalls++;
                }
              : null,
          onSubscription: () => subscriptionCalls++,
          onExport: () => exportCalls++,
          onUpdates: withUpdates ? () => updatesCalls++ : null,
          banner: banner,
          onContact: () => contactCalls++,
          onPrivacy: () => privacyCalls++,
          onLock: () => lockCalls++,
          tabs: [
            tab('الإنتاج', productionAccent, first),
            tab('التوزيع', distributionAccent, second),
            tab('الحساب', accountAccent, null),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('يبني القسم الأول فقط، والبقية عند أول فتح', (tester) async {
    await show(tester);

    expect(created, ['الإنتاج']);
    expect(find.text('صفحة الإنتاج'), findsOneWidget);

    await tester.tap(find.text('التوزيع'));
    await tester.pump();
    expect(created, ['الإنتاج', 'التوزيع']);

    await tester.tap(find.text('التوزيع'));
    await tester.pump();
    expect(created, ['الإنتاج', 'التوزيع']);
  });

  testWidgets('الأقسام الخمسة أسماؤها في الشريط', (tester) async {
    await show(tester);

    expect(find.text('الإنتاج'), findsOneWidget);
    expect(find.text('التوزيع'), findsOneWidget);
    expect(find.text('الحساب'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('الرجوع إلى قسم يحدّثه بصمت', (tester) async {
    await show(tester);

    await tester.tap(find.text('التوزيع'));
    await tester.pump();
    await tester.tap(find.text('الإنتاج'));
    await tester.pump();

    expect(first.calls, ['refresh']);
  });

  testWidgets('التاريخ مشترك: القسم الجديد يبدأ بتاريخ القسم السابق', (tester) async {
    await show(tester);
    first.date = '2026-11-20';

    await tester.tap(find.text('التوزيع'));
    await tester.pump();

    expect(second.date, '2026-11-20');
  });

  testWidgets('التاريخ مشترك: الرجوع يحمّل تاريخ القسم الآخر', (tester) async {
    await show(tester);
    await tester.tap(find.text('التوزيع'));
    await tester.pump();
    second.date = '2026-11-18';

    await tester.tap(find.text('الإنتاج'));
    await tester.pump();

    expect(first.calls, ['load:2026-11-18']);
    expect(first.date, '2026-11-18');
  });

  testWidgets('قسم بلا تاريخ لا يمسّ التاريخ المشترك', (tester) async {
    await show(tester);
    await tester.tap(find.text('الحساب'));
    await tester.pump();
    await tester.tap(find.text('الإنتاج'));
    await tester.pump();

    expect(first.calls, ['refresh']);
    expect(first.date, '2026-11-24');
  });

  testWidgets('زر التالي ينقل إلى القسم التالي ويحمل تاريخ القسم الحالي', (tester) async {
    await show(tester);
    first.date = '2026-11-20';

    expect(find.text('التالي: التوزيع'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('next-section')));
    await tester.pump();

    expect(created, ['الإنتاج', 'التوزيع']);
    expect(find.text('صفحة التوزيع'), findsOneWidget);
    expect(second.date, '2026-11-20');
    expect(find.text('التالي: الحساب'), findsOneWidget);
  });

  testWidgets('القسم الأخير بلا زر تالٍ', (tester) async {
    await show(tester);
    await tester.tap(find.text('الحساب'));
    await tester.pump();

    expect(find.text('صفحة الحساب'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('next-section')), findsNothing);
  });

  testWidgets('بلا شريط لا يظهر زر التالي', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: NextSectionButton())),
    );

    expect(find.byKey(const ValueKey<String>('next-section')), findsNothing);
  });

  testWidgets('القائمة: التواصل مع المطور يفتح شاشته', (tester) async {
    await show(tester);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التواصل مع المطور'));
    await tester.pumpAndSettle();

    expect(contactCalls, 1);
    expect(privacyCalls, 0);
    expect(settingsCalls, 0);
  });

  testWidgets('القائمة: الخصوصية وإخلاء المسؤولية تفتح شاشتها', (tester) async {
    await show(tester);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الخصوصية وإخلاء المسؤولية'));
    await tester.pumpAndSettle();

    expect(privacyCalls, 1);
    expect(contactCalls, 0);
    expect(lockCalls, 0);
  });

  testWidgets('القائمة: اسم المخبز والإعدادات وقفل التطبيق', (tester) async {
    await show(tester);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    expect(find.text('مخبز التجربة'), findsOneWidget);
    expect(find.text('الإعدادات'), findsOneWidget);
    expect(find.text('الاشتراك'), findsOneWidget);
    expect(find.text('تصدير البيانات'), findsOneWidget);
    expect(find.text('التواصل مع المطور'), findsOneWidget);
    expect(find.text('الخصوصية وإخلاء المسؤولية'), findsOneWidget);
    expect(find.text('قفل التطبيق'), findsOneWidget);

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    expect(settingsCalls, 1);
    // بعد الرجوع من الإعدادات يُحدَّث القسم الحالي.
    expect(first.calls, ['refresh']);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قفل التطبيق'));
    await tester.pumpAndSettle();
    expect(lockCalls, 1);
  });

  testWidgets('القائمة: الاشتراك يفتح شاشته', (tester) async {
    await show(tester);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الاشتراك'));
    await tester.pumpAndSettle();

    expect(subscriptionCalls, 1);
    expect(exportCalls, 0);
  });

  testWidgets('القائمة: تصدير البيانات يفتح شاشته', (tester) async {
    await show(tester);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تصدير البيانات'));
    await tester.pumpAndSettle();

    expect(exportCalls, 1);
    expect(subscriptionCalls, 0);
  });

  testWidgets('التحديثات: لا تظهر في القائمة ما لم يُفعَّل الفحص', (tester) async {
    await show(tester);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();

    expect(find.text('التحديثات'), findsNothing);
    expect(updatesCalls, 0);
  });

  testWidgets('التحديثات: عنصر القائمة يفتح شاشتها', (tester) async {
    await show(tester, withUpdates: true);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    expect(find.text('التحديثات'), findsOneWidget);
    await tester.tap(find.text('التحديثات'));
    await tester.pumpAndSettle();

    expect(updatesCalls, 1);
  });

  testWidgets('وضع القراءة فقط: بلا إعدادات في القائمة وتبقى البقية', (tester) async {
    await show(tester, withSettings: false);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();

    expect(find.text('الإعدادات'), findsNothing);
    expect(find.text('الاشتراك'), findsOneWidget);
    expect(find.text('تصدير البيانات'), findsOneWidget);
    expect(find.text('قفل التطبيق'), findsOneWidget);
  });

  testWidgets('الشريط العلوي للترخيص يظهر فوق التنقل ويختفي بلا شريط', (tester) async {
    await show(tester);
    expect(find.text('شريط الترخيص'), findsNothing);

    await show(tester, banner: const Text('شريط الترخيص'));
    expect(find.text('شريط الترخيص'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('بلا شريط لا تظهر القائمة (الشاشات وحدها في الاختبارات)', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(children: [ShellMenuButton()]),
        ),
      ),
    );

    expect(find.byTooltip('القائمة'), findsNothing);
  });
}
