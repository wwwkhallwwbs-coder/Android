import 'package:flutter/material.dart';

import '../../core/accounting.dart';
import '../../core/labels_ar.dart';
import '../../core/numbers.dart';
import '../../data/distribution_repository.dart' show maxDistributorNameLength;
import '../../data/models.dart';
import '../common/day_widgets.dart';
import '../production/production_controller.dart' show lockedDayMessage;
import 'distribution_controller.dart';

/// شاشة «الشباك والتوزيع»: أسعار اليوم، وحساب الشباك، وجدول الموزعين
/// (الكمية والمستحق والمسدد والمتبقي) حسب التصميم المعتمد.
///
/// تملك [controller] وتتخلص منه عند إغلاقها. الحفظ تلقائي مع كل تعديل.
class DistributionScreen extends StatefulWidget {
  const DistributionScreen({
    super.key,
    required this.controller,
    required this.onOpenSettings,
  });

  final DistributionController controller;

  /// يفتح شاشة الإعدادات (عند عدم اكتمال الأسعار).
  final Future<void> Function() onOpenSettings;

  @override
  State<DistributionScreen> createState() => _DistributionScreenState();
}

class _DistributionScreenState extends State<DistributionScreen> {
  @override
  void initState() {
    super.initState();
    widget.controller.ensureLoaded();
  }

  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    await widget.onOpenSettings();
    if (mounted) {
      await widget.controller.openDay();
    }
  }

  Future<void> _rename(DistributionRow row) {
    return showDialog<void>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'اسم الموزع',
        initial: row.name,
        onSave: (name) => widget.controller.renameDistributor(row.distributorId, name),
      ),
    );
  }

  /// «إضافة موزع»: تظهر خانة الاسم مباشرة، ولا يُضاف الموزع إلا بعد كتابة اسمه.
  Future<void> _add() {
    // نغلق لوحة المفاتيح قبل ظهور النافذة (ثم يفتح التركيز التلقائي لوحتها).
    FocusScope.of(context).unfocus();
    return showDialog<void>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'موزع جديد',
        hint: 'مثال: مطعم النيل',
        initial: '',
        onSave: (name) => widget.controller.addDistributor(name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: pageBackground,
          appBar: buildDayAppBar(
            title: 'الشباك والتوزيع',
            date: controller.date,
            isToday: controller.isToday,
            canMove: !controller.loading,
            canGoPrevious: controller.canGoPrevious,
            canGoNext: controller.canGoNext,
            onPrevious: () => controller.goToPrevious(),
            onNext: () => controller.goToNext(),
            accent: SectionAccent.of(context),
          ),
          body: SafeArea(child: _body(controller)),
        );
      },
    );
  }

  Widget _body(DistributionController controller) {
    if (controller.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.loadFailed) {
      return DayLoadFailed(
        message: controller.error ?? 'تعذر تحميل اليوم',
        onRetry: () => controller.load(),
      );
    }
    final day = controller.day;
    final window = controller.window;
    final totals = controller.totals;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (controller.error != null)
          DayErrorBanner(
            message: controller.error!,
            onClose: controller.dismissError,
          ),
        if (day == null || window == null || totals == null)
          DayNotOpened(
            needsSettings: controller.needsSettings,
            onOpenDay: () => controller.openDay(),
            onOpenSettings: () => _openSettings(),
          )
        else ...[
          if (day.isLocked) ...[
            const DayWarningBanner(
              message: lockedDayMessage,
              icon: Icons.lock_outline,
            ),
            const SizedBox(height: 12),
          ],
          _PricesCard(controller: controller, day: day),
          const SizedBox(height: 12),
          _WindowCard(controller: controller, window: window),
          const SizedBox(height: 12),
          _DistributorsCard(
            controller: controller,
            totals: totals,
            locked: day.isLocked,
            onRename: _rename,
          ),
          if (!day.isLocked) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('إضافة موزع'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: SectionAccent.of(context).main,
                  side: BorderSide(color: SectionAccent.of(context).main),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          _Footnote(locked: day.isLocked, remaining: totals.remaining),
        ],
        const NextSectionButton(),
      ],
    );
  }
}

/// بطاقة الأسعار: سعر عيشة الشباك وسعر عيشة التوزيع لهذا اليوم.
class _PricesCard extends StatelessWidget {
  const _PricesCard({required this.controller, required this.day});

