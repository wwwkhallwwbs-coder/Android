import 'package:flutter/material.dart';

import '../../core/labels_ar.dart';
import '../../core/numbers.dart';
import '../../data/models.dart';
import '../common/day_widgets.dart';
import '../production/production_controller.dart' show lockedDayMessage;
import 'stock_controller.dart';

/// شاشة «المخزون»: الدقيق (بالشوال) والخميرة والغاز، حسب التصميم المعتمد.
///
/// «الموجود أول اليوم» يأتي تلقائياً من متبقي اليوم السابق (للدقيق والخميرة
/// والغاز) ولا يُكتب، ويكتبه الوكيل في أول يوم فقط. «الإنتاج (المعجون)» من
/// الدقيق يُحسب من العجنات التي تُسجَّل في شاشة الإنتاج ولا يُكتب هنا. الحفظ
/// فوري مع كل تغيير.
///
/// تملك [controller] وتتخلص منه عند إغلاقها.
class StockScreen extends StatefulWidget {
  const StockScreen({
    super.key,
    required this.controller,
    required this.onOpenSettings,
  });

  final StockController controller;

  /// يفتح شاشة الإعدادات (عند عدم اكتمال الأسعار).
  final Future<void> Function() onOpenSettings;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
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
            title: 'المخزون',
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

  Widget _body(StockController controller) {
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
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (controller.error != null)
          DayErrorBanner(
            message: controller.error!,
            onClose: controller.dismissError,
          ),
        if (day == null)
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
          if (controller.hasNegativeClosing) ...[
            const DayWarningBanner(
              message: 'متبقي أحد الأصناف أقل من صفر. راجع الأرقام المدخلة.',
            ),
            const SizedBox(height: 12),
          ],
          if (!controller.hasStock)
            const DayWarningBanner(
              message: 'لا مخزون مسجل لهذا اليوم.',
              icon: Icons.info_outline,
            )
          else ...[
            _FlourCard(controller: controller),
            const SizedBox(height: 12),
            _YeastCard(controller: controller),
            const SizedBox(height: 12),
            _GasCard(controller: controller),
          ],
        ],
        const NextSectionButton(),
      ],
    );
  }
}

const String _autoOpeningNote = 'من متبقي أمس تلقائياً';

/// سطر صغير تحت أعمدة الخميرة أو الغاز: «الموجود» أُخذ من متبقي أمس.
class _AutoNote extends StatelessWidget {
  const _AutoNote({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        '$label: $_autoOpeningNote',
        style: const TextStyle(fontSize: 11, color: textSecondary),
      ),
    );
  }
}

/// كمية للعرض والكتابة: عدد صحيح أو بخانتين عشريتين على الأكثر.
String _plain(double value) {
  final rounded = (value * 100).round() / 100;
  return rounded == rounded.truncateToDouble()
      ? rounded.toInt().toString()
      : rounded.toString();
}

/// رقم بخط ثابت الاتجاه (الأرقام والإشارات تُقرأ من اليسار).
class _Num extends StatelessWidget {
  const _Num(this.text, {super.key, required this.size, this.color, this.bold = false});

  final String text;
  final double size;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        text,
        style: TextStyle(
          fontSize: size,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          color: color ?? textPrimary,
        ),
      ),
    );
  }
}

/// خانة كمية بكسر اختياري. تحفظ مع كل كتابة صالحة، وتعيد كتابة المحفوظ عند
/// تركها، وتتبع القيمة الجديدة إن تغيّرت من الخارج (وحدة الشوال، أو قسم آخر).
class _QtyField extends StatefulWidget {
  const _QtyField({
    super.key,
    required this.value,
    required this.editable,
    required this.onChanged,
    this.compact = false,
  });

  final double value;
  final bool editable;
  final bool compact;
  final ValueChanged<double> onChanged;

  @override
  State<_QtyField> createState() => _QtyFieldState();
}

class _QtyFieldState extends State<_QtyField> {
  late final TextEditingController _text =
      TextEditingController(text: _display(widget.value));
  final FocusNode _focus = FocusNode();

  /// آخر قيمة أرسلناها للحفظ (القراءة من القاعدة تتأخر عن الكتابة).
  late double _sent = widget.value;

