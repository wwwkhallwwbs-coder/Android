import 'package:flutter/foundation.dart';

import '../../core/accounting.dart';
import '../../data/day_repository.dart';
import '../../data/expense_repository.dart';
import '../../data/models.dart';
import '../../data/settings_repository.dart';
import '../../data/util.dart';
import '../common/day_screen_controller.dart';
import '../production/production_controller.dart' show lockedDayMessage;

/// حالة شاشة «المصروفات»: البنود الثابتة والمتحركة (تُخصم من إيراد الشباك)
/// وبنود الوكيل الشخصية (يُجمع إجماليها الشهري).
///
/// الشاشة لا تحسب ولا تكتب SQL: المجاميع من `lib/core/accounting.dart` والكتابة
/// عبر المستودعات. كل العمليات تُنفَّذ بترتيب استدعائها (طابور واحد)، وأخطاؤها
/// تُحفظ في [error] لتعرضها الشاشة.
///
/// في اليوم الحالي ينتقل أثر تعديل البنود الثابتة إلى الأيام القادمة (قالبها)،
/// وفي يوم سابق يتغير ذلك اليوم وحده.
///
/// «حساب العمال» بند ثابت تلقائي: عدد عجنات اليوم × أجر عمال العجنة الواحدة
/// (عجانان وفران وطاولجي). أجورها منسوخة في اليوم من الإعدادات، ولا يُخزَّن مبلغه
/// بل يُحسب من العجنات، فيتبع عدد العجنات في شاشة الإنتاج.
class ExpensesController extends ChangeNotifier implements DayScreenController {
  ExpensesController({
    required DayRepository days,
    required ExpenseRepository expenses,
    SettingsRepository? settings,
    DateTime Function()? clock,
  })  : _days = days,
        _expenses = expenses,
        _settings = settings,
        _clock = clock ?? DateTime.now;

  final DayRepository _days;
  final ExpenseRepository _expenses;

  /// تُكتب فيها أجور اليوم الحالي ليأخذها اليوم القادم (اختياري).
  final SettingsRepository? _settings;
  final DateTime Function() _clock;

  Future<void> _pending = Future<void>.value();
  bool _disposed = false;
  bool _loaded = false;

  /// جارٍ تحميل اليوم المعروض.
  bool loading = true;

  /// فشل التحميل نفسه (تُعرض معه زر إعادة المحاولة).
  bool loadFailed = false;

  /// رسالة آخر خطأ في عملية، أو null.
  String? error;

  /// فتح اليوم يحتاج إكمال الإعدادات أولاً (الأسعار).
  bool needsSettings = false;

  /// بداية عمل الوكيل في المخبز: لا يُفتح يوم قبلها.
  String? startDate;

  /// التاريخ المعروض `YYYY-MM-DD`.
  String date = '';

  /// اليوم المعروض، أو null إن لم يُفتح بعد.
  DayRecord? day;

  /// البنود الثابتة والمتحركة والشخصية في اليوم المعروض.
  List<ExpenseRow> fixed = const <ExpenseRow>[];
  List<ExpenseRow> variable = const <ExpenseRow>[];
  List<ExpenseRow> personal = const <ExpenseRow>[];

  /// مجاميع الثابتة والمتحركة والشخصية (وإجمالي مصروفات البنكجي = الثابتة +
  /// المتحركة)، أو null إن لم يُفتح اليوم.
  ExpenseTotals? totals;

  /// إجمالي مصروفات الوكيل الشخصية في شهر اليوم المعروض، أو null إن لم يُفتح اليوم.
  MonthlyPersonal? monthly;

  /// عدد عجنات اليوم المعروض، وأجر عمال العجنة الواحدة، وحساب العمال (عجنات ×
  /// أجر العجنة). كلها صفر إن لم يُفتح اليوم.
  int batches = 0;
  int workersPerBatch = 0;
  int workersPay = 0;

  String get today => formatDate(_clock());

  bool get isToday => date == today;

  bool get isLocked => day?.isLocked ?? false;

  bool get canGoPrevious {
    final start = startDate;
    return start != null && date.compareTo(start) > 0;
  }

  bool get canGoNext => date.compareTo(today) < 0;

  Future<void> ensureLoaded() => _loaded ? Future<void>.value() : load();

  /// يعيد قراءة اليوم المعروض بصمت (بلا شاشة تحميل) بعد أن غيّره قسم آخر.
  Future<void> refresh() {
    return _enqueue(() async {
      if (!_loaded) {
        return;
      }
      try {
        await _refresh();
      } on Object catch (e) {
        error = 'تعذر تحديث اليوم: $e';
      }
      _notify();
    });
  }

  /// يحمّل [targetDate] (الافتراضي: اليوم المعروض، وأول مرة تاريخ اليوم).
  /// التاريخ يُقيَّد بين بداية الوكيل واليوم.
  Future<void> load([String? targetDate]) {
    return _enqueue(() async {
      loading = true;
      loadFailed = false;
      error = null;
      needsSettings = false;
      _notify();
      try {
        startDate ??= await _days.agentStartDate();
        final wanted = targetDate ?? (date.isEmpty ? today : date);
        date = _clamp(wanted);
        await _refresh();
        _loaded = true;
      } on Object catch (e) {
        loadFailed = true;
        error = 'تعذر تحميل اليوم: $e';
      }
      loading = false;
      _notify();
    });
  }

  Future<void> goToPrevious() async {
    if (canGoPrevious) {
      await load(shiftDate(date, -1));
    }
  }

  Future<void> goToNext() async {
    if (canGoNext) {
      await load(shiftDate(date, 1));
    }
  }

