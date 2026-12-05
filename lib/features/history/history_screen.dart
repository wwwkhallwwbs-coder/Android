import 'package:flutter/material.dart';

import '../../core/accounting.dart';
import '../../core/labels_ar.dart';
import '../../data/history_repository.dart';
import '../common/day_widgets.dart';
import 'history_controller.dart';

/// ترويسة «الأيام السابقة»: الشهر المعروض وسهما الشهر السابق والتالي.
PreferredSizeWidget buildHistoryAppBar(
  HistoryController controller, {
  AccentColors accent = accountAccent,
}) {
  final subtitle = controller.month.isEmpty ? null : arabicMonthLabel(controller.month);
  return buildAccentAppBar(
    title: 'الأيام السابقة',
    subtitle: subtitle,
    accent: accent,
    actions: [
      IconButton(
        tooltip: 'الشهر السابق',
        color: Colors.white,
        disabledColor: Colors.white38,
        onPressed: !controller.loading && controller.canGoPrevious
            ? () => controller.goToPrevious()
            : null,
        icon: const Icon(Icons.chevron_right),
      ),
      IconButton(
        tooltip: 'الشهر التالي',
        color: Colors.white,
        disabledColor: Colors.white38,
        onPressed:
            !controller.loading && controller.canGoNext ? () => controller.goToNext() : null,
        icon: const Icon(Icons.chevron_left),
      ),
      const ShellMenuButton(),
    ],
  );
}

/// محتوى «الأيام السابقة»، حسب التصميم المعتمد (الشاشة 12): الأيام المقفلة في
/// الشهر للمراجعة فقط (ضغطة على اليوم تفتح تفاصيل لقطته)، وإجمالي الأيام، ثم
/// «حساب الشهر»، ثم «طلب تعديل يوم مقفل» وطلباتي.
///
/// [header] يوضع أول القائمة (مبدّل تبويبات الحساب). المتحكم يملكه من أنشأه.
class HistoryPanel extends StatelessWidget {
  const HistoryPanel({
    super.key,
    required this.controller,
    required this.header,
    this.readOnly = false,
  });

  final HistoryController controller;
  final Widget header;