  String _display(double value) => value == 0 ? '' : _plain(value);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(_QtyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != oldWidget.value) {
      _sent = widget.value;
      final want = _display(widget.value);
      if (_text.text != want) {
        _text.text = want;
      }
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// عند ترك الخانة نعيد كتابة المحفوظ: يُصلح نصاً غير صالح ويوحّد الأرقام.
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
      if (_sent != 0) {
        _sent = 0;
        widget.onChanged(0);
      }
      return;
    }
    final parsed = parseDecimal(value);
    if (parsed != null && parsed != _sent) {
      _sent = parsed;
      widget.onChanged(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = widget.compact ? 15.0 : 17.0;
    if (!widget.editable) {
      return Container(
        padding: EdgeInsets.symmetric(vertical: widget.compact ? 9 : 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF6F2EA),
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(12),
        ),
        child: _Num(_plain(widget.value), size: fontSize),
      );
    }
    return TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700),
      onChanged: _changed,
      decoration: boxDecoration(
        hint: '0',
        verticalPadding: widget.compact ? 9 : 11,
        horizontalPadding: 4,
      ),
    );
  }
}

/// خانة «المتبقي الفعلي» من الخميرة: كمية عدّها الوكيل بيده. الفارغ يعني «لم يُعدّ»،
/// والصفر عدٌّ صحيح (لم يبق شيء). تحفظ مع كل كتابة صالحة وتعيد كتابة المحفوظ عند تركها.
class _CountField extends StatefulWidget {
  const _CountField({
    super.key,
    required this.value,
    required this.editable,
    required this.onChanged,
  });

  final double? value;
  final bool editable;
  final ValueChanged<double?> onChanged;

  @override
  State<_CountField> createState() => _CountFieldState();
}

class _CountFieldState extends State<_CountField> {
  late final TextEditingController _text =
      TextEditingController(text: _display(widget.value));
  final FocusNode _focus = FocusNode();

  /// آخر قيمة أرسلناها للحفظ (القراءة من القاعدة تتأخر عن الكتابة).
  late double? _sent = widget.value;

  String _display(double? value) => value == null ? '' : _plain(value);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(_CountField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != oldWidget.value) {
      _sent = widget.value;
      final want = _display(widget.value);
      if (_text.text != want) {
        _text.text = want;
      }
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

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
      if (_sent != null) {
        _sent = null;
        widget.onChanged(null);
      }
      return;
    }
    final parsed = parseDecimal(value);
    if (parsed != null && parsed != _sent) {
      _sent = parsed;
      widget.onChanged(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.editable) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF6F2EA),
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(12),
        ),
        child: _Num(widget.value == null ? '—' : _plain(widget.value!), size: 15),
      );
    }
    return TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      onChanged: _changed,
      decoration: boxDecoration(
        hint: 'لم يُعدّ',
        verticalPadding: 9,
        horizontalPadding: 4,
      ),
    );
  }
}

/// سطر في بطاقة الدقيق: الاسم، فخانة الكمية مع إشارتها، فالوحدة.
class _FlourRow extends StatelessWidget {
  const _FlourRow({
    required this.label,
    required this.sign,
    required this.unit,
    required this.child,
    this.note,
  });

  final String label;
  final String sign;
  final String unit;
  final Widget child;

  /// سطر صغير تحت الاسم (مثلاً: من متبقي أمس).
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 15, color: textPrimary)),
                if (note != null)
                  Text(note!, style: const TextStyle(fontSize: 11, color: textSecondary)),
              ],
            ),
          ),
          SizedBox(
            width: 22,
            child: Center(
              child: _Num(sign, size: 18, color: SectionAccent.of(context).main, bold: true),
            ),
          ),
          SizedBox(width: 112, child: child),
          SizedBox(
            width: 52,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Text(unit, style: const TextStyle(fontSize: 13, color: textSecondary)),
            ),
          ),
        ],
      ),
    );
  }
}

/// مربع «المتبقي»: بلون القسم، وأحمر إن نزل عن الصفر.
class _ClosingBox extends StatelessWidget {
  const _ClosingBox({
    required this.valueKey,
    required this.value,
    required this.negative,
    this.unit,
    this.big = true,
  });

