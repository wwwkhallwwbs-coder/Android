import 'package:flutter/material.dart';

import '../../core/accounting.dart';
import '../../core/labels_ar.dart';
import '../../core/numbers.dart';
import '../common/day_widgets.dart';
import 'production_controller.dart';

/// شاشة الإنتاج اليومي: عدد الجوالات أولاً، ثم عيش كل جوال في خانته المرقمة،
/// والمجموع والمتوسط والفرق عن القطعية (حسب التصميم المعتمد). وفيها بطاقة
/// العجنات: حجم العجنة الثابت، وعجنة 25 كجم الاختيارية، والدقيق المعجون
/// (كيلو، وعدد الشوالات المعجونة) وهو الذي يخصمه المخزون من الدقيق.
///
/// تملك [controller] وتتخلص منه عند إغلاقها. الحفظ تلقائي مع كل تعديل.
class ProductionScreen extends StatefulWidget {
  const ProductionScreen({
    super.key,
    required this.controller,
    required this.onOpenSettings,
  });

  final ProductionController controller;

  /// يفتح شاشة الإعدادات (عند عدم اكتمال الأسعار).
  final Future<void> Function() onOpenSettings;

  @override
  State<ProductionScreen> createState() => _ProductionScreenState();
}

class _ProductionScreenState extends State<ProductionScreen> {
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

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: pageBackground,
          appBar: buildDayAppBar(
            title: 'الإنتاج اليومي',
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

  Widget _body(ProductionController controller) {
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
    final summary = controller.summary;
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (controller.error != null)
          DayErrorBanner(
            message: controller.error!,
            onClose: controller.dismissError,
          ),
        if (day == null || summary == null)
          DayNotOpened(
            needsSettings: controller.needsSettings,
            onOpenDay: () => controller.openDay(),
            onOpenSettings: () => _openSettings(),
          )
        else ...[
          _StatsCard(summary: summary, target: day.targetPerSack),
          if (summary.sacks > 0 || summary.extraLoaves != null) ...[
            const SizedBox(height: 12),
            _DiffCard(summary: summary, target: day.targetPerSack),
          ],
          if (day.isLocked) ...[
            const SizedBox(height: 12),
            const DayWarningBanner(
              message: lockedDayMessage,
              icon: Icons.lock_outline,
            ),
          ],
          const SizedBox(height: 12),
          _BatchesCard(controller: controller, locked: day.isLocked),
          const SizedBox(height: 12),
          _SacksCard(controller: controller, locked: day.isLocked),
        ],
        const NextSectionButton(),
      ],
    );
  }
}

/// المجموع الكلي والمتوسط والمستهدف (ثلاث خانات كما في التصميم).
class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.summary, required this.target});

  final ProductionSummary summary;
  final int target;

  @override
  Widget build(BuildContext context) {
    return DayPanel(
      child: Row(
        children: [
          Expanded(
            child: _Stat(
              label: 'المجموع الكلي',
              value: formatThousands(summary.total),
              caption: 'عيشة',
            ),
          ),
          Expanded(
            child: _Stat(
              label: 'المتوسط',
              value: formatAverage(summary.average),
              caption: 'للجوال',
              highlight: true,
            ),
          ),
          Expanded(
            child: _Stat(
              label: 'المستهدف',
              value: formatThousands(target),
              caption: 'للجوال',
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    required this.caption,
    this.highlight = false,
  });

  final String label;
  final String value;
  final String caption;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: textSecondary)),
        const SizedBox(height: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: highlight ? brandGreen : textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(caption, style: const TextStyle(fontSize: 11, color: textSecondary)),
      ],
    );
  }
}

/// سطر الفرق عن القطعية، وتحته «القطعية 9,000 (10 جوالات × 900)» والفرق بالرقم.
class _DiffCard extends StatelessWidget {
  const _DiffCard({required this.summary, required this.target});

  final ProductionSummary summary;
  final int target;

