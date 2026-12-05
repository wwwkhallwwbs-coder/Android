import 'package:flutter/material.dart';

import '../../core/labels_ar.dart';

/// ألوان وعناصر مشتركة بين شاشات اليوم (الإنتاج والتوزيع والمصروفات …)
/// حسب التصميم المعتمد: ترويسة خضراء وبطاقات بيضاء مدوّرة.
const Color brandGreen = Color(0xFF0E6B58);
const Color brandGreenSoft = Color(0xFFE3F1ED);
const Color pageBackground = Color(0xFFFBF7EF);
const Color textPrimary = Color(0xFF1B2421);
const Color textSecondary = Color(0xFF5B6761);
const Color borderColor = Color(0xFFD9DEDB);
const Color dangerColor = Color(0xFFB42318);
const Color dangerSoft = Color(0xFFFDECEA);
const Color warningColor = Color(0xFF7A4B00);
const Color warningSoft = Color(0xFFFDF0D5);

/// ألوان قسم من الأقسام: الأساسي للترويسة والأزرار والأرقام المميزة،
/// والفاتح للخلفيات، والداكن لنهاية تدرج الترويسة.
class AccentColors {
  const AccentColors({required this.main, required this.soft, required this.dark});

  final Color main;
  final Color soft;
  final Color dark;
}

/// لكل قسم لونه: الإنتاج أخضر، التوزيع أزرق، المصروفات برتقالي،
/// المخزون بنفسجي، الحساب وردي.
const AccentColors productionAccent = AccentColors(
  main: Color(0xFF0E6B58),
  soft: Color(0xFFE3F1ED),
  dark: Color(0xFF094A3D),
);
const AccentColors distributionAccent = AccentColors(
  main: Color(0xFF1B64C8),
  soft: Color(0xFFE4EEFB),
  dark: Color(0xFF123F82),
);
const AccentColors expensesAccent = AccentColors(
  main: Color(0xFFD2600A),
  soft: Color(0xFFFDEBDA),
  dark: Color(0xFF8F3E04),
);
const AccentColors stockAccent = AccentColors(
  main: Color(0xFF7440B5),
  soft: Color(0xFFF0E8FA),
  dark: Color(0xFF4A2680),
);
const AccentColors accountAccent = AccentColors(
  main: Color(0xFFC02A62),
  soft: Color(0xFFFCE6EE),
  dark: Color(0xFF86163F),
);

/// لون القسم الحالي لمن تحته في الشجرة. الافتراضي لون الإنتاج (الأخضر).
class SectionAccent extends InheritedWidget {
  const SectionAccent({super.key, required this.accent, required super.child});

  final AccentColors accent;

  static AccentColors of(BuildContext context) {
    final found = context.dependOnInheritedWidgetOfExactType<SectionAccent>();
    return found?.accent ?? productionAccent;
  }

  @override
  bool updateShouldNotify(SectionAccent oldWidget) => accent != oldWidget.accent;
}

/// ثيم القسم: الأزرار والمفاتيح والتحميل وحد الخانة المحددة بلون القسم.
ThemeData sectionTheme(ThemeData base, AccentColors accent) {
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: accent.main,
      onPrimary: Colors.white,
      primaryContainer: accent.soft,
      onPrimaryContainer: accent.dark,
      secondaryContainer: accent.soft,
      onSecondaryContainer: accent.dark,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: accent.main),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: accent.main, width: 1.8),
      ),
    ),
  );
}

/// إجراءات القائمة العامة (الإعدادات والاشتراك وتصدير البيانات والتواصل مع المطور
/// والخصوصية وقفل التطبيق) يوفرها الشريط السفلي للأقسام التي تحته. بدونه (في
/// الاختبارات) لا تظهر القائمة. [onSettings] فارغ يُخفي «الإعدادات» (وضع القراءة فقط).
class ShellActions extends InheritedWidget {
  const ShellActions({
    super.key,
    required this.bakeryName,
    required this.onSettings,
    required this.onSubscription,
    required this.onExport,
    required this.onContact,
    required this.onPrivacy,
    required this.onLock,
    this.onUpdates,
    required super.child,
  });

  final String bakeryName;
  final VoidCallback? onSettings;
  final VoidCallback onSubscription;
  final VoidCallback onExport;
  final VoidCallback onContact;
  final VoidCallback onPrivacy;
  final VoidCallback onLock;

