import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/day_widgets.dart';
import 'external_links.dart';

/// التواصل مع المطوّر: واتساب وبريد إلكتروني.
///
/// «فتح» يفتح التطبيق المناسب، وإن تعذّر (لا واتساب مثبّت مثلاً) نسخنا الرقم أو
/// العنوان للحافظة ليُفتح يدوياً. «نسخ» ينسخ دون فتح. بلا إنترنت في التطبيق نفسه:
/// الإرسال يتم من تطبيق واتساب أو البريد.
class ContactScreen extends StatefulWidget {
  const ContactScreen({super.key, required this.links});

  final ExternalLinks links;

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  String? _message;

  Future<void> _copy(String value, String done) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      setState(() => _message = done);
    }
  }

  Future<void> _open(Uri uri, String value, String failed) async {
    final opened = await widget.links.open(uri);
    if (opened) {
      if (mounted) {
        setState(() => _message = null);
      }
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      setState(() => _message = failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('التواصل مع المطور')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'لأي مشكلة أو ملاحظة أو استفسار، راسل المطوّر على:',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            _ContactCard(
              icon: Icons.chat_outlined,
              title: 'واتساب',
              value: developerWhatsAppDisplay,
              valueKey: const ValueKey<String>('contact-whatsapp-value'),
              openKey: const ValueKey<String>('contact-whatsapp'),
              copyKey: const ValueKey<String>('contact-whatsapp-copy'),
              openLabel: 'فتح واتساب',
              onOpen: () => _open(
                developerWhatsAppUri,
                developerWhatsAppDisplay,
                'تعذر فتح واتساب. نسخنا الرقم، افتح واتساب وألصقه.',
              ),
              onCopy: () => _copy(developerWhatsAppDisplay, 'تم نسخ الرقم'),
            ),
            const SizedBox(height: 12),
            _ContactCard(
              icon: Icons.mail_outline,
              title: 'البريد الإلكتروني',
              value: developerEmail,
              valueKey: const ValueKey<String>('contact-email-value'),
              openKey: const ValueKey<String>('contact-email'),
              copyKey: const ValueKey<String>('contact-email-copy'),
              openLabel: 'إرسال بريد',
              onOpen: () => _open(
                developerEmailUri,
                developerEmail,
                'تعذر فتح تطبيق البريد. نسخنا العنوان، الصقه في بريدك.',
              ),
              onCopy: () => _copy(developerEmail, 'تم نسخ العنوان'),
            ),
            const SizedBox(height: 12),
            _ContactCard(
              icon: Icons.campaign_outlined,
              title: 'قناة تلجرام',
              value: developerTelegramDisplay,
              valueKey: const ValueKey<String>('contact-telegram-value'),
              openKey: const ValueKey<String>('contact-telegram'),
              copyKey: const ValueKey<String>('contact-telegram-copy'),
              openLabel: 'فتح القناة',
              onOpen: () => _open(
                developerTelegramUri,
                developerTelegramUri.toString(),
                'تعذر فتح تلجرام. نسخنا رابط القناة، الصقه في المتصفح.',
              ),
              onCopy: () => _copy(developerTelegramUri.toString(), 'تم نسخ رابط القناة'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              DayWarningBanner(
                key: const ValueKey<String>('contact-message'),
                message: _message!,
                icon: Icons.info_outline,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.valueKey,
    required this.openKey,
    required this.copyKey,
    required this.openLabel,
    required this.onOpen,
    required this.onCopy,
  });

  final IconData icon;
  final String title;
  final String value;
  final Key valueKey;
  final Key openKey;
  final Key copyKey;
  final String openLabel;
  final VoidCallback onOpen;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: brandGreen),
              const SizedBox(width: 8),
              Text(title, style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 8),
          // الرقم والبريد يُقرآن من اليسار.
          Directionality(
            textDirection: TextDirection.ltr,
            child: SelectableText(
              value,
              key: valueKey,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: openKey,
                  onPressed: onOpen,
                  child: Text(openLabel),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: copyKey,
                onPressed: onCopy,
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('نسخ'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