  @override
  Widget build(BuildContext context) {
    final diff = summary.diff;
    final Color background;
    final Color foreground;
    if (diff > 0) {
      background = brandGreenSoft;
      foreground = brandGreen;
    } else if (diff < 0) {
      background = warningSoft;
      foreground = warningColor;
    } else {
      background = const Color(0xFFEDF0EE);
      foreground = textPrimary;
    }
    final badge = diff > 0 ? '+${formatThousands(diff)}' : formatThousands(diff);
    final breakdown = [
      if (summary.sacks > 0)
        '${sacksCountLabel(summary.sacks)} × ${formatThousands(target)}',
      if (summary.extraLoaves != null)
        'عجنة 25 كجم ${formatThousands(summary.extraExpected)}',
    ].join(' + ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  productionDiffLabel(diff),
                  style: TextStyle(
                    color: foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'القطعية ${formatThousands(summary.expected)} ($breakdown)',
                  style: TextStyle(color: foreground, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              badge,
              style: TextStyle(
                color: foreground,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// ملاحظة تحت حجم العجنة: 50 كجم عجين كامل، و37.5 كجم عجين إلا ربع.
String? _batchSizeNote(double sizeKg) {
  if (sizeKg == 50) {
    return 'عجين كامل';
  }
  if (sizeKg == 37.5) {
    return 'عجين إلا ربع';
  }
  return null;
}

/// العجنات: حجم العجنة الثابت، وعجنة 25 كجم الاختيارية للعجنة الأخيرة، ثم
/// الدقيق المعجون في خانتين منفصلتين: كيلو، وعدد الشوالات المعجونة.
/// عدد العجنات هو «عدد الجوالات» في بطاقة القطعيات، فلا يُكتب مرتين.
class _BatchesCard extends StatelessWidget {
  const _BatchesCard({required this.controller, required this.locked});

  final ProductionController controller;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final size = controller.batchSizeKg;
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('العجنات والدقيق المعجون'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'حجم العجنة الثابت',
                      style: TextStyle(fontSize: 15, color: textPrimary),
                    ),
                    if (_batchSizeNote(size) != null)
                      Text(
                        _batchSizeNote(size)!,
                        key: const ValueKey<String>('batch-size-note'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: SectionAccent.of(context).main,
                        ),
                      ),
                    Text(
                      controller.isToday
                          ? 'يبقى كما هو حتى تغيّره'
                          : 'تغيير في يوم سابق: يخص هذا اليوم وحده.',
                      style: const TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ],
                ),
              ),
              SegmentedButton<double>(
                key: const ValueKey<String>('batch-size'),
                showSelectedIcon: false,
                emptySelectionAllowed: true,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment<double>(value: 50, label: Text('50 كجم')),
                  ButtonSegment<double>(value: 37.5, label: Text('37.5 كجم')),
                ],
                selected: {if (size == 50 || size == 37.5) size},
                onSelectionChanged: locked
                    ? null
                    : (values) {
                        if (values.isNotEmpty) {
                          controller.setBatchSize(values.first);
                        }
                      },
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إضافة عجنة 25 كجم اليوم',
                      style: TextStyle(fontSize: 15, color: textPrimary),
                    ),
                    Text(
                      'للعجنة الأخيرة عند الحاجة فقط',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey<String>('extra-batch'),
                value: controller.hasExtraBatch,
                onChanged: locked ? null : (on) => controller.setExtraBatch(on),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _KneadedBox(
                  label: 'الدقيق المعجون',
                  unit: 'كجم',
                  valueKey: const ValueKey<String>('kneaded-kg'),
                  value: formatQuantity(controller.kneadedKg),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KneadedBox(
                  label: 'عدد الشوالات المعجونة',
                  unit: 'شوال',
                  valueKey: const ValueKey<String>('kneaded-sacks'),
                  value: formatQuantity(controller.kneadedSacks),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// خانة نتيجة (للقراءة فقط): العنوان فوق، والرقم الكبير وتحته الوحدة،
/// كل منها في سطره فلا يتداخل شيء مهما كبر الرقم.
class _KneadedBox extends StatelessWidget {
  const _KneadedBox({
    required this.label,
    required this.unit,
    required this.valueKey,
    required this.value,
  });

  final String label;
  final String unit;
  final Key valueKey;
  final String value;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: accent.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: accent.main),
          ),
          const SizedBox(height: 6),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              key: valueKey,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: accent.main,
              ),
            ),
          ),
          Text(unit, style: TextStyle(fontSize: 12, color: accent.main)),
        ],
      ),
    );
  }
}