  /// فتح شاشة التحديثات؛ null حين يكون فحص التحديث غير مفعّل فلا يظهر العنصر.
  final VoidCallback? onUpdates;

  static ShellActions? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ShellActions>();
  }

  @override
  bool updateShouldNotify(ShellActions oldWidget) => bakeryName != oldWidget.bakeryName;
}

/// زر القائمة في الترويسة: اسم المخبز، الإعدادات، الاشتراك، تصدير البيانات،
/// التحديثات (إن فُعّل الفحص)، التواصل مع المطور، الخصوصية، قفل التطبيق.
class ShellMenuButton extends StatelessWidget {
  const ShellMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    final actions = ShellActions.maybeOf(context);
    if (actions == null) {
      return const SizedBox.shrink();
    }
    return PopupMenuButton<String>(
      tooltip: 'القائمة',
      icon: const Icon(Icons.more_vert, color: Colors.white),
      onSelected: (value) {
        if (value == 'settings') {
          actions.onSettings?.call();
        } else if (value == 'subscription') {
          actions.onSubscription();
        } else if (value == 'export') {
          actions.onExport();
        } else if (value == 'updates') {
          actions.onUpdates?.call();
        } else if (value == 'contact') {
          actions.onContact();
        } else if (value == 'privacy') {
          actions.onPrivacy();
        } else if (value == 'lock') {
          actions.onLock();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Text(
            actions.bakeryName,
            style: const TextStyle(fontWeight: FontWeight.w700, color: textPrimary),
          ),
        ),
        const PopupMenuDivider(),
        if (actions.onSettings != null)
          _menuRow('settings', Icons.settings_outlined, 'الإعدادات'),
        _menuRow('subscription', Icons.workspace_premium_outlined, 'الاشتراك'),
        _menuRow('export', Icons.ios_share, 'تصدير البيانات'),
        if (actions.onUpdates != null)
          _menuRow('updates', Icons.system_update_alt, 'التحديثات'),
        _menuRow('contact', Icons.support_agent_outlined, 'التواصل مع المطور'),
        _menuRow('privacy', Icons.privacy_tip_outlined, 'الخصوصية وإخلاء المسؤولية'),
        _menuRow('lock', Icons.lock_outline, 'قفل التطبيق'),
      ],
    );
  }
}

/// سطر في قائمة ⋮: أيقونة ونص يلتف إلى سطرين بدل أن يفيض في الشاشات الضيقة.
PopupMenuItem<String> _menuRow(String value, IconData icon, String label) {
  return PopupMenuItem<String>(
    value: value,
    child: Row(
      children: [
        Icon(icon),
        const SizedBox(width: 12),
        Flexible(child: Text(label)),
      ],
    ),
  );
}

/// زر «التالي» بين الأقسام: يمرّره الشريط السفلي لكل قسم عدا الأخير.
/// [label] اسم القسم التالي، و[onNext] ينقل إليه.
class ShellNext extends InheritedWidget {
  const ShellNext({
    super.key,
    required this.label,
    required this.onNext,
    required super.child,
  });

  final String label;
  final VoidCallback onNext;

  static ShellNext? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellNext>();

  @override
  bool updateShouldNotify(ShellNext oldWidget) => label != oldWidget.label;
}

/// يظهر في آخر كل شاشة قسم: «التالي: اسم القسم». لا يظهر خارج الشريط السفلي
/// ولا في القسم الأخير.
class NextSectionButton extends StatelessWidget {
  const NextSectionButton({super.key});

  @override
  Widget build(BuildContext context) {
    final next = ShellNext.maybeOf(context);
    if (next == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          key: const ValueKey<String>('next-section'),
          style: FilledButton.styleFrom(
            backgroundColor: SectionAccent.of(context).main,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: next.onNext,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'التالي: ${next.label}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              const Icon(Icons.arrow_forward),
            ],
          ),
        ),
      ),
    );
  }
}

/// ترويسة بتدرج لون القسم: العنوان وسطر ثانٍ اختياري وأزرار.
PreferredSizeWidget buildAccentAppBar({
  required String title,
  String? subtitle,
  AccentColors accent = productionAccent,
  List<Widget> actions = const <Widget>[],
}) {
  return AppBar(
    backgroundColor: accent.main,
    foregroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    centerTitle: false,
    toolbarHeight: 68,
    flexibleSpace: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [accent.main, accent.dark],
        ),
      ),
    ),
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        if (subtitle != null)
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: Color(0xFFEAF2EF),
            ),
          ),
      ],
    ),
    actions: actions,
  );
}

