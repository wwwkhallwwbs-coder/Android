import 'package:flutter/foundation.dart';

import '../../core/accounting.dart';
import '../../data/day_repository.dart';
import '../../data/models.dart';
import '../../data/settings_repository.dart';
import '../../data/stock_repository.dart';
import '../../data/util.dart';
import '../common/day_screen_controller.dart';
import '../production/production_controller.dart' show lockedDayMessage;

/// حالة شاشة «المخزون»: الدقيق والخميرة والغاز لليوم المعروض.
///
/// الخميرة بالباكو: «المستخدم» منها يُحسب من العجنات (عدد العجنات × الخميرة لكل
/// عجنة من الإعدادات) ولا يكتبه الوكيل، وللوكيل أن يكتب «المتبقي الفعلي» الذي عدّه
/// فيقارنه التطبيق بالمحسوب ويُنبّه إن نقص.
/// الدقيق يُخزَّن بالكيلو ويُعرض بالشوال (حجم الشوال 50 أو 25 كجم من
/// الإعدادات)، فكل كتابة للدقيق بالشوال تُحوَّل هنا إلى كجم. «المستخدم»
/// (المعجون) من الدقيق لا يكتبه الوكيل هنا: يأتي من العجنات التي تُسجَّل في
/// شاشة الإنتاج. «الموجود أول اليوم» يأتي تلقائياً من متبقي اليوم السابق، ولا
/// يكتبه الوكيل إلا في أول يوم. الخميرة والغاز بالوحدة.
/// الحساب كله من `lib/core/accounting.dart`، والكتابة عبر المستودعات.
///
/// كل العمليات تُنفَّذ بترتيب استدعائها (طابور واحد)، وأخطاؤها تُحفظ في [error].
class StockController extends ChangeNotifier implements DayScreenController {
  StockController({
    required DayRepository days,
    required StockRepository stock,
    required SettingsRepository settings,
    DateTime Function()? clock,
  })  : _days = days,
        _stock = stock,
        _settings = settings,
        _clock = clock ?? DateTime.now;

  final DayRepository _days;
  final StockRepository _stock;
  final SettingsRepository _settings;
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

  /// صفوف المخزون (الدقيق بالكيلو). null إن لم يُفتح اليوم، أو كان مقفلاً بلا مخزون.
  StockLine? flour;
  StockLine? yeast;
  StockLine? gas;

  /// عجنات اليوم الفعالة (الأكبر حجماً أولاً)، تُكتب من شاشة الإنتاج.
  List<BatchLine> batches = const <BatchLine>[];

  /// الأصناف التي أُخذ «موجودها أول اليوم» تلقائياً من يوم سابق (لا يكتبها الوكيل).
  Set<StockItem> carried = const <StockItem>{};

  /// حجم الشوال (كجم) المستعمل في العرض: 50 أو 25.
  double sackKg = 50;

  /// الخميرة لكل عجنة بالباكو (1 كامل أو 0.75 إلا ربع) من الإعدادات.
  double yeastPerBatch = yeastFullPack;

  String get today => formatDate(_clock());

  bool get isToday => date == today;

  bool get isLocked => day?.isLocked ?? false;

  bool get canGoPrevious {
    final start = startDate;
    return start != null && date.compareTo(start) > 0;
  }

  bool get canGoNext => date.compareTo(today) < 0;

  /// هل لليوم صفوف مخزون تُعرض؟
  bool get hasStock => flour != null && yeast != null && gas != null;

  /// هل «الموجود أول اليوم» من [item] يأتي من يوم سابق؟
  bool isOpeningAuto(StockItem item) => carried.contains(item);

  /// الدقيق المعجون اليوم بالكيلو والشوال.
  double get kneadedKg => kneadedFlourKg(batches);

  double get kneadedSacks => sacksOf(kneadedKg);

  /// عدد عجنات اليوم (كل الأحجام).
  int get batchCount => totalBatchCount(batches);

  /// المتبقي الفعلي من الخميرة الذي عدّه الوكيل، أو null إن لم يعدّه.
  double? get yeastCounted => yeast?.counted;

  /// كم باكو نقص المتبقي الفعلي عن المحسوب، أو null إن لم يعدّ الوكيل. الصفر: لا عجز.
  double? get yeastShortfallPacks {
    final line = yeast;
    final counted = line?.counted;
    if (line == null || counted == null) {
      return null;
    }
    return yeastShortfall(expectedClosing: closingOf(line), counted: counted);
  }

  /// كم باكو زاد المتبقي الفعلي عن المحسوب (غالباً وارد لم يُسجَّل)، أو null.
  double? get yeastSurplusPacks {
    final line = yeast;
    final counted = line?.counted;
    if (line == null || counted == null) {
      return null;
    }
    return yeastShortfall(expectedClosing: counted, counted: closingOf(line));
  }

