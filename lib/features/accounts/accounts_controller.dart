import 'package:flutter/foundation.dart';

import '../../core/accounting.dart';
import '../../data/account_repository.dart';
import '../../data/day_repository.dart';
import '../../data/distribution_repository.dart';
import '../../data/expense_repository.dart';
import '../../data/models.dart';
import '../../data/remittance_repository.dart';
import '../../data/util.dart';
import '../common/day_screen_controller.dart';
import '../production/production_controller.dart' show lockedDayMessage;

/// حالة شاشة «الحساب»: حساب البنكجي (إيراد الشباك − المصروفات العامة) وتوريدته
/// وفرقها، وحساب الوكيل (حساب البنكجي + حساب التوزيع + المرحَّل من أمس −
/// مصروفاته الشخصية) وتوريدته، ثم قفل اليوم.
///
/// المعادلات من `lib/core/accounting.dart` فقط. المتحكم يقرأ إنتاج اليوم
/// وموزعيه ومصروفاته وتوريداته، فيمرّرها إلى المعادلات، ويكتب التوريدة وقفل
/// اليوم عبر المستودعات. كل العمليات تُنفَّذ بترتيب استدعائها (طابور واحد)،
/// وأخطاؤها تُحفظ في [error].
///
/// المرحَّل من أمس يأتي من آخر لقطة محفوظة (يوم مقفل)، ويُكمل حسابه من الأيام
/// المفتوحة بعدها إن وُجدت. مصروفات الوكيل الشخصية لا تدخل حساب البنكجي أبداً،
/// وتُنقص المطلوب من الوكيل في اليوم نفسه.
class AccountsController extends ChangeNotifier implements DayScreenController {
  AccountsController({
    required DayRepository days,
    required DistributionRepository distribution,
    required ExpenseRepository expenses,
    required RemittanceRepository remittances,
    required AccountRepository accounts,
    DateTime Function()? clock,
  })  : _days = days,
        _distribution = distribution,
        _expenses = expenses,
        _remittances = remittances,
        _accounts = accounts,
        _clock = clock ?? DateTime.now;

  final DayRepository _days;
  final DistributionRepository _distribution;
  final ExpenseRepository _expenses;
  final RemittanceRepository _remittances;
  final AccountRepository _accounts;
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

  /// توريدة الوكيل لصاحب المخبز المسجلة، أو null إن لم تُسجَّل بعد.
  RemittanceRow? agentRemittance;

  /// حساب اليوم كاملاً (البنكجي والوكيل والمرحَّل).
  DayAccount? dayAccount;

  /// ملخص إنتاج اليوم (المجموع والقطعية).
  ProductionSummary? production;

  /// تمّ حفظ توريدة للتو (لعرض تأكيد قصير). يُمسح عند أي تغيير آخر.
  bool justSaved = false;

  /// تمّ قفل اليوم للتو.
  bool justClosed = false;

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
      justClosed = false;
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

  /// يسجّل توريدة البنكجي لليوم المعروض. التحويل البنكي يحتاج [referenceNo] أو
  /// صورة إشعار [receiptImagePath].
  Future<void> saveBankajiRemittance({
    required int amount,
    required RemittanceMethod method,
    String? referenceNo,
    String? receiptImagePath,
  }) {
    return saveRemittance(
      RemittanceRole.bankaji,
      amount: amount,
      method: method,
      referenceNo: referenceNo,
      receiptImagePath: receiptImagePath,
    );
  }

