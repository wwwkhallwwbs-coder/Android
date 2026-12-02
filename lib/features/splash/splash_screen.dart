import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/diagnostics.dart';
import 'brand_logo.dart';

/// شاشة البداية: «مخبزك» بشعار السنبلة (تصميم المواصفة)، وتحتها في الوسط بخط صغير from / Abdo Shams.
///
/// أسفل الشاشة رقم الإصدار دائماً. وفي نسخ التجربة (debug) فقط تظهر معه المرحلة
/// الجارية من التحميل، لنعرف عند أي مرحلة يتوقف.
///
/// **المكان مطابق لشاشة الإقلاع الأصلية في أندرويد** (`tools/make_icons.py`): السنبلة
/// في مركز الشاشة تماماً، و«مخبزك» تحتها بمركز يبعد [nameOffset] عن مركز الشاشة،
/// و«from Abdo Shams» أسفل الشاشة. فيظهر الشعار والاسم والتوقيع على الأخضر من أول
/// لحظة ولا تقفز العناصر عند الانتقال من الشاشة الأصلية إلى هذه. غيّر الأرقام في
/// الملفين معاً.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  static const Color brandGreen = Color(0xFF0E6B58);

  /// قطر دائرة السنبلة.
  static const double wheatSize = 160;

  /// بُعد مركز «مخبزك» تحت مركز الشاشة.
  static const double nameOffset = 138;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandGreen,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Center(child: WheatLogo(size: wheatSize)),
          Center(
            child: Transform.translate(
              offset: const Offset(0, nameOffset),
              child: const Text(
                'مخبزك',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 60,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _VersionStatus(),
                  Padding(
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
          ),
        ],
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