  final Key valueKey;
  final String value;
  final bool negative;
  final String? unit;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final accent = SectionAccent.of(context);
    final foreground = negative ? dangerColor : accent.main;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: big ? 12 : 9, horizontal: 8),
      decoration: BoxDecoration(
        color: negative ? dangerSoft : accent.soft,
        borderRadius: BorderRadius.circular(big ? 14 : 12),
      ),
      child: Row(
        mainAxisAlignment: big ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
        children: [
          if (big)
            Text(
              'المتبقي',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: foreground),
            ),
          _Num(value, key: valueKey, size: big ? 24 : 16, color: foreground, bold: true),
          if (unit != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: Text(unit!, style: TextStyle(fontSize: 13, color: foreground)),
            ),
        ],
      ),
    );
  }
}

/// الدقيق بالشوال، وبدل الشوال (50 أو 25 كجم) في رأس البطاقة.
class _FlourCard extends StatelessWidget {
  const _FlourCard({required this.controller});

  final StockController controller;

  @override
  Widget build(BuildContext context) {
    final line = controller.flour!;
    final editable = !controller.isLocked;
    final closing = controller.closingOf(line);
    final openingAuto = controller.isOpeningAuto(StockItem.flour);
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: PanelTitle('الدقيق')),
              SegmentedButton<double>(
                key: const ValueKey<String>('sack-size'),
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment<double>(value: 50, label: Text('50 كجم')),
                  ButtonSegment<double>(value: 25, label: Text('25 كجم')),
                ],
                selected: {controller.sackKg},
                onSelectionChanged: (values) => controller.setSackSize(values.first),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _FlourRow(
            label: 'الموجود أول اليوم',
            note: openingAuto ? _autoOpeningNote : null,
            sign: '',
            unit: 'شوال',
            child: _QtyField(
              key: const ValueKey<String>('flour-opening'),
              value: controller.sacksOf(line.opening),
              editable: editable && !openingAuto,
              onChanged: (v) => controller.setFlour(StockField.opening, v),
            ),
          ),
          _FlourRow(
            label: 'الوارد',
            sign: '+',
            unit: 'شوال',
            child: _QtyField(
              key: const ValueKey<String>('flour-incoming'),
              value: controller.sacksOf(line.incoming),
              editable: editable,
              onChanged: (v) => controller.setFlour(StockField.incoming, v),
            ),
          ),
          _FlourRow(
            label: 'الصادر (خارج المخبز)',
            sign: '−',
            unit: 'شوال',
            child: _QtyField(
              key: const ValueKey<String>('flour-outgoing'),
              value: controller.sacksOf(line.outgoing),
              editable: editable,
              onChanged: (v) => controller.setFlour(StockField.outgoing, v),
            ),
          ),
          _FlourRow(
            label: 'الإنتاج (المعجون)',
            note: 'من العجنات في شاشة الإنتاج',
            sign: '−',
            unit: 'شوال',
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF6F2EA),
                border: Border.all(color: borderColor),
                borderRadius: BorderRadius.circular(12),
              ),
              child: _Num(
                _plain(controller.sacksOf(line.used)),
                key: const ValueKey<String>('flour-used'),
                size: 17,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                'المعجون ${formatQuantity(controller.kneadedKg)} كجم',
                key: const ValueKey<String>('flour-used-kg'),
                style: const TextStyle(fontSize: 12, color: textSecondary),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _ClosingBox(
            valueKey: const ValueKey<String>('flour-closing'),
            value: formatQuantity(controller.sacksOf(closing)),
            negative: closing < 0,
            unit: 'شوال',
          ),
        ],
      ),
    );
  }
}

/// عمود في بطاقة الخميرة أو الغاز: عنوانه فخانته (أو مربع المتبقي).
class _StatColumn extends StatelessWidget {
  const _StatColumn({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: textSecondary)),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

/// أعمدة متجاورة بعرض متساوٍ.
Widget _columns(List<Widget> columns) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < columns.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(child: columns[i]),
      ],
    ],
  );
}

class _YeastCard extends StatelessWidget {
  const _YeastCard({required this.controller});

  final StockController controller;

