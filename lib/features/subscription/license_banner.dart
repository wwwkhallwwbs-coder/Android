import 'package:flutter/material.dart';

import '../../core/labels_ar.dart';
import '../../core/license.dart';
import '../common/day_widgets.dart';

/// شريط صغير فوق شريط التنقل يعرّف المستخدم بحالة الترخيص:
/// مجاني حتى تاريخ معيّن، أو اشتراك يقترب انتهاؤه. اللمس يفتح شاشة الاشتراك.
/// لا يظهر لاشتراك بعيد الانتهاء، ولا للمنتهي (له شاشة القراءة فقط).
class LicenseBanner extends StatelessWidget {
  const LicenseBanner({super.key, required this.state, required this.onTap});

  final LicenseState state;
  final VoidCallback onTap;

  /// نص الشريط، أو null إن لم يلزم شريط.
  static String? textFor(LicenseState state) {
    switch (state.status) {
      case LicenseStatus.free:
        return 'مجاني حتى ${arabicFullDate(state.endsOn)} · ${daysLeftLabel(state.daysLeft)} · '
            'بعدها يلزم اشتراك';
      case LicenseStatus.active:
        if (!state.endingSoon) {
          return null;
        }
        return state.daysLeft <= 0
            ? 'ينتهي اشتراكك اليوم · اضغط للتجديد'
            : 'ينتهي اشتراكك بعد ${daysCountLabel(state.daysLeft)} · اضغط للتجديد';
      case LicenseStatus.expired:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = textFor(state);
    if (text == null) {
      return const SizedBox.shrink();
    }
    final warn = state.endingSoon;
    final background = warn ? warningSoft : brandGreenSoft;
    final foreground = warn ? warningColor : brandGreen;
    return Material(
      key: const ValueKey<String>('license-banner'),
      color: background,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 18, color: foreground),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
              Icon(Icons.chevron_left, size: 18, color: foreground),
            ],
          ),
        ),
      ),
    );
  }
}
