import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/activation.dart';
import '../../core/labels_ar.dart';
import '../../core/license.dart';
import '../common/day_widgets.dart';
import '../contact/external_links.dart';

/// لوحة الاشتراك: حالة الترخيص، وخطوات التفعيل أو التجديد، وكود الجهاز،
/// والتواصل مع المطور، وحقل رمز التفعيل. تُستعمل في ثلاثة أماكن:
/// شاشة التفعيل لجهاز جديد بعد انتهاء المجان، وشاشة القراءة فقط بعد الانتهاء،
/// وشاشة «الاشتراك» من قائمة ⋮ (لمن يريد التجديد مبكراً).
class SubscriptionPanel extends StatefulWidget {
  const SubscriptionPanel({
    super.key,
    required this.license,
    required this.deviceCode,
    required this.onSubmit,
    required this.links,
    this.firstRun = false,
    this.onExport,
  });

  final LicenseState license;

  /// كود الجهاز الخام (10 أحرف).
  final String deviceCode;

  /// يتحقق من الرمز ويفعّله؛ يرجع رسالة الخطأ أو null عند النجاح.
  final Future<String?> Function(String code) onSubmit;
  final ExternalLinks links;

  /// جهاز جديد لا بيانات فيه (لا تصدير ولا «بياناتك محفوظة»).
  final bool firstRun;

  /// يفتح شاشة تصدير البيانات؛ null يُخفي بطاقة التصدير.
  final VoidCallback? onExport;

  @override
  State<SubscriptionPanel> createState() => _SubscriptionPanelState();
}

class _SubscriptionPanelState extends State<SubscriptionPanel> {
  final TextEditingController _code = TextEditingController();
  String? _error;
  String? _info;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  String get _shownCode => formatDeviceCode(widget.deviceCode);

  Future<void> _copyDeviceCode() async {
    await Clipboard.setData(ClipboardData(text: _shownCode));
    if (mounted) {
      setState(() {
        _error = null;
        _info = 'تم نسخ كود الجهاز';
      });
    }
  }

  /// يفتح [uri]، وإن تعذّر ينسخ كود الجهاز ليرسله المستخدم بنفسه.
  Future<void> _contact(Uri uri, String appName) async {
    final opened = await widget.links.open(uri);
    if (opened) {
      if (mounted) {
        setState(() => _info = null);
      }
      return;
    }
    await Clipboard.setData(ClipboardData(text: _shownCode));
    if (mounted) {
      setState(() {
        _error = null;
        _info = 'تعذر فتح $appName. نُسخ كود جهازك، أرسله للمطور على $developerWhatsAppDisplay '
            'أو $developerEmail.';
      });
    }
  }

  /// قناة تلجرام للتحديثات والإعلانات (لا يُرسل إليها كود الجهاز).
  Future<void> _openTelegram() async {
    final opened = await widget.links.open(developerTelegramUri);
    if (!mounted) {
      return;
    }
    if (opened) {
      setState(() => _info = null);
      return;
    }
    await Clipboard.setData(ClipboardData(text: developerTelegramUri.toString()));
    if (mounted) {
      setState(() {
        _error = null;
        _info = 'تعذر فتح تلجرام. نُسخ رابط القناة: $developerTelegramDisplay';
      });
    }
  }