  /// بلا زر «طلب تعديل يوم مقفل» (انتهى الترخيص فلا كتابة في القاعدة).
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            header,
            const SizedBox(height: 12),
            if (controller.error != null && !controller.loadFailed)
              DayErrorBanner(
                message: controller.error!,
                onClose: controller.dismissError,
              ),
            if (controller.notice != null)
              _NoticeBanner(
                message: controller.notice!,
                onClose: controller.dismissNotice,
              ),
            ..._content(context),
            const NextSectionButton(),
          ],
        );
      },
    );
  }

  List<Widget> _content(BuildContext context) {
    if (controller.loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (controller.loadFailed) {
      return [
        DayLoadFailed(
          message: controller.error ?? 'تعذر تحميل الأيام السابقة',
          onRetry: () => controller.load(),
        ),
      ];
    }
    final month = controller.monthAccount;
    return [
      const _InfoBanner(
        message:
            'الأيام المحفوظة مقفلة وللمراجعة فقط. لا يُفتح أي يوم للتعديل إلا بموافقة صاحب المخبز والوكيل معاً.',
      ),
      const SizedBox(height: 12),
      _DaysTable(controller: controller, month: month, readOnly: readOnly),
      if (month != null && month.days > 0) ...[
        const SizedBox(height: 12),
        _MonthCard(month: month, label: arabicMonthLabel(controller.month)),
      ],
      if (!readOnly) ...[
        const SizedBox(height: 12),
        OutlinedButton(
          key: const ValueKey<String>('edit-request-open'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            foregroundColor: textPrimary,
            side: const BorderSide(color: borderColor),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: () => _openEditRequest(context, controller),
          child: const Text('طلب تعديل يوم مقفل', style: TextStyle(fontSize: 16)),
        ),
      ],
      if (controller.requests.isNotEmpty) ...[
        const SizedBox(height: 12),
        _RequestsCard(requests: controller.requests),
      ],
    ];
  }
}

Future<void> _openEditRequest(
  BuildContext context,
  HistoryController controller, {
  String? initialDayId,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _EditRequestDialog(
      days: controller.days,
      initialDayId: initialDayId,
      onSubmit: (dayId, reason) => controller.requestEdit(dayId: dayId, reason: reason),
    ),
  );
}

/// شريط معلومات هادئ بلون القسم (الأيام مقفلة للمراجعة).
class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    return Container(
      key: const ValueKey<String>('history-info'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, color: accent.main, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 14, height: 1.6, color: textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// رسالة نجاح عابرة قابلة للإخفاء.
class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        key: const ValueKey<String>('history-notice'),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
        decoration: BoxDecoration(
          color: accent.soft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline, color: accent.main, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontSize: 14, height: 1.5, color: textPrimary),
              ),
            ),
            IconButton(
              tooltip: 'إخفاء',
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

/// جدول الأيام المقفلة: اليوم، العيش، حساب البنكجي، وقفل. الضغط على اليوم يفتح تفاصيله.
class _DaysTable extends StatelessWidget {
  const _DaysTable({required this.controller, required this.month, required this.readOnly});

  final HistoryController controller;
  final MonthAccount? month;
  final bool readOnly;

  static const TextStyle _head = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: textSecondary,
  );

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    final days = controller.days;
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: pageBackground,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Row(
              children: [
                Expanded(flex: 3, child: Text('اليوم', style: _head)),
                Expanded(flex: 2, child: Text('العيش', style: _head)),
                Expanded(flex: 3, child: Text('حساب البنكجي', style: _head)),
                SizedBox(width: 28),
              ],
            ),
          ),
          if (days.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Text(
                'لا توجد أيام مقفلة في هذا الشهر بعد.',
                key: ValueKey<String>('history-empty'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: textSecondary),
              ),
            )
          else ...[
            for (final day in days)
              _DayRow(controller: controller, day: day, readOnly: readOnly),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      'إجمالي ${daysCountLabel(month?.days ?? days.length)}',
                      key: const ValueKey<String>('history-total-label'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: accent.main,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: _Number(
                      formatThousands(month?.totalLoaves ?? 0),
                      valueKey: const ValueKey<String>('history-total-loaves'),
                      color: accent.main,
                      bold: true,
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: _Number(
                      formatThousands(month?.bankajiRequired ?? 0),
                      valueKey: const ValueKey<String>('history-total-bankaji'),
                      color: accent.main,
                      bold: true,
                    ),
                  ),
                  const SizedBox(width: 28),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.controller, required this.day, required this.readOnly});

  final HistoryController controller;
  final ClosedDay day;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey<String>('history-day-${day.date}'),
      onTap: () => _showDay(context, controller, day, readOnly: readOnly),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFEFEAE0))),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    arabicDayMonthLabel(day.date),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  Text(
                    arabicWeekdayLabel(day.date),
                    style: const TextStyle(fontSize: 12, color: textSecondary),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: _Number(formatThousands(day.totalLoaves), color: textPrimary),
            ),
            Expanded(
              flex: 3,
              child: _Number(
                formatThousands(day.account.bankajiRequired),
                color: textPrimary,
                bold: true,
              ),
            ),
            const SizedBox(
              width: 28,
              child: Icon(Icons.lock_outline, size: 18, color: textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// رقم بخط أرقام ثابت الاتجاه (يسار ← يمين).
class _Number extends StatelessWidget {
  const _Number(this.text, {this.valueKey, required this.color, this.bold = false});

  final String text;
  final Key? valueKey;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Text(
          text,
          key: valueKey,
          style: TextStyle(
            fontSize: 15,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// سطر في بطاقة: الاسم (وتحته شرح صغير)، فإشارة اختيارية، فالرقم.
class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.valueKey,
    required this.value,
    this.caption,
    this.sign = '',
    this.bold = false,
    this.danger = false,
  });

  final String label;
  final String? caption;
  final String sign;
  final Key valueKey;
  final String value;
  final bool bold;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    final color = danger ? dangerColor : textPrimary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                    color: color,
                  ),
                ),
                if (caption != null)
                  Text(
                    caption!,
                    style: const TextStyle(fontSize: 12, color: textSecondary),
                  ),
              ],
            ),
          ),
          if (sign.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Text(
                sign,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: accent.main,
                ),
              ),
            ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              key: valueKey,
              style: TextStyle(
                fontSize: bold ? 18 : 16,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «حساب الشهر»: مجاميع الأيام المقفلة للبنكجي وللوكيل، ومصروفات الوكيل الشخصية
/// المخصومة من راتبه آخر الشهر.
class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.month, required this.label});

  final MonthAccount month;
  final String label;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PanelTitle('حساب الشهر · $label'),
          const SizedBox(height: 2),
          Text(
            'من الأيام المقفلة فقط (${daysCountLabel(month.days)})',
            key: const ValueKey<String>('month-days'),
            style: const TextStyle(fontSize: 12, color: textSecondary),
          ),
          const SizedBox(height: 10),
          Text(
            'البنكجي',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: accent.main),
          ),
          _Line(
            label: 'إيراد الشباك',
            valueKey: const ValueKey<String>('month-revenue'),
            value: formatThousands(month.windowRevenue),
          ),
          _Line(
            label: 'المصروفات العامة',
            sign: '−',
            valueKey: const ValueKey<String>('month-expenses'),
            value: formatThousands(month.generalExpenses),
          ),
          const Divider(height: 14),
          _Line(
            label: 'حساب البنكجي',
            bold: true,
            valueKey: const ValueKey<String>('month-bankaji'),
            value: formatThousands(month.bankajiRequired),
          ),
          _Line(
            label: 'المورَّد من البنكجي',
            valueKey: const ValueKey<String>('month-bankaji-remitted'),
            value: formatThousands(month.bankajiRemitted),
          ),
          if (month.hasBankajiDiff)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                key: const ValueKey<String>('month-bankaji-diff'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: dangerSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  bankajiDiffLabel(month.bankajiDiff),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: dangerColor,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 14),
          Text(
            'الوكيل',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: accent.main),
          ),
          _Line(
            label: 'المرحَّل من قبل الشهر',
            sign: month.agentOpeningCarry >= 0 ? '+' : '',
            valueKey: const ValueKey<String>('month-opening'),
            value: formatThousands(month.agentOpeningCarry),
          ),
          _Line(
            label: 'حساب البنكجي',
            sign: '+',
            valueKey: const ValueKey<String>('month-agent-bankaji'),
            value: formatThousands(month.bankajiRequired),
          ),
          _Line(
            label: 'مبيعات التوزيع',
            sign: '+',
            valueKey: const ValueKey<String>('month-distribution'),
            value: formatThousands(month.distributionTotal),
          ),
          _Line(
            label: 'مصروفاته الشخصية',
            sign: '−',
            caption: 'تُخصم من راتبه آخر الشهر',
            valueKey: const ValueKey<String>('month-personal'),
            value: formatThousands(month.agentPersonalExpenses),
          ),
          const Divider(height: 14),
          _Line(
            label: 'مستحق الشهر على الوكيل',
            bold: true,
            valueKey: const ValueKey<String>('month-due'),
            value: formatThousands(month.agentDue),
          ),
          _Line(
            label: 'توريدات الوكيل',
            sign: '−',
            valueKey: const ValueKey<String>('month-agent-remitted'),
            value: formatThousands(month.agentRemitted),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: month.agentCarryOut < 0 ? dangerSoft : accent.soft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'المتبقي على الوكيل',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: month.agentCarryOut < 0 ? dangerColor : accent.main,
                    ),
                  ),
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    formatThousands(month.agentCarryOut),
                    key: const ValueKey<String>('month-carry-out'),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: month.agentCarryOut < 0 ? dangerColor : accent.main,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// تفاصيل لقطة يوم مقفل (للقراءة فقط).