/// الترويسة الملونة: العنوان والتاريخ بالعربية، وسهما اليوم السابق والتالي،
/// وقائمة الإعدادات إن وُجد الشريط السفلي.
PreferredSizeWidget buildDayAppBar({
  required String title,
  required String date,
  required bool isToday,
  required bool canMove,
  required bool canGoPrevious,
  required bool canGoNext,
  required VoidCallback onPrevious,
  required VoidCallback onNext,
  AccentColors accent = productionAccent,
}) {
  final subtitle = date.isEmpty ? null : '${arabicDateLabel(date)}${isToday ? ' · اليوم' : ''}';
  return buildAccentAppBar(
    title: title,
    subtitle: subtitle,
    accent: accent,
    actions: [
      IconButton(
        tooltip: 'اليوم السابق',
        color: Colors.white,
        disabledColor: Colors.white38,
        onPressed: canMove && canGoPrevious ? onPrevious : null,
        icon: const Icon(Icons.chevron_right),
      ),
      IconButton(
        tooltip: 'اليوم التالي',
        color: Colors.white,
        disabledColor: Colors.white38,
        onPressed: canMove && canGoNext ? onNext : null,
        icon: const Icon(Icons.chevron_left),
      ),
      const ShellMenuButton(),
    ],
  );
}

/// بطاقة بيضاء بحواف مدوّرة وشريط علوي بلون القسم.
class DayPanel extends StatelessWidget {
  const DayPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEADFCB)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: accent.main),
            Padding(padding: const EdgeInsets.all(16), child: child),
          ],
        ),
      ),
    );
  }
}

/// عنوان بطاقة («القطعيات»، «الأسعار» …).
class PanelTitle extends StatelessWidget {
  const PanelTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: textPrimary,
      ),
    );
  }
}

/// شكل خانات الإدخال الرقمية.
InputDecoration boxDecoration({
  String? hint,
  double verticalPadding = 11,
  double horizontalPadding = 12,
  double radius = 12,
}) {
  final normal = OutlineInputBorder(
    borderRadius: BorderRadius.circular(radius),
    borderSide: const BorderSide(color: borderColor),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFFB0B7B3)),
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    contentPadding: EdgeInsets.symmetric(
      horizontal: horizontalPadding,
      vertical: verticalPadding,
    ),
    border: normal,
    enabledBorder: normal,
  );
}

/// شريط خطأ قابل للإخفاء.
class DayErrorBanner extends StatelessWidget {
  const DayErrorBanner({super.key, required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: dangerSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: dangerColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(color: dangerColor)),
          ),
          IconButton(
            tooltip: 'إخفاء',
            onPressed: onClose,
            icon: const Icon(Icons.close, color: dangerColor),
          ),
        ],
      ),
    );
  }
}

/// شريط تنبيه أصفر (قفل اليوم، أو رقم مشكوك فيه).
class DayWarningBanner extends StatelessWidget {
  const DayWarningBanner({super.key, required this.message, this.icon = Icons.warning_amber_rounded});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: warningSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: warningColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: warningColor, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// اليوم المعروض لم يُفتح بعد: زر فتحه، أو الدعوة لإدخال الأسعار أولاً.
class DayNotOpened extends StatelessWidget {
  const DayNotOpened({
    super.key,
    required this.needsSettings,
    required this.onOpenDay,
    required this.onOpenSettings,
  });

  final bool needsSettings;
  final VoidCallback onOpenDay;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          const Icon(Icons.event_note_outlined, size: 56, color: textSecondary),
          const SizedBox(height: 12),
          const Text(
            'لم يُفتح هذا اليوم بعد',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 20),
          if (needsSettings) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: warningSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'أدخل سعر الشباك وسعر التوزيع في الإعدادات أولاً، ثم يُفتح اليوم.',
                style: TextStyle(color: warningColor),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: onOpenSettings,
              child: const Text('فتح الإعدادات'),
            ),
          ] else
            FilledButton.icon(
              onPressed: onOpenDay,
              icon: const Icon(Icons.add),
              label: const Text('فتح اليوم'),
            ),
        ],
      ),
    );
  }
}

/// شاشة فشل التحميل مع زر إعادة المحاولة.
class DayLoadFailed extends StatelessWidget {
  const DayLoadFailed({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onRetry,
              child: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
