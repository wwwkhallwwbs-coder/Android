import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/accounts_screen.dart';
import '../common/day_widgets.dart';
import '../distribution/distribution_controller.dart';
import '../distribution/distribution_screen.dart';
import '../expenses/expenses_controller.dart';
import '../expenses/expenses_screen.dart';
import '../production/production_controller.dart';
import '../production/production_screen.dart';
import '../settings/settings_screen.dart';
import '../stock/stock_controller.dart';
import '../stock/stock_screen.dart';
import 'app_shell.dart';

/// الشاشة الرئيسية: شريط تنقل سفلي بخمسة أقسام (الإنتاج، التوزيع، المصروفات،
/// الحساب، المخزون)، لكل قسم لونه. الإعدادات وقفل التطبيق في قائمة ⋮ بالترويسة.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// عدد الجوالات الذي كتبه الوكيل لكل يوم، يبقى ما دامت الشاشة الرئيسية حية
  /// فلا يضيع عند التنقل بين الأقسام.
  final Map<String, int> _plannedSacks = <String, int>{};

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

  Future<void> _openSettings() {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(controller: widget.controller),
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
        onOpenSettings: _openSettings,
      ),
      controller: controller,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      tabs: _tabs,
      bakeryName: widget.controller.bakeryName ?? 'مخبزك',
      onSettings: _openSettings,
      onLock: widget.controller.lock,
    );
  }
}
