import 'package:flutter/material.dart';

import '../common/day_screen_controller.dart';
import '../common/day_widgets.dart';

/// صفحة قسم أنشأها الشريط السفلي: واجهتها، ومتحكمها اليومي إن كان للقسم تاريخ.
class ShellPage {
  const ShellPage({required this.widget, this.controller});

  final Widget widget;

  /// متحكم القسم إن كان يعرض يوماً (يشاركه الشريط التاريخ ويحدّثه عند الانتقال).
  final DayScreenController? controller;
}

/// قسم في الشريط السفلي. [create] يُستدعى عند أول فتح للقسم فقط.
class ShellTab {
  const ShellTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.accent,
    required this.create,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final AccentColors accent;
  final ShellPage Function() create;
}

/// الهيكل الرئيسي: شريط تنقل سفلي بالأقسام، لكل قسم لونه.
///
/// - القسم لا يُبنى حتى يُفتح أول مرة، ثم يبقى حياً (يحفظ ما كُتب وموضع التمرير).
/// - التاريخ مشترك: إن انتقل الوكيل إلى يوم سابق في قسم وجد الأقسام الأخرى عليه.
/// - عند العودة إلى قسم يُحدَّث صامتاً، فيرى فيه أثر ما غيّره قسم آخر.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.tabs,
    required this.bakeryName,
    required this.onSettings,
    required this.onSubscription,
    required this.onExport,
    required this.onContact,
    required this.onPrivacy,
    required this.onLock,
    this.onUpdates,
    this.banner,
  });

  final List<ShellTab> tabs;
  final String bakeryName;

  /// يفتح الإعدادات، ويُحدَّث القسم الحالي بعد الرجوع منها. فارغ في وضع القراءة فقط.
  final Future<void> Function()? onSettings;

  /// عناصر القائمة ⋮: الاشتراك، تصدير البيانات، التواصل مع المطور، الخصوصية.
  final VoidCallback onSubscription;
  final VoidCallback onExport;
  final VoidCallback onContact;
  final VoidCallback onPrivacy;
  final VoidCallback onLock;

  /// شاشة التحديثات؛ null = فحص التحديث غير مفعّل فلا يظهر عنصرها في القائمة.
  final VoidCallback? onUpdates;

  /// شريط فوق التنقل السفلي (حالة الترخيص)، أو null.
  final Widget? banner;

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  int _index = 0;

  /// ينتقل إلى القسم رقم [index] (يستعمله الرئيسي بعد حفظ الإعدادات للذهاب
  /// إلى الإنتاج).
  void selectTab(int index) => _select(index);

  /// التاريخ المشترك (null حتى ينتقل الوكيل بين الأقسام).
  String? _date;

  late final List<ShellPage?> _pages = List<ShellPage?>.filled(widget.tabs.length, null);

  @override
  void initState() {
    super.initState();
    _pageFor(0);
  }

  ShellPage _pageFor(int index) {
    final existing = _pages[index];
    if (existing != null) {
      return existing;
    }
    final page = widget.tabs[index].create();
    final date = _date;
    final controller = page.controller;
    if (controller != null && date != null) {
      controller.date = date;
    }
    _pages[index] = page;
    return page;
  }

  void _select(int index) {
    if (index == _index) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final leaving = _pages[_index]?.controller;
    if (leaving != null && leaving.date.isNotEmpty) {
      _date = leaving.date;
    }
    final isNew = _pages[index] == null;
    final page = _pageFor(index);
    setState(() {
      _index = index;
    });
    final controller = page.controller;
    if (controller != null && !isNew) {
      showDateIn(controller, _date);
    }
  }

  Future<void> _openSettings() async {
    await widget.onSettings!();
    final controller = _pages[_index]?.controller;
    if (mounted && controller != null) {
      await controller.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final selected = widget.tabs[_index];
    return ShellActions(
      bakeryName: widget.bakeryName,
      onSettings: widget.onSettings == null ? null : _openSettings,
      onSubscription: widget.onSubscription,
      onExport: widget.onExport,
      onContact: widget.onContact,
      onPrivacy: widget.onPrivacy,
      onLock: widget.onLock,
      onUpdates: widget.onUpdates,
      child: Scaffold(
        backgroundColor: pageBackground,
        body: IndexedStack(
          index: _index,
          children: [
            for (var i = 0; i < widget.tabs.length; i++)
              if (_pages[i] case final page?)
                SectionAccent(
                  accent: widget.tabs[i].accent,
                  child: Theme(
                    data: sectionTheme(base, widget.tabs[i].accent),
                    child: i < widget.tabs.length - 1
                        ? ShellNext(
                            label: widget.tabs[i + 1].label,
                            onNext: () => _select(i + 1),
                            child: page.widget,
                          )
                        : page.widget,
                  ),
                )
              else
                const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.banner != null) widget.banner!,
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: selected.accent.main, width: 2)),
              ),
              child: NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _select,
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                elevation: 8,
                height: 68,
                indicatorColor: selected.accent.soft,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                destinations: [
                  for (final tab in widget.tabs)
                    NavigationDestination(
                      icon: Icon(tab.icon, color: tab.accent.main.withAlpha(150)),
                      selectedIcon: Icon(tab.selectedIcon, color: tab.accent.main),
                      label: tab.label,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
