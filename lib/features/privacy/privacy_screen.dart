import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/day_widgets.dart';
import 'privacy_text.dart';

/// الخصوصية وإخلاء المسؤولية.
///
/// وضعان:
/// - موافقة ([onAccept] غير null): تظهر قبل كل شيء في أول تشغيل. «أوافق» يحفظ
///   الموافقة ويكمل، و«لا أوافق» يعرض أن التطبيق لا يعمل بلا موافقة مع زر خروج
///   وزر لمراجعة النص. لا زر رجوع (هي الشاشة الجذر).
/// - قراءة ([onAccept] null): من القائمة ⋮، بلا أزرار، مع تاريخ الموافقة [acceptedAt].
class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key, this.onAccept, this.acceptedAt, this.onExit});

  /// يحفظ الموافقة (وضع الموافقة). null = وضع القراءة.
  final Future<void> Function()? onAccept;

  /// وقت الموافقة المعروض في وضع القراءة.
  final DateTime? acceptedAt;

  /// الخروج من التطبيق عند الرفض. الافتراضي إغلاق التطبيق.
  final VoidCallback? onExit;

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  bool _declined = false;
  bool _busy = false;
  String? _error;

  bool get _consentMode => widget.onAccept != null;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onAccept!();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'تعذر حفظ الموافقة: $e';
        });
      }
    }
  }

  void _exit() {
    final custom = widget.onExit;
    if (custom != null) {
      custom();
    } else {
      SystemNavigator.pop();
    }
  }

  String _dateText(DateTime when) {
    final local = when.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }

  @override
  Widget build(BuildContext context) {
    if (_consentMode && _declined) {
      return _buildDeclined(context);
    }
    final theme = Theme.of(context);
    final acceptedAt = widget.acceptedAt;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الخصوصية وإخلاء المسؤولية'),
        automaticallyImplyLeading: !_consentMode,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                key: const ValueKey<String>('privacy-scroll'),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                children: [
                  Text(privacyIntro, style: theme.textTheme.bodyLarge),
                  if (!_consentMode && acceptedAt != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'وافقت على هذا النص بتاريخ ${_dateText(acceptedAt)}.',
                      key: const ValueKey<String>('privacy-accepted-at'),
                      style: theme.textTheme.bodyMedium?.copyWith(color: brandGreen),
                    ),
                  ],
                  for (final section in privacySections) ...[
                    const SizedBox(height: 20),
                    _SectionCard(section: section),
                  ],
                ],
              ),
            ),
            if (_consentMode)
              Material(
                elevation: 8,
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_error != null) ...[
                        Text(_error!, style: const TextStyle(color: dangerColor)),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const ValueKey<String>('privacy-decline'),
                              onPressed: _busy ? null : () => setState(() => _declined = true),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Text('لا أوافق'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              key: const ValueKey<String>('privacy-accept'),
                              onPressed: _busy ? null : _accept,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Text('أوافق'),
                              ),
                            ),
                          ),
                        ],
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

  Widget _buildDeclined(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('الخصوصية وإخلاء المسؤولية'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.info_outline, size: 48, color: warningColor),
              const SizedBox(height: 16),
              Text(
                'لا يمكن استخدام «مخبزك» دون الموافقة',
                key: const ValueKey<String>('privacy-declined-title'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'لم نحفظ منك أي بيانات. يمكنك مراجعة النص والموافقة متى شئت، أو الخروج من التطبيق.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 28),
              FilledButton(
                key: const ValueKey<String>('privacy-review'),
                onPressed: () => setState(() => _declined = false),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('مراجعة النص'),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const ValueKey<String>('privacy-exit'),
                onPressed: _exit,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('خروج من التطبيق'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// قسم من النص: عنوان وبنود، ويُبرَز قسم إخلاء المسؤولية بلون التنبيه.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.section});

  final PrivacySection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final warning = section.warning;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: warning ? warningSoft : Colors.white,
        border: Border.all(color: warning ? warningColor : borderColor),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section.title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: warning ? warningColor : textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          for (final point in section.points)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 7, left: 8),
                    child: Icon(Icons.circle, size: 6, color: textSecondary),
                  ),
                  Expanded(child: Text(point, style: theme.textTheme.bodyMedium)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