  final DistributionController controller;
  final DayRecord day;

  @override
  Widget build(BuildContext context) {
    final locked = day.isLocked;
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('الأسعار'),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _PriceField(
                  label: 'سعر عيشة الشباك',
                  fieldKey: const ValueKey<String>('window-price'),
                  value: day.windowPrice,
                  editable: !locked,
                  onChanged: controller.setWindowPrice,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PriceField(
                  label: 'سعر عيشة التوزيع',
                  fieldKey: const ValueKey<String>('distribution-price'),
                  value: day.distributionPrice,
                  editable: !locked,
                  onChanged: controller.setDistributionPrice,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PriceField extends StatelessWidget {
  const _PriceField({
    required this.label,
    required this.fieldKey,
    required this.value,
    required this.editable,
    required this.onChanged,
  });

  final String label;
  final Key fieldKey;
  final int value;
  final bool editable;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: textSecondary)),
        const SizedBox(height: 6),
        _NumberCell(
          key: fieldKey,
          value: value,
          editable: editable,
          emptyMeansZero: false,
          compact: false,
          action: TextInputAction.next,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// حساب الشباك: المجموع الكلي − الموزَّع للخارج = عيش الشباك، وإيراده.
class _WindowCard extends StatelessWidget {
  const _WindowCard({required this.controller, required this.window});

  final DistributionController controller;
  final WindowAccount window;

  @override
  Widget build(BuildContext context) {
    final distributed = window.distributedLoaves;
    final accent = SectionAccent.of(context);
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('حساب الشباك'),
          const SizedBox(height: 8),
          _InfoRow(
            label: 'المجموع الكلي للعيش',
            value: formatThousands(window.totalLoaves),
          ),
          _InfoRow(
            label: 'الموزَّع للخارج',
            value: distributed > 0 ? '−${formatThousands(distributed)}' : '0',
            valueColor: distributed > 0 ? dangerColor : null,
          ),
          _InfoRow(
            label: 'عيش الشباك',
            value: formatThousands(window.windowLoaves),
            valueColor: window.windowLoaves < 0 ? dangerColor : null,
            divider: false,
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: accent.soft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'إيراد الشباك',
                    style: TextStyle(fontSize: 14, color: accent.main),
                  ),
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    formatThousands(window.windowRevenue),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: accent.main,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (controller.overDistributed) ...[
            const SizedBox(height: 10),
            const DayWarningBanner(
              message: 'الموزَّع أكبر من إنتاج اليوم: راجع الكميات أو القطعيات',
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.divider = true,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: divider
          ? const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFEDF0EE))),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 14, color: textPrimary)),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: valueColor ?? textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// جدول الموزعين: لكل موزع بطاقة من سطرين كبيري الخط: الاسم (يُضغط لتعديله)
/// والمتبقي في السطر الأول، وتحتهما خانات الكمية والمستحق والمسدد بعناوينها،
/// حتى تُقرأ الأرقام الكبيرة (5 خانات فأكثر) بوضوح. وفي آخرها صف الإجمالي.
class _DistributorsCard extends StatelessWidget {
  const _DistributorsCard({
    required this.controller,
    required this.totals,
    required this.locked,
    required this.onRename,
  });

  final DistributionController controller;
  final DistributionTotals totals;
  final bool locked;
  final void Function(DistributionRow row) onRename;

  @override
  Widget build(BuildContext context) {
    final rows = controller.rows;
    final lines = controller.lines;
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('الموزعون'),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  locked
                      ? 'لا موزعين مسجلين في هذا اليوم'
                      : 'اضغط «إضافة موزع» لإضافة أول موزع',
                  style: const TextStyle(color: textSecondary),
                ),
              ),
            )
          else ...[
            for (var i = 0; i < rows.length; i++)
              _DistributorRow(
                key: ValueKey<String>(rows[i].distributorId),
                row: rows[i],
                line: lines[i],
                locked: locked,
                isLast: i == rows.length - 1,
                onRename: onRename,
                onLoaves: (value) => controller.setLoaves(rows[i].distributorId, value),
                onPaid: (value) => controller.setPaid(rows[i].distributorId, value),
              ),
            _TotalRow(totals: totals),
          ],
        ],
      ),
    );
  }
}