  String get _requestText =>
      'السلام عليكم، أريد الاشتراك في تطبيق مخبزك.\nكود جهازي: $_shownCode';

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && mounted) {
      setState(() => _code.text = text.trim());
    }
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final error = await widget.onSubmit(_code.text);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
      if (error == null) {
        _code.clear();
        _info = 'تم تفعيل الاشتراك';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final license = widget.license;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        _StatusCard(license: license, firstRun: widget.firstRun),
        const SizedBox(height: 20),
        Text('1. أرسل كود جهازك للمطور', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'الرمز الذي يصلك يعمل على هذا الجهاز وحده، فلا بد من إرسال كوده.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      _shownCode,
                      key: const ValueKey<String>('device-code'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        letterSpacing: 3,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('device-code-copy'),
                  tooltip: 'نسخ الكود',
                  onPressed: _copyDeviceCode,
                  icon: const Icon(Icons.copy),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey<String>('subscribe-whatsapp'),
              onPressed: () => _contact(developerWhatsAppMessageUri(_requestText), 'واتساب'),
              icon: const Icon(Icons.chat_outlined),
              label: const Text('إرسال عبر واتساب'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('subscribe-email'),
              onPressed: () => _contact(
                developerEmailMessageUri(subject: 'اشتراك مخبزك', body: _requestText),
                'تطبيق البريد',
              ),
              icon: const Icon(Icons.mail_outline),
              label: const Text('إرسال عبر البريد'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('subscribe-telegram'),
              onPressed: _openTelegram,
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('قناة المطور على تلجرام'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SelectableText(
          'واتساب: $developerWhatsAppDisplay\nالبريد: $developerEmail\n'
          'تلجرام: $developerTelegramDisplay',
          key: const ValueKey<String>('subscribe-contact-info'),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 20),
        Text('2. يصلك رمز الاشتراك من المطور', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'بعد الاتفاق على الاشتراك والدفع يرسل لك المطور رمزاً بتاريخ انتهاء. '
          'يتجدد الاشتراك شهرياً برمز جديد.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 20),
        Text('3. الصق الرمز واضغط «تفعيل»', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('subscribe-code'),
          controller: _code,
          minLines: 3,
          maxLines: 6,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'MKZ1-XXXXX-XXXXX-...',
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey<String>('subscribe-paste'),
            onPressed: _paste,
            icon: const Icon(Icons.content_paste),
            label: const Text('لصق من الحافظة'),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            key: const ValueKey<String>('subscribe-error'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
        if (_info != null) ...[
          const SizedBox(height: 8),
          Text(
            _info!,
            key: const ValueKey<String>('subscribe-info'),
            style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w600),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey<String>('subscribe-submit'),
          onPressed: _busy ? null : _submit,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_busy ? 'جارٍ التحقق...' : 'تفعيل'),
          ),
        ),
        if (widget.onExport != null) ...[
          const SizedBox(height: 28),
          _ExportCard(onExport: widget.onExport!),
        ],
      ],
    );
  }
}

/// حالة الترخيص في بطاقة ملوّنة: مجاني / فعّال / ينتهي قريباً / منتهٍ.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.license, required this.firstRun});

  final LicenseState license;
  final bool firstRun;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String title;
    final String body;
    final Color background;
    final Color foreground;
    final IconData icon;
    switch (license.status) {
      case LicenseStatus.free:
        title = 'الاستخدام مجاني حتى ${arabicFullDate(license.endsOn)}';
        body = '${daysLeftLabel(license.daysLeft)}. بعد هذا التاريخ يتوقف إدخال البيانات '
            'ويبقى التطبيق للقراءة والتصدير فقط حتى تفعّل اشتراكاً. '
            'يمكنك الاشتراك من الآن.';
        background = license.endingSoon ? warningSoft : brandGreenSoft;
        foreground = license.endingSoon ? warningColor : brandGreen;
        icon = Icons.card_giftcard_outlined;
      case LicenseStatus.active:
        title = 'اشتراكك فعّال حتى ${arabicFullDate(license.endsOn)}';
        body = '${daysLeftLabel(license.daysLeft)}. جدّد قبل الانتهاء برمز جديد '
            'حتى لا يتوقف الإدخال.';
        background = license.endingSoon ? warningSoft : brandGreenSoft;
        foreground = license.endingSoon ? warningColor : brandGreen;
        icon = Icons.verified_outlined;
      case LicenseStatus.expired:
        if (firstRun) {
          title = 'انتهت الفترة المجانية';
          body = 'لبدء استخدام مخبزك يلزم اشتراك. اتبع الخطوات التالية.';
        } else {
          title = 'انتهت صلاحية التطبيق';
          body = 'التطبيق الآن للقراءة فقط: بياناتك محفوظة كاملة ويمكنك مراجعتها وتصديرها '
              'متى شئت. لمتابعة الإدخال جدّد الاشتراك بالخطوات التالية.';
        }
        background = dangerSoft;
        foreground = dangerColor;
        icon = Icons.lock_clock_outlined;
    }
    return Container(
      key: const ValueKey<String>('license-status'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(color: foreground),
                ),
                const SizedBox(height: 6),
                Text(body, style: theme.textTheme.bodyMedium?.copyWith(color: textPrimary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExportCard extends StatelessWidget {
  const _ExportCard({required this.onExport});

  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('بياناتك محفوظة ولك', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
            'لا تُحذف بياناتك عند انتهاء الاشتراك. يمكنك في أي وقت تصديرها '
            'ونقلها: نسخة كاملة وملف حسابات الأيام لـ Excel.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey<String>('subscribe-export'),
            onPressed: onExport,
            icon: const Icon(Icons.ios_share),
            label: const Text('تصدير البيانات'),
          ),
        ],
      ),
    );
  }
}
