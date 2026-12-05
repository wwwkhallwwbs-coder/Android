import 'package:flutter/material.dart';

import '../../app/diagnostics.dart';
import '../../core/labels_ar.dart';
import '../../data/export_repository.dart';
import '../../data/util.dart';
import '../common/day_widgets.dart';
import 'data_sharer.dart';

/// تصدير البيانات: ملف JSON كامل (نسخة احتياطية) وملف CSV بحسابات الأيام المقفلة.
/// يعمل دائماً، حتى بعد انتهاء الاشتراك، لينقل المستخدم بياناته دون ضرر.
class ExportScreen extends StatefulWidget {
  const ExportScreen({
    super.key,
    required this.export,
    required this.sharer,
    this.clock,
  });

  final ExportRepository export;
  final DataSharer sharer;
  final DateTime Function()? clock;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  bool _busy = false;
  String? _message;
  bool _failed = false;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _message = null;
      _failed = false;
    });
    try {
      final now = (widget.clock ?? DateTime.now)();
      final bundle = await widget.export.build(now: now, appVersion: appBuildLabel);
      final stamp = formatDate(now);
      await widget.sharer.share(
        [
          ExportFile(
            name: 'makhbazak-backup-$stamp.json',
            mimeType: 'application/json',
            content: bundle.json,
          ),
          ExportFile(
            name: 'makhbazak-days-$stamp.csv',
            mimeType: 'text/csv',
            content: bundle.csv,
          ),
        ],
        subject: 'نسخة بيانات مخبزك $stamp',
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _message = 'جُهّز الملفان: ${daysCountLabel(bundle.closedDays)} مقفلة في ملف CSV، '
              'و${bundle.rows} صفاً في النسخة الكاملة.';
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
          _message = 'تعذر التصدير: $error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: buildAccentAppBar(title: 'تصدير البيانات', accent: accountAccent),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'يجهّز التطبيق ملفين تحفظهما أو ترسلهما (واتساب، بريد، «الملفات»):',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 12),
            const _FileCard(
              icon: Icons.backup_outlined,
              title: 'نسخة كاملة (JSON)',
              body: 'كل بيانات المخبز: الأيام والتوزيع والمصروفات والتوريدات والمخزون والإعدادات.',
            ),
            const SizedBox(height: 8),
            const _FileCard(
              icon: Icons.table_chart_outlined,
              title: 'حسابات الأيام (CSV)',
              body: 'حساب كل يوم مقفل في سطر، يُفتح في Excel.',
            ),
            const SizedBox(height: 12),
            Text(
              'صور إشعارات التحويل لا تدخل في الملفين؛ تبقى على الهاتف في معرض الصور.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const ValueKey<String>('export-button'),
              onPressed: _busy ? null : _run,
              icon: const Icon(Icons.ios_share),
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_busy ? 'جارٍ التجهيز...' : 'تصدير ومشاركة'),
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(
                _message!,
                key: const ValueKey<String>('export-message'),
                style: TextStyle(
                  color: _failed ? theme.colorScheme.error : textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accountAccent.main),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(body, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