/// عنوان صغير فوق خانة رقم، والخانة تحته.
class _LabeledCell extends StatelessWidget {
  const _LabeledCell({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, color: textSecondary),
        ),
        const SizedBox(height: 4),
        child,
      ],
    );
  }
}

/// ثلاث خانات متساوية العرض في سطر واحد.
Widget _threeCells(List<Widget> cells) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < cells.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(child: cells[i]),
      ],
    ],
  );
}

/// لون المتبقي: أحمر إن بقي على الموزع شيء، وأخضر إن سدد كل شيء.
Color _remainingColor(int remaining) => remaining > 0 ? dangerColor : brandGreen;

/// «المتبقي» بخط كبير في آخر السطر الأول.
class _RemainingLabel extends StatelessWidget {
  const _RemainingLabel(this.remaining);

  final int remaining;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('المتبقي', style: TextStyle(fontSize: 12, color: textSecondary)),
        const SizedBox(width: 6),
        Text(
          formatThousands(remaining),
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: _remainingColor(remaining),
          ),
        ),
      ],
    );
  }
}

class _DistributorRow extends StatelessWidget {
  const _DistributorRow({
    super.key,
    required this.row,
    required this.line,
    required this.locked,
    required this.isLast,
    required this.onRename,
    required this.onLoaves,
    required this.onPaid,
  });

  final DistributionRow row;
  final DistributorLine line;
  final bool locked;
  final bool isLast;
  final void Function(DistributionRow row) onRename;
  final ValueChanged<int> onLoaves;
  final ValueChanged<int> onPaid;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFEDF0EE))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                // Material شفاف فوق البطاقة البيضاء ليظهر أثر الضغط.
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: locked ? null : () => onRename(row),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                      child: Text(
                        row.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          decoration: locked ? null : TextDecoration.underline,
                          decorationStyle: TextDecorationStyle.dashed,
                          decorationColor: textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _RemainingLabel(line.remaining),
            ],
          ),
          const SizedBox(height: 6),
          _threeCells([
            _LabeledCell(
              label: 'الكمية',
              child: _NumberCell(
                key: ValueKey<String>('loaves-${row.distributorId}'),
                value: row.loaves,
                editable: !locked,
                emptyMeansZero: true,
                compact: true,
                action: TextInputAction.next,
                onChanged: onLoaves,
              ),
            ),
            _LabeledCell(
              label: 'المستحق',
              child: _PlainNumber(formatThousands(line.due), boxed: true),
            ),
            _LabeledCell(
              label: 'المسدد',
              child: _NumberCell(
                key: ValueKey<String>('paid-${row.distributorId}'),
                value: row.paid,
                editable: !locked,
                emptyMeansZero: true,
                compact: true,
                action: isLast ? TextInputAction.done : TextInputAction.next,
                onChanged: onPaid,
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// صف الإجمالي: نفس شكل بطاقة الموزع، على خلفية بلون القسم.
class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.totals});

  final DistributionTotals totals;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: accent.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'الإجمالي',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: accent.main,
                  ),
                ),
              ),
              _RemainingLabel(totals.remaining),
            ],
          ),
          const SizedBox(height: 8),
          _threeCells([
            _LabeledCell(
              label: 'الكمية',
              child: _PlainNumber(formatThousands(totals.loaves), bold: true),
            ),
            _LabeledCell(
              label: 'المستحق',
              child: _PlainNumber(formatThousands(totals.due), bold: true),
            ),
            _LabeledCell(
              label: 'المسدد',
              child: _PlainNumber(formatThousands(totals.paid), bold: true),
            ),
          ]),
        ],
      ),
    );
  }
}

/// رقم للقراءة فقط في خلية الجدول. [boxed] يرسم حوله مربعاً بحجم خانة الإدخال.
class _PlainNumber extends StatelessWidget {
  const _PlainNumber(this.text, {this.bold = false, this.boxed = false});

  final String text;
  final bool bold;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    // الأرقام الكبيرة تصغر لتبقى في خانتها بدل أن تُقصّ.
    final number = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: 17,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          color: textPrimary,
        ),
      ),
    );
    if (!boxed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(child: number),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFF6F2EA),
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(10),
      ),
      child: number,
    );
  }
}

/// التذييل: شرح تعديل الاسم، وأن المتبقي على الموزعين ينتقل إلى حساب الغد.
class _Footnote extends StatelessWidget {
  const _Footnote({required this.locked, required this.remaining});