Future<void> _showDay(
  BuildContext context,
  HistoryController controller,
  ClosedDay day, {
  required bool readOnly,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheetContext) => _DaySheet(
      day: day,
      onRequestEdit: readOnly
          ? null
          : () {
              Navigator.of(sheetContext).pop();
              _openEditRequest(context, controller, initialDayId: day.dayId);
            },
    ),
  );
}

class _DaySheet extends StatelessWidget {
  const _DaySheet({required this.day, required this.onRequestEdit});

  final ClosedDay day;

  /// فارغ في وضع القراءة فقط فلا يظهر زر «طلب تعديل هذا اليوم».
  final VoidCallback? onRequestEdit;

  @override
  Widget build(BuildContext context) {
    final account = day.account;
    final diff = day.totalLoaves - day.expectedLoaves;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lock_outline, size: 18, color: textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    arabicDateLabel(day.date),
                    key: const ValueKey<String>('day-sheet-title'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _Line(
              label: 'العيش الكلي',
              caption: productionDiffLabel(diff),
              valueKey: const ValueKey<String>('day-total'),
              value: formatThousands(day.totalLoaves),
            ),
            _Line(
              label: 'الموزَّع للخارج',
              valueKey: const ValueKey<String>('day-distributed'),
              value: formatThousands(day.distributedLoaves),
            ),
            _Line(
              label: 'عيش الشباك',
              valueKey: const ValueKey<String>('day-window-loaves'),
              value: formatThousands(account.windowLoaves),
            ),
            _Line(
              label: 'إيراد الشباك',
              valueKey: const ValueKey<String>('day-revenue'),
              value: formatThousands(account.windowRevenue),
            ),
            _Line(
              label: 'المصروفات العامة',
              sign: '−',
              valueKey: const ValueKey<String>('day-expenses'),
              value: formatThousands(account.generalExpenses),
            ),
            _Line(
              label: 'حساب البنكجي',
              bold: true,
              valueKey: const ValueKey<String>('day-bankaji'),
              value: formatThousands(account.bankajiRequired),
            ),
            _Line(
              label: 'المورَّد من البنكجي',
              valueKey: const ValueKey<String>('day-bankaji-remitted'),
              value: formatThousands(account.bankajiRemitted),
              caption: account.hasBankajiDiff ? bankajiDiffLabel(account.bankajiDiff) : null,
              danger: account.hasBankajiDiff,
            ),
            const Divider(height: 18),
            _Line(
              label: 'مبيعات التوزيع',
              valueKey: const ValueKey<String>('day-distribution'),
              value: formatThousands(account.distributionTotal),
            ),
            _Line(
              label: 'المرحَّل من أمس',
              valueKey: const ValueKey<String>('day-carry-in'),
              value: formatThousands(account.agentCarryIn),
            ),
            _Line(
              label: 'مصروفات الوكيل الشخصية',
              sign: '−',
              valueKey: const ValueKey<String>('day-personal'),
              value: formatThousands(account.agentPersonalExpenses),
            ),
            _Line(
              label: 'المطلوب من الوكيل',
              bold: true,
              valueKey: const ValueKey<String>('day-agent-required'),
              value: formatThousands(account.agentRequired),
            ),
            _Line(
              label: 'توريدة الوكيل',
              valueKey: const ValueKey<String>('day-agent-remitted'),
              value: formatThousands(account.agentRemitted),
            ),
            _Line(
              label: 'المرحَّل إلى الغد',
              bold: true,
              danger: account.agentCarryOut < 0,
              valueKey: const ValueKey<String>('day-carry-out'),
              value: formatThousands(account.agentCarryOut),
            ),
            if (onRequestEdit != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                key: const ValueKey<String>('day-sheet-request'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: textPrimary,
                  side: const BorderSide(color: borderColor),
                ),
                onPressed: onRequestEdit,
                child: const Text('طلب تعديل هذا اليوم'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _statusLabel(EditRequestStatus status) {
  switch (status) {
    case EditRequestStatus.pending:
      return 'بانتظار موافقة صاحب المخبز';
    case EditRequestStatus.approved:
      return 'تمت الموافقة';
    case EditRequestStatus.rejected:
      return 'مرفوض';
    case EditRequestStatus.applied:
      return 'نُفِّذ التعديل';
  }
}

/// «طلباتي»: طلبات تعديل الأيام المقفلة وحالتها.
class _RequestsCard extends StatelessWidget {
  const _RequestsCard({required this.requests});

  final List<EditRequestRow> requests;

  @override
  Widget build(BuildContext context) {
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('طلباتي'),
          const SizedBox(height: 6),
          for (final request in requests)
            Padding(
              key: ValueKey<String>('request-${request.id}'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          arabicDayMonthLabel(request.date),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        _statusLabel(request.status),
                        style: const TextStyle(fontSize: 13, color: warningColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    request.reason,
                    style: const TextStyle(fontSize: 13, color: textSecondary, height: 1.5),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          const Text(
            'يبقى الطلب معلّقاً: موافقة صاحب المخبز تحتاج جهازه، ولا تتوفر في هذه النسخة.',
            style: TextStyle(fontSize: 12, color: textSecondary, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// نافذة «طلب تعديل يوم مقفل»: اليوم (من أيام الشهر المعروض) وسبب التعديل.
class _EditRequestDialog extends StatefulWidget {
  const _EditRequestDialog({
    required this.days,
    required this.onSubmit,
    this.initialDayId,
  });

  final List<ClosedDay> days;
  final String? initialDayId;
  final Future<String?> Function(String dayId, String reason) onSubmit;

  @override
  State<_EditRequestDialog> createState() => _EditRequestDialogState();
}

class _EditRequestDialogState extends State<_EditRequestDialog> {
  final TextEditingController _reason = TextEditingController();
  String? _dayId;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    final ids = widget.days.map((d) => d.dayId).toSet();
    final initial = widget.initialDayId;
    if (initial != null && ids.contains(initial)) {
      _dayId = initial;
    } else if (widget.days.isNotEmpty) {
      _dayId = widget.days.first.dayId;
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final dayId = _dayId;
    if (dayId == null || _sending) {
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final failure = await widget.onSubmit(dayId, _reason.text);
    if (!mounted) {
      return;
    }
    if (failure == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _sending = false;
      _error = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    final days = widget.days;
    return AlertDialog(
      backgroundColor: Colors.white,
      title: const Text('طلب تعديل يوم مقفل'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'اليوم المراد تعديله',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (days.isEmpty)
              const Text(
                'لا توجد أيام مقفلة في هذا الشهر. انتقل إلى شهر فيه أيام مقفلة.',
                key: ValueKey<String>('edit-no-days'),
                style: TextStyle(fontSize: 13, color: textSecondary),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final day in days)
                    ChoiceChip(
                      key: ValueKey<String>('edit-day-${day.date}'),
                      label: Text(arabicDayMonthLabel(day.date)),
                      selected: _dayId == day.dayId,
                      selectedColor: accent.soft,
                      onSelected: _sending
                          ? null
                          : (_) => setState(() {
                                _dayId = day.dayId;
                                _error = null;
                              }),
                    ),
                ],
              ),
            const SizedBox(height: 14),
            const Text(
              'سبب التعديل',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey<String>('edit-reason'),
              controller: _reason,
              enabled: !_sending,
              minLines: 2,
              maxLines: 4,
              textInputAction: TextInputAction.newline,
              decoration: boxDecoration(hint: 'مثلاً: خطأ في كمية توزيع أحد الموزعين'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                key: const ValueKey<String>('edit-error'),
                style: const TextStyle(fontSize: 13, color: dangerColor),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'يُسجَّل الطلب معلّقاً حتى يوافق صاحب المخبز. بعد الموافقة يُفتح اليوم لتعديل واحد ثم يُقفل من جديد، ويُسجَّل كل تعديل.',
              style: TextStyle(fontSize: 12, color: textSecondary, height: 1.5),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey<String>('edit-cancel'),
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey<String>('edit-send'),
          style: FilledButton.styleFrom(backgroundColor: accent.main),
          onPressed: _sending || _dayId == null ? null : _send,
          child: const Text('إرسال الطلب'),
        ),
      ],
    );
  }
}
