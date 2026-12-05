import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../common/day_widgets.dart';
import '../contact/external_links.dart';
import 'subscription_panel.dart';

/// شاشة «الاشتراك» من القائمة ⋮: الحالة الحالية وتجديد الاشتراك برمز جديد.
/// تتحدث تلقائياً بعد قبول الرمز.
class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({
    super.key,
    required this.controller,
    required this.links,
    this.onExport,
  });

  final AppController controller;
  final ExternalLinks links;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(title: const Text('الاشتراك')),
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
