import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/history_repository.dart';
import '../common/day_widgets.dart';
import '../contact/contact_screen.dart';
import '../contact/external_links.dart';
import '../export/data_sharer.dart';
import '../export/export_screen.dart';
import '../history/history_controller.dart';
import '../history/history_screen.dart';
import '../privacy/privacy_screen.dart';
import '../subscription/subscription_panel.dart';
import '../subscription/subscription_screen.dart';
import '../update/update_banner.dart';
import '../update/update_screen.dart';
import 'app_shell.dart';

/// لون قسم الاشتراك المنتهي (أحمر هادئ).
const AccentColors subscriptionAccent = AccentColors(
  main: Color(0xFFB42318),
  soft: Color(0xFFFDECEA),
  dark: Color(0xFF7A1810),
);

/// الشاشة الرئيسية بعد انتهاء الترخيص: **قراءة فقط**.
///
/// لا تُبنى شاشات الإدخال (الإنتاج والتوزيع والمصروفات والحساب والمخزون) أصلاً،
/// فلا يمكن إدخال شيء. تبقى مراجعة الأيام المقفلة وحساب الشهر، وتصدير البيانات،
/// وخطوات تجديد الاشتراك مع التواصل مع المطور. وبعد قبول رمز جديد يستبدلها
/// التطبيق بالشاشة الرئيسية العادية تلقائياً.
class ReadOnlyHome extends StatefulWidget {
  const ReadOnlyHome({
    super.key,
    required this.controller,
    this.links = const DeviceExternalLinks(),
    this.sharer = const DeviceDataSharer(),
  });

  final AppController controller;
  final ExternalLinks links;
  final DataSharer sharer;

  @override
  State<ReadOnlyHome> createState() => _ReadOnlyHomeState();
}

class _ReadOnlyHomeState extends State<ReadOnlyHome> {
  void _push(Widget screen) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => screen));
  }

  void _openExport() => _push(
        ExportScreen(export: widget.controller.exporter, sharer: widget.sharer),
      );

  void _openSubscription() => _push(
        SubscriptionScreen(
          controller: widget.controller,
          links: widget.links,
          onExport: _openExport,
        ),
      );

  void _openUpdates() =>
      _push(UpdateScreen(updates: widget.controller.updates, links: widget.links));

  void _openContact() => _push(ContactScreen(links: widget.links));

  void _openPrivacy() =>
      _push(PrivacyScreen(acceptedAt: widget.controller.privacyConsentAt));

  ShellPage _createSubscription() {
    return ShellPage(
      widget: _SubscriptionPage(
        controller: widget.controller,
        links: widget.links,
        onExport: _openExport,
      ),
    );
  }

  ShellPage _createHistory() {
    return ShellPage(
      widget: _HistoryPage(history: widget.controller.history),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      tabs: [
        ShellTab(
          label: 'الاشتراك',
          icon: Icons.workspace_premium_outlined,
          selectedIcon: Icons.workspace_premium,
          accent: subscriptionAccent,
          create: _createSubscription,
        ),
        ShellTab(
          label: 'الأيام السابقة',
          icon: Icons.history,
          selectedIcon: Icons.history,
          accent: accountAccent,
          create: _createHistory,
        ),
      ],
      bakeryName: widget.controller.bakeryName ?? 'مخبزك',
      onSettings: null,
      onSubscription: _openSubscription,
      onExport: _openExport,
      onContact: _openContact,
      onPrivacy: _openPrivacy,
      onLock: widget.controller.lock,
      onUpdates: widget.controller.updates.isConfigured ? _openUpdates : null,
      banner: UpdateBanner(updates: widget.controller.updates, onTap: _openUpdates),
    );
  }
}

class _SubscriptionPage extends StatelessWidget {
  const _SubscriptionPage({
    required this.controller,
    required this.links,
    required this.onExport,
  });

  final AppController controller;
  final ExternalLinks links;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: buildAccentAppBar(
        title: 'انتهت الصلاحية: قراءة فقط',
        accent: subscriptionAccent,
        actions: const [ShellMenuButton()],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => SubscriptionPanel(
            license: controller.licenseState,
            deviceCode: controller.deviceCode,
            onSubmit: controller.submitActivationCode,
            links: links,
            onExport: onExport,
          ),
        ),
      ),
    );
  }
}

/// الأيام المقفلة وحساب الشهر بلا زر طلب تعديل (للمراجعة فقط).
class _HistoryPage extends StatefulWidget {
  const _HistoryPage({required this.history});

  final HistoryRepository history;

  @override
  State<_HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<_HistoryPage> {
  late final HistoryController _controller = HistoryController(history: widget.history);

  @override
  void initState() {
    super.initState();
    _controller.ensureLoaded();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => Scaffold(
        backgroundColor: pageBackground,
        appBar: buildHistoryAppBar(_controller, accent: SectionAccent.of(context)),
        body: SafeArea(
          child: HistoryPanel(
            controller: _controller,
            header: const SizedBox.shrink(),
            readOnly: true,
          ),
        ),
      ),
    );
  }
}