  /// يفتح اليوم المعروض (يُنشأ بأسعار الإعدادات الحالية وبنوده الثابتة).
  Future<void> openDay() {
    return _enqueue(() async {
      error = null;
      needsSettings = false;
      try {
        if (!await _days.hasOpeningSettings()) {
          needsSettings = true;
        } else {
          await _days.getOrCreate(date);
          await _refresh();
        }
      } on Object catch (e) {
        error = _describe(e, 'تعذر فتح اليوم');
      }
      _notify();
    });
  }

  /// يضيف بنداً. يرجع رسالة المشكلة (اسم فارغ أو مكرر، مبلغ سالب)، أو null عند
  /// النجاح (وأي خطأ آخر يظهر في [error]).
  Future<String?> addItem(ExpenseKind kind, String name, int amount) {
    return _write(
      (current) => _expenses.add(
        current.id,
        kind,
        name,
        amount,
        syncTemplate: isToday,
      ),
    );
  }

  /// يعدّل اسم بند ومبلغه. يرجع رسالة المشكلة أو null.
  Future<String?> updateItem(ExpenseRow row, String name, int amount) {
    return _write(
      (current) => _expenses.update(row.id, name, amount, syncTemplate: isToday),
    );
  }

  /// يضبط أجور العجنة الواحدة (لكل عجان، وللفران، وللطاولجي) في اليوم المعروض.
  /// في اليوم الحالي تُكتب أيضاً في الإعدادات فتسري على الأيام القادمة. يرجع
  /// رسالة المشكلة أو null.
  Future<String?> updateWorkerRates({
    required int kneaderRate,
    required int bakerRate,
    required int tawaljiRate,
  }) {
    return _write((current) async {
      await _days.updateWorkerRates(
        current.id,
        kneaderRate: kneaderRate,
        bakerRate: bakerRate,
        tawaljiRate: tawaljiRate,
      );
      final settings = _settings;
      if (isToday && settings != null) {
        await settings.set(SettingKeys.kneaderRate, kneaderRate);
        await settings.set(SettingKeys.bakerRate, bakerRate);
        await settings.set(SettingKeys.tawaljiRate, tawaljiRate);
      }
    });
  }

  /// يلغي بنداً (يبقى في السجل ولا يدخل الحساب).
  Future<void> removeItem(ExpenseRow row) {
    return _write(
      (current) => _expenses.cancel(row.id, syncTemplate: isToday),
    );
  }

  void dismissError() {
    if (error != null) {
      error = null;
      _notify();
    }
  }

  Future<String?> _write(Future<void> Function(DayRecord current) action) async {
    String? problem;
    await _enqueue(() async {
      final current = day;
      if (current == null) {
        error = 'افتح اليوم أولاً';
      } else if (current.isLocked) {
        error = lockedDayMessage;
      } else {
        try {
          await action(current);
          await _refresh();
          error = null;
        } on StateError catch (e) {
          problem = e.message;
        } on ArgumentError catch (e) {
          problem = '${e.message}';
        } on Object catch (e) {
          error = _describe(e, 'تعذر الحفظ');
        }
      }
      _notify();
    });
    return problem;
  }

  /// يقرأ اليوم المعروض وبنوده من القاعدة ويحسب المجاميع.
  Future<void> _refresh() async {
    final found = await _days.find(date);
    day = found;
    if (found == null) {
      fixed = const <ExpenseRow>[];
      variable = const <ExpenseRow>[];
      personal = const <ExpenseRow>[];
      totals = null;
      monthly = null;
      batches = 0;
      workersPerBatch = 0;
      workersPay = 0;
      return;
    }
    final rows = await _expenses.forDay(found.id);
    final fixedRows = rows.where((row) => row.kind == ExpenseKind.fixed).toList();
    final variableRows = rows.where((row) => row.kind == ExpenseKind.variable).toList();
    final personalRows = rows.where((row) => row.kind == ExpenseKind.personal).toList();
    final month = await _expenses.monthlyPersonal(date);
    final batchTotal = await _days.batchCount(found.id);
    batches = batchTotal;
    workersPerBatch = workersPayPerBatch(
      kneaderRate: found.kneaderRate,
      bakerRate: found.bakerRate,
      tawaljiRate: found.tawaljiRate,
    );
    workersPay = computeWorkersPay(
      batches: batchTotal,
      kneaderRate: found.kneaderRate,
      bakerRate: found.bakerRate,
      tawaljiRate: found.tawaljiRate,
    );
    fixed = fixedRows;
    variable = variableRows;
    personal = personalRows;
    monthly = month;
    totals = summarizeExpenses(
      fixed: fixedRows.map((row) => row.amount).toList(),
      variable: variableRows.map((row) => row.amount).toList(),
      personal: personalRows.map((row) => row.amount).toList(),
      workersPay: workersPay,
    );
  }

  String _clamp(String wanted) {
    var result = wanted;
    final now = today;
    if (result.compareTo(now) > 0) {
      result = now;
    }
    final start = startDate;
    if (start != null && result.compareTo(start) < 0) {
      result = start;
    }
    return result;
  }

  String _describe(Object e, String prefix) {
    final text = e.toString();
    if (text.contains('day is locked')) {
      return lockedDayMessage;
    }
    if (text.contains('not assigned')) {
      return 'هذا التاريخ قبل بداية عملك في المخبز';
    }
    return '$prefix: $text';
  }

  /// يشغّل العمليات بالترتيب، وفشل إحداها لا يوقف الطابور.
  Future<void> _enqueue(Future<void> Function() operation) {
    final next = _pending.then((_) => operation());
    _pending = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
