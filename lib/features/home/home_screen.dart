import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/accounts_screen.dart';
import '../accounts/receipt_photos.dart';
import '../common/day_widgets.dart';
import '../contact/contact_screen.dart';
import '../contact/external_links.dart';
import '../distribution/distribution_controller.dart';
import '../distribution/distribution_screen.dart';
import '../expenses/expenses_controller.dart';
import '../expenses/expenses_screen.dart';
import '../export/data_sharer.dart';
import '../export/export_screen.dart';
import '../history/history_controller.dart';
import '../privacy/privacy_screen.dart';
import '../production/production_controller.dart';
import '../production/production_screen.dart';
import '../settings/settings_screen.dart';
import '../stock/stock_controller.dart';
import '../stock/stock_screen.dart';
import '../subscription/license_banner.dart';
import '../subscription/subscription_screen.dart';
import '../update/update_banner.dart';
import '../update/update_screen.dart';
import 'app_shell.dart';

/// الشاشة الرئيسية: شريط تنقل سفلي بخمسة أقسام (الإنتاج، التوزيع، المصروفات،
/// الحساب، المخزون)، لكل قسم لونه. الإعدادات والتواصل مع المطور والخصوصية وقفل
/// التطبيق في قائمة ⋮ بالترويسة.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    this.links = const DeviceExternalLinks(),
    this.sharer = const DeviceDataSharer(),
  });

  final AppController controller;

  /// فتح واتساب والبريد (يستبدله الاختبار).
  final ExternalLinks links;

  /// مشاركة ملفات التصدير (يستبدله الاختبار).
  final DataSharer sharer;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// عدد الجوالات الذي كتبه الوكيل لكل يوم، يبقى ما دامت الشاشة الرئيسية حية
  /// فلا يضيع عند التنقل بين الأقسام.
  final Map<String, int> _plannedSacks = <String, int>{};

  /// مفتاح الهيكل: لننتقل إلى الإنتاج بعد حفظ الإعدادات.
  final GlobalKey<AppShellState> _shellKey = GlobalKey<AppShellState>();

  late final List<ShellTab> _tabs = <ShellTab>[
    ShellTab(
      label: 'الإنتاج',
      icon: Icons.bakery_dining_outlined,
      selectedIcon: Icons.bakery_dining,
      accent: productionAccent,
      create: _createProduction,
    ),
    ShellTab(
      label: 'التوزيع',
      icon: Icons.storefront_outlined,
      selectedIcon: Icons.storefront,
      accent: distributionAccent,
      create: _createDistribution,
    ),
    ShellTab(
      label: 'المصروفات',
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long,
      accent: expensesAccent,
      create: _createExpenses,
    ),
    ShellTab(
      label: 'الحساب',
      icon: Icons.account_balance_wallet_outlined,
      selectedIcon: Icons.account_balance_wallet,
      accent: accountAccent,
      create: _createAccounts,
    ),
    ShellTab(
      label: 'المخزون',
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2,
      accent: stockAccent,
      create: _createStock,
    ),
  ];

  /// يفتح الإعدادات؛ وإن حُفظت ينتقل التطبيق إلى شاشة الإنتاج مباشرة.
  Future<void> _openSettings() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SettingsScreen(settings: widget.controller.settings),
      ),
    );
    if (saved == true && mounted) {
      _shellKey.currentState?.selectTab(0);
    }
  }

  /// «تصدير البيانات»: نسخة JSON كاملة وملف CSV لحسابات الأيام.
  void _openExport() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ExportScreen(
          export: widget.controller.exporter,
          sharer: widget.sharer,
        ),
      ),
    );
  }

  /// «التحديثات»: الفحص اليدوي والتنزيل.
  void _openUpdates() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => UpdateScreen(updates: widget.controller.updates, links: widget.links),
      ),
    );
  }

  /// «الاشتراك»: الحالة وتجديد الاشتراك برمز جديد.
  void _openSubscription() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SubscriptionScreen(
          controller: widget.controller,
          links: widget.links,
          onExport: _openExport,
        ),
      ),
    );
  }

  /// «التواصل مع المطور»: واتساب وبريد.
  void _openContact() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ContactScreen(links: widget.links),
      ),
    );
  }

  /// «الخصوصية وإخلاء المسؤولية» للقراءة، مع تاريخ موافقة المستخدم.
  void _openPrivacy() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PrivacyScreen(acceptedAt: widget.controller.privacyConsentAt),
      ),
    );
  }

  // المتحكم يُنشأ مرة واحدة عند أول فتح للقسم، والشاشة تتخلص منه.
  ShellPage _createProduction() {
    final controller = ProductionController(
      days: widget.controller.days,
      stock: widget.controller.stock,
      settings: widget.controller.settings,
      plannedCounts: _plannedSacks,
    );
    return ShellPage(
      widget: ProductionScreen(
        controller: controller,
        onOpenSettings: _openSettings,
      ),
      controller: controller,
    );
  }

  ShellPage _createDistribution() {
    final controller = DistributionController(
      days: widget.controller.days,
      distribution: widget.controller.distribution,
      settings: widget.controller.settings,
    );
    return ShellPage(
      widget: DistributionScreen(
        controller: controller,
        onOpenSettings: _openSettings,
      ),
      controller: controller,
    );
  }

  ShellPage _createExpenses() {
    final controller = ExpensesController(
      days: widget.controller.days,
      expenses: widget.controller.expenses,
      settings: widget.controller.settings,
    );
    return ShellPage(
      widget: ExpensesScreen(
        controller: controller,
        onOpenSettings: _openSettings,
      ),
      controller: controller,
    );
  }

  ShellPage _createStock() {
    final controller = StockController(
      days: widget.controller.days,
      stock: widget.controller.stock,
      settings: widget.controller.settings,
    );
    return ShellPage(
      widget: StockScreen(
        controller: controller,
        onOpenSettings: _openSettings,
      ),
      controller: controller,
    );
  }

  ShellPage _createAccounts() {
    final controller = AccountsController(
      days: widget.controller.days,
      distribution: widget.controller.distribution,
      expenses: widget.controller.expenses,
      remittances: widget.controller.remittances,
      accounts: widget.controller.accounts,
    );
    return ShellPage(
      widget: AccountsScreen(
        controller: controller,
        receipts: DeviceReceiptPhotos(),
        history: HistoryController(history: widget.controller.history),
        onOpenSettings: _openSettings,
      ),
      controller: controller,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      key: _shellKey,
      tabs: _tabs,
      bakeryName: widget.controller.bakeryName ?? 'مخبزك',
      onSettings: _openSettings,
      onSubscription: _openSubscription,
      onExport: _openExport,
      onContact: _openContact,
      onPrivacy: _openPrivacy,
      onLock: widget.controller.lock,
      onUpdates: widget.controller.updates.isConfigured ? _openUpdates : null,
      banner: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) => LicenseBanner(
              state: widget.controller.licenseState,
              onTap: _openSubscription,
            ),
          ),
          UpdateBanner(updates: widget.controller.updates, onTap: _openUpdates),
        ],
      ),
    );
  }
}
