import 'package:flutter/material.dart';

import '../common/day_widgets.dart';
import 'update_controller.dart';

/// شريط صغير فوق شريط التنقل حين تتوفر نسخة أحدث. اللمس يفتح شاشة التحديثات.
/// لا يمنع شيئاً ولا يتكرر كنافذة؛ يختفي حين يُثبَّت التحديث.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key, required this.updates, required this.onTap});

  final UpdateController updates;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final found = updates.manifest;
        if (found == null) {
          return const SizedBox.shrink();
        }
        return Material(
          key: const ValueKey<String>('update-banner'),
          color: brandGreenSoft,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.system_update_alt, size: 18, color: brandGreen),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'نسخة جديدة متاحة: ${found.name} · اضغط للتفاصيل',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: brandGreen,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_left, size: 18, color: brandGreen),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
