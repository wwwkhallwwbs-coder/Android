import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/diagnostics.dart';
import '../common/day_widgets.dart';
import '../contact/external_links.dart';
import 'update_controller.dart';

/// التحديثات: نسختك الحالية، فحص يدوي، تحقق تلقائي اختياري، وتنزيل النسخة
/// الجديدة. لا يُنزَّل ولا يُثبَّت شيء تلقائياً.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({
    super.key,
    required this.updates,
    this.links = const DeviceExternalLinks(),
  });

  final UpdateController updates;
  final ExternalLinks links;

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  String? _info;

  @override
  void initState() {
    super.initState();
    widget.updates.load();
  }

  Future<void> _download(String url) async {
    final opened = await widget.links.open(Uri.parse(url));
    if (!mounted) {
      return;
    }
    if (opened) {
      setState(() => _info = null);
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) {
      setState(() => _info = 'تعذر فتح الرابط. نُسخ إلى الحافظة، الصقه في المتصفح.');
    }
  }

  String _statusText(UpdateController u) {
    switch (u.status) {
      case UpdateStatus.checking:
        return 'جارٍ الفحص…';
      case UpdateStatus.upToDate:
        return 'أنت على آخر نسخة.';
      case UpdateStatus.available:
        return 'نسخة جديدة متاحة: ${u.manifest?.name ?? ''}';
      case UpdateStatus.failed:
        return u.error ?? 'تعذر الفحص.';
      case UpdateStatus.idle:
        return 'لم يتم الفحص بعد.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(title: const Text('التحديثات')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.updates,
          builder: (context, _) {
            final u = widget.updates;
            final found = u.manifest;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('نسختك الحالية', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                SelectableText(
                  appBuildLabel,
                  key: const ValueKey<String>('update-current'),
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                if (!u.isConfigured)
                  Text(
                    'فحص التحديث غير مفعّل في هذه النسخة. تابع قناة المطوّر على تلجرام '
                    '($developerTelegramDisplay) ليصلك إعلان كل نسخة جديدة.',
                    key: const ValueKey<String>('update-disabled'),
                  )
                else ...[
                  Text(
                    _statusText(u),
                    key: const ValueKey<String>('update-status'),
                    style: theme.textTheme.titleMedium,
                  ),
                  if (u.error != null && u.status == UpdateStatus.available) ...[
                    const SizedBox(height: 4),
                    Text(u.error!, style: const TextStyle(color: warningColor)),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey<String>('update-check'),
                    onPressed: u.isChecking ? null : u.check,
                    icon: const Icon(Icons.refresh),
                    label: const Text('تحقق الآن'),
                  ),
                  if (found != null) ...[
                    const SizedBox(height: 16),
                    Card(
                      key: const ValueKey<String>('update-available'),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'النسخة ${found.name}',
                              style: theme.textTheme.titleMedium,
                            ),
                            if (found.notes.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(found.notes, key: const ValueKey<String>('update-notes')),
                            ],
                            const SizedBox(height: 12),
                            const Text(
                              'قبل التحديث صدّر نسخة من بياناتك (القائمة ⋮ ← تصدير البيانات). '
                              'التثبيت فوق النسخة الحالية يحفظ بياناتك.',
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              key: const ValueKey<String>('update-download'),
                              onPressed: () => _download(found.url),
                              icon: const Icon(Icons.download),
                              label: const Text('تنزيل النسخة الجديدة'),
                            ),
                            if (_info != null) ...[
                              const SizedBox(height: 8),
                              Text(_info!, key: const ValueKey<String>('update-info')),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const ValueKey<String>('update-auto'),
                    contentPadding: EdgeInsets.zero,
                    value: u.autoEnabled,
                    onChanged: u.setAutoEnabled,
                    title: const Text('التحقق التلقائي مرة كل يوم'),
                    subtitle: const Text('عند فتح التطبيق وتوفر إنترنت'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'يقرأ التطبيق ملفاً صغيراً من الإنترنت لمعرفة رقم آخر نسخة، ولا يرسل '
                    'شيئاً من بياناتك.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