/// بطاقة «القطعيات»: عدد الجوالات، ثم خانات مرقمة لعيش كل جوال.
class _SacksCard extends StatelessWidget {
  const _SacksCard({required this.controller, required this.locked});

  final ProductionController controller;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    final extraRow = <Widget>[];
    if (controller.hasExtraBatch && (!locked || controller.extraLoaves != null)) {
      extraRow.add(
        _SackRow(
          key: const ValueKey<String>('extra-sack'),
          seq: 0,
          label: '½',
          loaves: controller.extraLoaves,
          editable: !locked,
          isLast: true,
          onChanged: (value) => controller.setExtraLoaves(value),
          onCleared: () => controller.clearExtraLoaves(),
        ),
      );
    }
    if (locked) {
      for (final entry in controller.sacks) {
        rows.add(
          _SackRow(
            key: ValueKey<int>(entry.seq),
            seq: entry.seq,
            loaves: entry.loaves,
            editable: false,
            isLast: false,
            onChanged: (_) {},
            onCleared: () {},
          ),
        );
      }
    } else {
      final count = controller.rowCount;
      for (var seq = 1; seq <= count; seq++) {
        rows.add(
          _SackRow(
            key: ValueKey<int>(seq),
            seq: seq,
            loaves: controller.loavesOf(seq),
            editable: true,
            isLast: seq == count && !controller.hasExtraBatch,
            onChanged: (value) => controller.setLoaves(seq, value),
            onCleared: () => controller.clearSack(seq),
          ),
        );
      }
    }

    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('القطعيات'),
          const SizedBox(height: 12),
          if (!locked) _CountField(controller: controller),
          if (rows.isEmpty && extraRow.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  locked
                      ? 'لا جوالات مسجلة في هذا اليوم'
                      : 'اكتب عدد الجوالات لتظهر خانات القطعيات',
                  style: const TextStyle(color: textSecondary),
                ),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            ...rows,
            if (extraRow.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                locked
                    ? 'عجنة 25 كجم (نصف جوال)'
                    : 'عجنة 25 كجم (نصف جوال): اكتب قطعيتها هنا',
                style: const TextStyle(fontSize: 12, color: textSecondary),
              ),
              ...extraRow,
            ],
          ],
          if (!locked && rows.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton.icon(
                onPressed: controller.rowCount >= maxSacksPerDay
                    ? null
                    : () {
                        // نغلق لوحة المفاتيح فيتحدّث رقم «عدد الجوالات» بالعدد الجديد.
                        FocusScope.of(context).unfocus();
                        controller.addRow();
                      },
                icon: const Icon(Icons.add),
                label: const Text('إضافة جوال'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: brandGreen,
                  side: const BorderSide(color: brandGreen),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// خانة «عدد الجوالات». كل رقم صالح يظهر فوراً كخانات مرقمة.
class _CountField extends StatefulWidget {
  const _CountField({required this.controller});

  final ProductionController controller;

  @override
  State<_CountField> createState() => _CountFieldState();
}

class _CountFieldState extends State<_CountField> {
  late final TextEditingController _text = TextEditingController(text: _wanted());
  final FocusNode _focus = FocusNode();

  String _wanted() {
    final count = widget.controller.rowCount;
    return count > 0 ? count.toString() : '';
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    _focus.addListener(_sync);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _focus.removeListener(_sync);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// يطابق نص الخانة مع العدد الفعلي حين لا يكتب المستخدم فيها (بعد «إضافة جوال»
  /// أو عند رفض عدد أقل من آخر جوال معبّأ).
  void _sync() {
    if (_focus.hasFocus) {
      return;
    }
    final want = _wanted();
    if (_text.text != want) {
      _text.text = want;
    }
  }

  void _changed(String value) {
    final parsed = parseWholeNumber(value);
    if (parsed != null) {
      widget.controller.setSackCount(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final filled = controller.filledCount;
    final total = controller.rowCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'عدد الجوالات',
                style: TextStyle(fontSize: 14, color: textPrimary),
              ),
            ),
            SizedBox(
              width: 96,
              child: TextField(
                key: const ValueKey<String>('sack-count'),
                controller: _text,
                focusNode: _focus,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
                onChanged: _changed,
                decoration: boxDecoration(hint: 'مثلاً 10'),
              ),
            ),
          ],
        ),
        if (total > filled)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'سُجّل $filled من $total',
              style: const TextStyle(fontSize: 12, color: textSecondary),
            ),
          ),
      ],
    );
  }
}