  @override
  Widget build(BuildContext context) {
    final line = controller.yeast!;
    final editable = !controller.isLocked;
    final closing = controller.closingOf(line);
    final shortfall = controller.yeastShortfallPacks ?? 0;
    final surplus = controller.yeastSurplusPacks ?? 0;
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('الخميرة'),
          const SizedBox(height: 10),
          _columns([
            _StatColumn(
              label: 'الموجود',
              child: _QtyField(
                key: const ValueKey<String>('yeast-opening'),
                value: line.opening,
                editable: editable && !controller.isOpeningAuto(StockItem.yeast),
                compact: true,
                onChanged: (v) => controller.setUnits(StockItem.yeast, StockField.opening, v),
              ),
            ),
            _StatColumn(
              label: 'الوارد',
              child: _QtyField(
                key: const ValueKey<String>('yeast-incoming'),
                value: line.incoming,
                editable: editable,
                compact: true,
                onChanged: (v) => controller.setUnits(StockItem.yeast, StockField.incoming, v),
              ),
            ),
            _StatColumn(
              label: 'المستخدم',
              // يُحسب من العجنات: عدد العجنات × الخميرة لكل عجنة (الإعدادات).
              child: _QtyField(
                key: const ValueKey<String>('yeast-used'),
                value: line.used,
                editable: false,
                compact: true,
                onChanged: (_) {},
              ),
            ),
            _StatColumn(
              label: 'المتبقي',
              child: _ClosingBox(
                valueKey: const ValueKey<String>('yeast-closing'),
                value: formatQuantity(closing),
                negative: closing < 0,
                big: false,
              ),
            ),
          ]),
          if (controller.isOpeningAuto(StockItem.yeast))
            const _AutoNote(label: 'الموجود'),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              yeastUsedNote(controller.batchCount, controller.yeastPerBatch),
              key: const ValueKey<String>('yeast-used-note'),
              style: const TextStyle(fontSize: 11, color: textSecondary),
            ),
          ),
          if (editable || controller.yeastCounted != null) ...[
            const Divider(height: 24),
            _FlourRow(
              label: 'المتبقي الفعلي',
              note: 'عدّه بيدك ليقارنه التطبيق بالمحسوب',
              sign: '',
              unit: 'باكو',
              child: _CountField(
                key: const ValueKey<String>('yeast-counted'),
                value: controller.yeastCounted,
                editable: editable,
                onChanged: controller.setYeastCounted,
              ),
            ),
          ],
          if (shortfall > 0) ...[
            const SizedBox(height: 8),
            DayWarningBanner(
              key: const ValueKey<String>('yeast-shortfall'),
              message: yeastShortfallMessage(shortfall),
            ),
          ] else if (surplus > 0) ...[
            const SizedBox(height: 8),
            Text(
              yeastSurplusMessage(surplus),
              key: const ValueKey<String>('yeast-surplus'),
              style: const TextStyle(fontSize: 12, color: textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _GasCard extends StatelessWidget {
  const _GasCard({required this.controller});

  final StockController controller;

  @override
  Widget build(BuildContext context) {
    final line = controller.gas!;
    final editable = !controller.isLocked;
    final closing = controller.closingOf(line);
    return DayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('الغاز'),
          const SizedBox(height: 10),
          _columns([
            _StatColumn(
              label: 'كان',
              child: _QtyField(
                key: const ValueKey<String>('gas-opening'),
                value: line.opening,
                editable: editable && !controller.isOpeningAuto(StockItem.gas),
                compact: true,
                onChanged: (v) => controller.setUnits(StockItem.gas, StockField.opening, v),
              ),
            ),
            _StatColumn(
              label: 'المستهلك',
              child: _QtyField(
                key: const ValueKey<String>('gas-used'),
                value: line.used,
                editable: editable,
                compact: true,
                onChanged: (v) => controller.setUnits(StockItem.gas, StockField.used, v),
              ),
            ),
            _StatColumn(
              label: 'المتبقي',
              child: _ClosingBox(
                valueKey: const ValueKey<String>('gas-closing'),
                value: formatQuantity(closing),
                negative: closing < 0,
                big: false,
              ),
            ),
          ]),
          if (controller.isOpeningAuto(StockItem.gas))
            const _AutoNote(label: 'كان'),
        ],
      ),
    );
  }
}
