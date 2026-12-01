import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/diagnostics.dart';
import 'brand_logo.dart';

/// شاشة البداية: «مخبزك» بشعار السنبلة (تصميم المواصفة)، وتحتها في الوسط بخط صغير from / Abdo Shams.
///
/// أسفل الشاشة رقم الإصدار دائماً. وفي نسخ التجربة (debug) فقط تظهر معه المرحلة
/// الجارية من التحميل، لنعرف عند أي مرحلة يتوقف. هذه هي الشاشة الأولى الوحيدة:
/// الإقلاع الأصلي في أندرويد أخضر بلا أيقونة فلا تظهر قبلها شاشة أخرى.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  static const Color brandGreen = Color(0xFF0E6B58);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandGreen,
      body: SafeArea(
        child: Column(
          children: [
            const Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WheatLogo(),
                    SizedBox(height: 22),
                    Text(
                      'مخبزك',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 60,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const _VersionStatus(),
            const Padding(
              padding: EdgeInsets.only(bottom: 44),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Column(
                  children: [
                    Text(
                      'from',
                      style: TextStyle(color: Color(0xFFD7EFE8), fontSize: 12),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Abdo Shams',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// رقم الإصدار (دائماً)، ومعه المرحلة الجارية من التحميل في نسخ التجربة فقط.
class _VersionStatus extends StatelessWidget {
  const _VersionStatus();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
      child: ValueListenableBuilder<String>(
        valueListenable: bootStage,
        builder: (context, stage, _) {
          final lines = <String>[
            'الإصدار $appBuildLabel',
            if (kDebugMode && stage.isNotEmpty) 'جارٍ: $stage',
          ];
          return Text(
            lines.join('\n'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFD7EFE8), fontSize: 12),
          );
        },
      ),
    );
  }
}