  /// يسجّل توريدة [role] (البنكجي أو الوكيل) لليوم المعروض.
  Future<void> saveRemittance(
    RemittanceRole role, {
    required int amount,
    required RemittanceMethod method,
    String? referenceNo,
    String? receiptImagePath,
  }) {
    return _enqueue(() async {
      final current = day;
      justSaved = false;
      justClosed = false;
      if (current == null) {
        error = 'افتح اليوم أولاً';
      } else if (current.isLocked) {
        error = lockedDayMessage;
      } else {
        try {
          await _remittances.save(
            current.id,
            role,
            amount: amount,
            method: method,
            referenceNo: referenceNo,
            receiptImagePath: receiptImagePath,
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

  /// تنبيهات تُعرض قبل قفل اليوم (لا تمنعه): أشياء قد يكون الوكيل نسيها.
  List<String> get closeWarnings {
    final expenses = expenseTotals;
    return <String>[
      if (production != null && production!.total == 0) 'لم يُسجَّل إنتاج اليوم.',
      if (expenses != null && expenses.general == 0) 'لم تُسجَّل مصروفات عامة اليوم.',
      if (remittance == null) 'لم تُسجَّل توريدة البنكجي.',
      if (agentRemittance == null) 'لم تُسجَّل توريدة الوكيل.',
    ];
  }

  /// «حفظ حساب اليوم»: يحفظ لقطة الحساب ويقفل اليوم (للقراءة فقط بعدها).
  /// لا يُقفل يوم وقبله يوم مفتوح.
  Future<void> closeDay() {
    return _enqueue(() async {
      final current = day;
      justSaved = false;
      justClosed = false;
      if (current == null) {
        error = 'افتح اليوم أولاً';
      } else if (current.isLocked) {
        error = lockedDayMessage;
      } else {
        try {
          final carry = await _carryIn(current);
          final figures = await _figures(current, carry);
          await _accounts.closeDay(
            current,
            account: figures.account,
            totalLoaves: figures.production.total,
            expectedLoaves: figures.production.expected,
            distributedLoaves: figures.distributedLoaves,
          );
          await _refresh();
          error = null;
          justClosed = true;
        } on Object catch (e) {
          error = _describe(e, 'تعذر قفل اليوم');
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

  /// المرحَّل من أمس على الوكيل لصباح [found]: من آخر لقطة محفوظة قبله، ثم
  /// حساب الأيام المفتوحة بعدها بالترتيب (عادة لا يوجد منها شيء لأن الأيام تُقفل
  /// يومياً).
  Future<int> _carryIn(DayRecord found) async {
    final snapshot = await _accounts.latestBefore(found.date);
    var carry = snapshot?.carryOut ?? 0;
    final between = await _days.daysBetween(snapshot?.date, found.date);
    for (final earlier in between) {
      carry = (await _figures(earlier, carry)).account.agentCarryOut;
    }
    return carry;
  }

  /// أرقام يوم واحد من قاعدة البيانات، بمعادلات lib/core.
  Future<_DayFigures> _figures(DayRecord found, int carryIn) async {
    final summary = await _days.production(found);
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
    final workers = computeWorkersPay(
      batches: await _days.batchCount(found.id),
      kneaderRate: found.kneaderRate,
      bakerRate: found.bakerRate,
      tawaljiRate: found.tawaljiRate,
    );
    final totals = summarizeExpenses(
      fixed: amounts(ExpenseKind.fixed),
      variable: amounts(ExpenseKind.variable),
      personal: amounts(ExpenseKind.personal),
      workersPay: workers,
    );
    final bankajiSaved = await _remittances.forDay(found.id, RemittanceRole.bankaji);
    final agentSaved = await _remittances.forDay(found.id, RemittanceRole.agent);
    final shop = computeWindowAccount(
      totalLoaves: summary.total,
      distributedLoaves: distributed.loaves,
      windowPrice: found.windowPrice,
    );
    final account = computeDayAccount(
      totalLoaves: summary.total,
      distributedLoaves: distributed.loaves,
      windowPrice: found.windowPrice,
      distributionPrice: found.distributionPrice,
      generalExpenses: totals.general,
      bankajiRemitted: bankajiSaved?.amount ?? 0,
      agentCarryIn: carryIn,
      agentRemitted: agentSaved?.amount ?? 0,
      agentPersonalExpenses: totals.personal,
    );
    return _DayFigures(
      production: summary,
      distributedLoaves: distributed.loaves,
      window: shop,
      expenses: totals,
      bankajiRemittance: bankajiSaved,
      agentRemittance: agentSaved,
      account: account,
    );
  }

  /// يقرأ اليوم المعروض ويحسب حساب البنكجي والوكيل بمعادلات lib/core.
  Future<void> _refresh() async {
    final found = await _days.find(date);
    day = found;
    if (found == null) {
      window = null;
      expenseTotals = null;
      bankaji = null;
      remittance = null;
      agentRemittance = null;
      dayAccount = null;
      production = null;
      return;
    }
    final figures = await _figures(found, await _carryIn(found));
    window = figures.window;
    expenseTotals = figures.expenses;
    remittance = figures.bankajiRemittance;
    agentRemittance = figures.agentRemittance;
    dayAccount = figures.account;
    production = figures.production;
    bankaji = computeBankajiAccount(
      windowRevenue: figures.window.windowRevenue,
      generalExpenses: figures.expenses.general,
      remitted: figures.bankajiRemittance?.amount ?? 0,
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
    if (e is StateError) {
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

/// أرقام يوم واحد بعد حسابها.
class _DayFigures {
  const _DayFigures({
    required this.production,
    required this.distributedLoaves,
    required this.window,
    required this.expenses,
    required this.bankajiRemittance,
    required this.agentRemittance,
    required this.account,
  });

  final ProductionSummary production;
  final int distributedLoaves;
  final WindowAccount window;
  final ExpenseTotals expenses;
  final RemittanceRow? bankajiRemittance;
  final RemittanceRow? agentRemittance;
  final DayAccount account;
}