  final bool locked;
  final int remaining;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      if (!locked) 'اضغط على اسم الموزع لتعديل اسمه.',
      if (remaining > 0)
        'المتبقي على الموزعين (${formatThousands(remaining)}) ينتقل إلى حساب الغد تلقائياً.',
    ];
    if (parts.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        parts.join(' '),
        style: const TextStyle(fontSize: 12, color: textSecondary, height: 1.5),
      ),
    );
  }
}

/// خانة رقم قابلة للتعديل: كل رقم صالح يُحفظ فوراً. الفارغ يُحسب صفراً في خانات
/// الجدول ([emptyMeansZero])، ويُتجاهل في الأسعار (يعود المحفوظ عند ترك الخانة).
class _NumberCell extends StatefulWidget {
  const _NumberCell({
    super.key,
    required this.value,
    required this.editable,
    required this.emptyMeansZero,
    required this.compact,
    required this.action,
    required this.onChanged,
  });

  final int value;
  final bool editable;
  final bool emptyMeansZero;

  /// خلية جدول صغيرة (الكمية والمسدد) أو خانة كبيرة (الأسعار).
  final bool compact;
  final TextInputAction action;
  final ValueChanged<int> onChanged;

  @override
  State<_NumberCell> createState() => _NumberCellState();
}

class _NumberCellState extends State<_NumberCell> {
  late final TextEditingController _text =
      TextEditingController(text: _display(widget.value));
  final FocusNode _focus = FocusNode();

  /// آخر قيمة أرسلناها للحفظ. نقارن بها لا بالمقروءة من القاعدة لأن القراءة
  /// تتأخر عن الكتابة (انظر خانة القطعيات).
  late int _sent = widget.value;

  String _display(int value) =>
      (widget.emptyMeansZero && value == 0) ? '' : value.toString();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// عند ترك الخانة نعيد كتابة المحفوظ: يُصلح نصاً غير صالح، ويوحّد الأرقام العربية.
  void _onFocusChanged() {
    if (_focus.hasFocus) {
      return;
    }
    final want = _display(_sent);
    if (_text.text != want) {
      _text.text = want;
    }
  }

  void _changed(String value) {
    if (value.trim().isEmpty) {
      if (widget.emptyMeansZero && _sent != 0) {
        _sent = 0;
        widget.onChanged(0);
      }
      return;
    }
    final parsed = parseWholeNumber(value);
    if (parsed != null && parsed != _sent) {
      _sent = parsed;
      widget.onChanged(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = widget.compact ? 17.0 : 16.0;
    if (!widget.editable) {
      return Container(
        padding: EdgeInsets.symmetric(vertical: widget.compact ? 10 : 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(widget.compact ? 10 : 12),
        ),
        child: Text(
          formatThousands(widget.value),
          style: TextStyle(fontSize: fontSize),
        ),
      );
    }
    return TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: TextInputType.number,
      textInputAction: widget.action,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: widget.compact ? FontWeight.w600 : FontWeight.w700,
      ),
      onChanged: _changed,
      decoration: widget.compact
          ? boxDecoration(
              hint: '0',
              verticalPadding: 10,
              horizontalPadding: 2,
              radius: 10,
            )
          : boxDecoration(),
    );
  }
}

/// نافذة اسم موزع: لإضافة موزع جديد (خانة فارغة) أو لتعديل اسم موجود. تملك خانة
/// النص وتتخلص منها، وتبقى مفتوحة مع رسالة إن رُفض الاسم (فارغ أو مكرر).
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.onSave,
    this.hint,
  });

  final String title;
  final String? hint;
  final String initial;

  /// يرجع رسالة المشكلة، أو null عند النجاح.
  final Future<String?> Function(String name) onSave;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _text = TextEditingController(text: widget.initial);
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // الاسم الحالي يُستبدل عادة، فنحدده كله (الخانة الفارغة لا تغيّره).
    _text.selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final result = await widget.onSave(_text.text);
    if (!mounted) {
      return;
    }
    if (result == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _busy = false;
        _problem = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey<String>('distributor-name'),
        controller: _text,
        autofocus: true,
        maxLength: maxDistributorNameLength,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          hintText: widget.hint,
          errorText: _problem,
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