  /// يحوّل كجم دقيق إلى أشولة بحجم الشوال المختار.
  double sacksOf(double kg) => kgToSacks(kg, sackKg);

  /// متبقي صف مخزون (بوحدته: كجم للدقيق).
  double closingOf(StockLine line) => stockClosing(
        opening: line.opening,
        incoming: line.incoming,
        outgoing: line.outgoing,
        used: line.used,
      );

  /// هل أي صنف متبقيه سالب؟ غالباً خطأ في إدخال الأرقام.
  bool get hasNegativeClosing {
    for (final line in [flour, yeast, gas]) {
      if (line != null && closingOf(line) < 0) {
        return true;
      }
    }
    return false;
  }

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

  /// يفتح اليوم المعروض (يُنشأ بأسعار الإعدادات الحالية).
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

  /// يكتب خانة من الدقيق **بالشوال** (الموجود أو الوارد أو الصادر)، ويخزّنها بالكجم.
  Future<void> setFlour(StockField field, double sacks) {
    return _write((current) async {
      if (field == StockField.used) {
        throw ArgumentError('الدقيق المستخدم يُحسب من العجنات');
      }
      _checkOpening(StockItem.flour, field);
      await _stock.setField(current.id, StockItem.flour, field, sacks * sackKg);
    });
  }

  /// يكتب خانة من الخميرة أو الغاز (بالوحدة).
  Future<void> setUnits(StockItem item, StockField field, double value) {
    return _write((current) async {
      if (item == StockItem.flour) {
        throw ArgumentError('الدقيق يُكتب بالشوال (setFlour)');
      }
      if (item == StockItem.yeast && field == StockField.used) {
        throw ArgumentError('الخميرة المستخدمة تُحسب من العجنات');
      }
      _checkOpening(item, field);
      await _stock.setField(current.id, item, field, value);
    });
  }

  /// يكتب المتبقي الفعلي من الخميرة الذي عدّه الوكيل، أو يمسحه بـ null.
  Future<void> setYeastCounted(double? value) {
    return _write((current) async {
      await _stock.setCounted(current.id, StockItem.yeast, value);
    });
  }

  void _checkOpening(StockItem item, StockField field) {
    if (field == StockField.opening && carried.contains(item)) {
      throw ArgumentError('الموجود أول اليوم يؤخذ من متبقي اليوم السابق');
    }
  }

  /// يغيّر حجم الشوال المعروض (50 أو 25 كجم). وحدة عرض فقط: الكميات المخزنة
  /// بالكجم لا تتغير، وهو مسموح حتى في اليوم المقفل.
  Future<void> setSackSize(double kg) {
    return _enqueue(() async {
      try {
        if (kg != 25 && kg != 50) {
          throw ArgumentError('حجم الشوال 25 أو 50 كجم');
        }
        await _settings.set(SettingKeys.sackSizeKg, kg);
        sackKg = kg;
        error = null;
      } on Object catch (e) {
        error = _describe(e, 'تعذر الحفظ');
      }
      _notify();
    });
  }

  void dismissError() {
    if (error != null) {
      error = null;
      _notify();
    }
  }

  Future<void> _write(Future<void> Function(DayRecord current) action) {
    return _enqueue(() async {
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
        } on Object catch (e) {
          error = _describe(e, 'تعذر الحفظ');
        }
      }
      _notify();
    });
  }

  /// يقرأ اليوم المعروض ومخزونه وعجناته من القاعدة. اليوم المفتوح تُنشأ صفوف
  /// مخزونه الناقصة (الموجود أول اليوم من متبقي اليوم السابق).
  Future<void> _refresh() async {
    final size = await _settings.getDouble(SettingKeys.sackSizeKg);
    sackKg = (size == 25 || size == 50) ? size! : 50;
    yeastPerBatch = yeastPerBatchOf(
      stored: await _settings.getDouble(SettingKeys.yeastPerBatch),
      batchKg: await _settings.getDouble(SettingKeys.batchSizeKg),
    );

    final found = await _days.find(date);
    day = found;
    if (found == null) {
      flour = null;
      yeast = null;
      gas = null;
      batches = const <BatchLine>[];
      carried = const <StockItem>{};
      return;
    }
    if (!found.isLocked) {
      carried = await _stock.ensureDay(found);
    } else {
      carried = const <StockItem>{};
    }
    final lines = await _stock.lines(found.id);
    flour = _lineOf(lines, StockItem.flour);
    yeast = _lineOf(lines, StockItem.yeast);
    gas = _lineOf(lines, StockItem.gas);
    batches = await _stock.batches(found.id);
  }

  StockLine? _lineOf(List<StockLine> lines, StockItem item) {
    for (final line in lines) {
      if (line.item == item) {
        return line;
      }
    }
    return null;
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
    if (e is ArgumentError) {
      return '$prefix: ${e.message}';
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
