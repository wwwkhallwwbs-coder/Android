import 'package:flutter/foundation.dart';

import '../../core/accounting.dart';
import '../../data/day_repository.dart';
import '../../data/distribution_repository.dart';
import '../../data/expense_repository.dart';
import '../../data/models.dart';
import '../../data/remittance_repository.dart';
import '../../data/util.dart';
import '../common/day_screen_controller.dart';
import '../production/production_controller.dart' show lockedDayMessage;

/// حالة شاشة «الحساب»: حساب البنكجي لليوم المعروض (إيراد الشباك − المصروفات
/// العامة)، وتوريدة البنكجي المسجلة، وفرقها عن المطلوب.
///
/// المعادلات من `lib/core/accounting.dart` فقط. المتحكم يقرأ إنتاج اليوم
/// وموزعيه ومصروفاته، فيمرّرها إلى المعادلات، ويكتب التوريدة عبر المستودع.
/// كل العمليات تُنفَّذ بترتيب استدعائها (طابور واحد)، وأخطاؤها تُحفظ في [error].
///
/// مصروفات الوكيل الشخصية لا تدخل حساب البنكجي أبداً (تُعرض في قسم المصروفات،
/// وتخص حساب الوكيل في مرحلة لاحقة).
class AccountsController extends ChangeNotifier implements DayScreenController {
  AccountsController({
    required DayRepository days,
    required DistributionRepository distribution,
    required ExpenseRepository expenses,
    required RemittanceRepository remittances,
    DateTime Function()? clock,
  })  : _days = days,
        _distribution = distribution,
        _expenses = expenses,
        _remittances = remittances,
        _clock = clock ?? DateTime.now;

  final DayRepository _days;
  final DistributionRepository _distribution;
  final ExpenseRepository _expenses;
  final RemittanceRepository _remittances;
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

  /// الشباك: المجموع الكلي والموزَّع وعيش الشباك وإيراده.
  WindowAccount? window;

  /// مجاميع مصروفات اليوم (العامة والشخصية).
  ExpenseTotals? expenseTotals;

  /// حساب البنكجي (يشمل المورَّد المسجل وفرقه).
  BankajiAccount? bankaji;

  /// توريدة البنكجي المسجلة، أو null إن لم تُسجَّل بعد.
  RemittanceRow? remittance;

  /// تمّ حفظ توريدة للتو (لعرض تأكيد قصير). يُمسح عند أي تغيير آخر.
  bool justSaved = false;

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
      justSaved = false;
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

  /// يسجّل توريدة البنكجي لليوم المعروض. التحويل البنكي يحتاج [referenceNo].
  Future<void> saveBankajiRemittance({
    required int amount,
    required RemittanceMethod method,
    String? referenceNo,
  }) {
    return _enqueue(() async {
      final current = day;
      justSaved = false;
      if (current == null) {
        error = 'افتح اليوم أولاً';
      } else if (current.isLocked) {
        error = lockedDayMessage;
      } else {
        try {
          await _remittances.save(
            current.id,
            RemittanceRole.bankaji,
            amount: amount,
            method: method,
            referenceNo: referenceNo,
          );
          await _refresh();
          error = null;
          justSaved = true;
        } on Object catch (e) {
          error = _describe(e, 'تعذر الحفظ');
        }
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

  /// يقرأ اليوم المعروض ويحسب حساب البنكجي بمعادلات lib/core.
  Future<void> _refresh() async {
    final found = await _days.find(date);
    day = found;
    if (found == null) {
      window = null;
      expenseTotals = null;
      bankaji = null;
      remittance = null;
      return;
    }
    final production = await _days.production(found);
    final people = await _distribution.rowsForDay(
      found.id,
      onlyWithEntries: found.isLocked,
    );
    final distributed = totalDistribution(
      people.map(
        (row) => DistributorLine(
          name: row.name,
          loaves: row.loaves,
          paid: row.paid,
          distributionPrice: found.distributionPrice,
        ),
      ),
    );
    final items = await _expenses.forDay(found.id);
    List<int> amounts(ExpenseKind kind) => [
          for (final item in items)
            if (item.kind == kind) item.amount,
        ];
    final saved = await _remittances.forDay(found.id, RemittanceRole.bankaji);
    final totals = summarizeExpenses(
      fixed: amounts(ExpenseKind.fixed),
      variable: amounts(ExpenseKind.variable),
      personal: amounts(ExpenseKind.personal),
    );
    final shop = computeWindowAccount(
      totalLoaves: production.total,
      distributedLoaves: distributed.loaves,
      windowPrice: found.windowPrice,
    );
    window = shop;
    expenseTotals = totals;
    remittance = saved;
    bankaji = computeBankajiAccount(
      windowRevenue: shop.windowRevenue,
      generalExpenses: totals.general,
      remitted: saved?.amount ?? 0,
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
