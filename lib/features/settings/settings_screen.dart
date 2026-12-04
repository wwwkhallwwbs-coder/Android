import 'package:flutter/material.dart';

import '../../core/accounting.dart';
import '../../core/labels_ar.dart';
import '../../core/numbers.dart';
import '../../data/settings_repository.dart';

/// الإعدادات: الأسعار والمستهدف وحجم العجنة (عجين إلا ربع 37.5 كجم، أو عجين كامل
/// 50 كجم) والخميرة لكل عجنة (باكو كامل أو إلا ربع) والجوال وأجور العمال.
/// تسري على الأيام الجديدة فقط، فكل يوم يحتفظ بالأسعار والأجور التي فُتح بها.
/// الخميرة لكل عجنة تسري أيضاً على اليوم المفتوح (مستخدم الخميرة محسوب من العجنات).
///
/// «حفظ» ينجح فيُغلق الإعدادات ويرجع `true` ليفتح التطبيق شاشة الإنتاج مباشرة.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.settings});

  final SettingsRepository settings;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _window = TextEditingController();
  final TextEditingController _distribution = TextEditingController();
  final TextEditingController _target = TextEditingController();
  final TextEditingController _kneader = TextEditingController();
  final TextEditingController _baker = TextEditingController();
  final TextEditingController _tawalji = TextEditingController();
  double _batchKg = 50;
  double _sackKg = 50;
  double _yeastPerBatch = yeastFullPack;

  /// اختار الوكيل الخميرة بنفسه (مخالفةً لحجم العجنة): فلا تتبع تغيير حجم العجنة.
  bool _yeastTouched = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _window.dispose();
    _distribution.dispose();
    _target.dispose();
    _kneader.dispose();
    _baker.dispose();
    _tawalji.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = widget.settings;
    final window = await settings.getInt(SettingKeys.windowPrice);
    final distribution = await settings.getInt(SettingKeys.distributionPrice);
    final target = await settings.getInt(SettingKeys.targetPerSack);
    final batch = await settings.getDouble(SettingKeys.batchSizeKg);
    final sack = await settings.getDouble(SettingKeys.sackSizeKg);
    final kneader = await settings.getInt(SettingKeys.kneaderRate);
    final baker = await settings.getInt(SettingKeys.bakerRate);
    final tawalji = await settings.getInt(SettingKeys.tawaljiRate);
    final yeast = await settings.getDouble(SettingKeys.yeastPerBatch);
    if (!mounted) {
      return;
    }
    setState(() {
      _window.text = window?.toString() ?? '';
      _distribution.text = distribution?.toString() ?? '';
      _target.text = target?.toString() ?? '';
      _batchKg = batch ?? 50;
      _sackKg = sack ?? 50;
      _yeastPerBatch = yeastPerBatchOf(stored: yeast, batchKg: _batchKg);
      _yeastTouched = yeast != null &&
          yeast != yeastPerBatchOf(stored: null, batchKg: _batchKg);
      _kneader.text = kneader?.toString() ?? '';
      _baker.text = baker?.toString() ?? '';
      _tawalji.text = tawalji?.toString() ?? '';
      _loading = false;
    });
  }

  /// أجر مكتوب: الخانة الفارغة صفر، وغير الرقم null.
  int? _rate(TextEditingController controller) =>
      controller.text.trim().isEmpty ? 0 : parseWholeNumber(controller.text);

  Future<void> _save() async {
    final window = parseWholeNumber(_window.text);
    final distribution = parseWholeNumber(_distribution.text);
    final target = parseWholeNumber(_target.text);
    if (window == null || distribution == null) {
      setState(() => _error = 'اكتب سعر الشباك وسعر التوزيع بأرقام صحيحة');
      return;
    }
    if (target == null || target <= 0) {
      setState(() => _error = 'اكتب المستهدف للجوال بعدد أكبر من صفر');
      return;
    }
    final kneader = _rate(_kneader);
    final baker = _rate(_baker);
    final tawalji = _rate(_tawalji);
    if (kneader == null || baker == null || tawalji == null) {
      setState(() => _error = 'اكتب أجور العمال بأرقام صحيحة (أو اتركها فارغة)');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final settings = widget.settings;
      await settings.set(SettingKeys.windowPrice, window);
      await settings.set(SettingKeys.distributionPrice, distribution);
      await settings.set(SettingKeys.targetPerSack, target);
      await settings.set(SettingKeys.batchSizeKg, _batchKg);
      await settings.set(SettingKeys.sackSizeKg, _sackKg);
      await settings.set(SettingKeys.yeastPerBatch, _yeastPerBatch);
      await settings.set(SettingKeys.kneaderRate, kneader);
      await settings.set(SettingKeys.bakerRate, baker);
      await settings.set(SettingKeys.tawaljiRate, tawalji);
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(const SnackBar(content: Text('تم حفظ الإعدادات')));
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذر الحفظ: $error';
        });
      }
    }
  }

  Widget _numberField(
    TextEditingController controller,
    String label,
    String suffix, {
    Key? fieldKey,
    bool refresh = false,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.number,
      onChanged: refresh ? (_) => setState(() {}) : null,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        border: const OutlineInputBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final perBatch = workersPayPerBatch(
      kneaderRate: _rate(_kneader) ?? 0,
      bakerRate: _rate(_baker) ?? 0,
      tawaljiRate: _rate(_tawalji) ?? 0,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    'التعديل هنا يسري على الأيام الجديدة فقط. الأيام المفتوحة سابقاً تحتفظ بأسعارها.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  _numberField(_window, 'سعر عيشة الشباك', 'جنيه'),
                  const SizedBox(height: 16),
                  _numberField(_distribution, 'سعر عيشة التوزيع', 'جنيه'),
                  const SizedBox(height: 16),
                  _numberField(_target, 'المستهدف لكل جوال', 'عيشة'),
                  const SizedBox(height: 24),
                  Text('حجم العجنة', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SegmentedButton<double>(
                    key: const ValueKey<String>('settings-batch-size'),
                    segments: const [
                      ButtonSegment<double>(
                        value: 37.5,
                        label: Text('عجين إلا ربع\n37.5 كجم', textAlign: TextAlign.center),
                      ),
                      ButtonSegment<double>(
                        value: 50,
                        label: Text('عجين كامل\n50 كجم', textAlign: TextAlign.center),
                      ),
                    ],
                    selected: {_batchKg},
                    onSelectionChanged: (selection) => setState(() {
                      _batchKg = selection.first;
                      if (!_yeastTouched) {
                        _yeastPerBatch = yeastPerBatchOf(stored: null, batchKg: _batchKg);
                      }
                    }),
                  ),
                  const SizedBox(height: 24),
                  Text('الخميرة في العجنة الواحدة', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    'كل عجنة تستهلك هذا المقدار، ويُخصم تلقائياً من مخزون الخميرة: '
                    'المستخدم = عدد العجنات × المقدار. والمتبقي ينتقل لليوم التالي.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<double>(
                    key: const ValueKey<String>('settings-yeast-per-batch'),
                    segments: const [
                      ButtonSegment<double>(
                        value: yeastFullPack,
                        label: Text('باكو كامل\n1', textAlign: TextAlign.center),
                      ),
                      ButtonSegment<double>(
                        value: yeastThreeQuartersPack,
                        label: Text('باكو إلا ربع\n0.75', textAlign: TextAlign.center),
                      ),
                    ],
                    selected: {_yeastPerBatch},
                    onSelectionChanged: (selection) => setState(() {
                      _yeastPerBatch = selection.first;
                      _yeastTouched = true;
                    }),
                  ),
                  const SizedBox(height: 24),
                  Text('حجم جوال الدقيق', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SegmentedButton<double>(
                    segments: const [
                      ButtonSegment<double>(value: 25, label: Text('25 كجم')),
                      ButtonSegment<double>(value: 50, label: Text('50 كجم')),
                    ],
                    selected: {_sackKg},
                    onSelectionChanged: (selection) =>
                        setState(() => _sackKg = selection.first),
                  ),
                  const SizedBox(height: 24),
                  Text('أجور العمال', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    'في كل عجنة 4 عمال: عجانان وفران وطاولجي. اكتب أجر العجنة الواحدة '
                    'لكل عامل، ويظهر «حساب العمال» في المصروفات الثابتة = عدد العجنات '
                    '× مجموع الأجور.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  _numberField(
                    _kneader,
                    'أجر العجان في العجنة الواحدة (لكل عجان)',
                    'جنيه',
                    fieldKey: const ValueKey<String>('kneader-rate'),
                    refresh: true,
                  ),
                  const SizedBox(height: 12),
                  _numberField(
                    _baker,
                    'أجر الفران في العجنة الواحدة',
                    'جنيه',
                    fieldKey: const ValueKey<String>('baker-rate'),
                    refresh: true,
                  ),
                  const SizedBox(height: 12),
                  _numberField(
                    _tawalji,
                    'أجر الطاولجي في العجنة الواحدة',
                    'جنيه',
                    fieldKey: const ValueKey<String>('tawalji-rate'),
                    refresh: true,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'مجموع عمال العجنة الواحدة (عجانان + فران + طاولجي): '
                    '${formatThousands(perBatch)} جنيه',
                    key: const ValueKey<String>('workers-per-batch'),
                    style: theme.textTheme.titleSmall,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('حفظ'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