/// صف جوال: دائرة رقمه وخانة عيشه. كل رقم صالح يُحفظ فوراً، وتفريغ الخانة
/// يلغي الجوال. زر «التالي» في لوحة المفاتيح ينتقل إلى خانة الجوال التالي.
class _SackRow extends StatefulWidget {
  const _SackRow({
    super.key,
    required this.seq,
    required this.loaves,
    required this.editable,
    required this.isLast,
    required this.onChanged,
    required this.onCleared,
    this.label,
  });

  final int seq;

  /// نص الدائرة بدل رقم الجوال (مثل ½ للعجنة الإضافية).
  final String? label;

  /// القيمة المحفوظة، أو null إن كانت الخانة فارغة.
  final int? loaves;
  final bool editable;
  final bool isLast;
  final ValueChanged<int> onChanged;
  final VoidCallback onCleared;

  @override
  State<_SackRow> createState() => _SackRowState();
}

class _SackRowState extends State<_SackRow> {
  late final TextEditingController _text =
      TextEditingController(text: widget.loaves?.toString() ?? '');
  final FocusNode _focus = FocusNode();

  /// آخر قيمة أرسلناها للحفظ (null = فارغة). نقارن بها (لا بالمقروءة من القاعدة)
  /// لأن القراءة تتأخر عن الكتابة: لو كتب المستخدم 9 ثم 90 ثم عاد إلى القيمة
  /// الأصلية بسرعة لوجب إرسالها، وإلا بقيت الخانة مخالفة للمحفوظ.
  late int? _sent = widget.loaves;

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

  /// عند ترك الخانة نعيد كتابة المحفوظ: يُصلح نصاً غير صالح، ويوحّد الأرقام
  /// العربية (٩٠٥) إلى 905.
  void _onFocusChanged() {
    if (_focus.hasFocus) {
      return;
    }
    final want = _sent?.toString() ?? '';
    if (_text.text != want) {
      _text.text = want;
    }
  }

  void _changed(String value) {
    if (value.trim().isEmpty) {
      if (_sent != null) {
        _sent = null;
        widget.onCleared();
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: brandGreenSoft,
              shape: BoxShape.circle,
            ),
            child: Text(
              widget.label ?? widget.seq.toString(),
              style: const TextStyle(
                color: brandGreen,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: widget.editable
                ? TextField(
                    controller: _text,
                    focusNode: _focus,
                    keyboardType: TextInputType.number,
                    textInputAction:
                        widget.isLast ? TextInputAction.done : TextInputAction.next,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14),
                    onChanged: _changed,
                    decoration: boxDecoration(),
                  )
                : Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: borderColor),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      formatThousands(widget.loaves ?? 0),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
