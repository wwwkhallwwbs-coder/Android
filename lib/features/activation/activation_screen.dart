import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../common/day_widgets.dart';
import '../contact/external_links.dart';
import '../subscription/subscription_panel.dart';

/// تفعيل جهاز جديد بعد انتهاء الفترة المجانية: الخطوات والتواصل مع المطور وكود
/// الجهاز وحقل الرمز. (في الفترة المجانية لا تظهر هذه الشاشة أصلاً.)
class ActivationScreen extends StatelessWidget {
  const ActivationScreen({
    super.key,
    required this.controller,
    this.links = const DeviceExternalLinks(),
  });

  final AppController controller;
  final ExternalLinks links;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(title: const Text('تفعيل التطبيق')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => SubscriptionPanel(
            license: controller.licenseState,
            deviceCode: controller.deviceCode,
            // عند النجاح يتغير الـ stage وتُستبدل هذه الشاشة.
            onSubmit: controller.submitActivationCode,
            links: links,
            firstRun: true,
          ),
        ),
      ),
    );
  }
}
