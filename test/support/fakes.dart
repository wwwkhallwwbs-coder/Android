import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/accounting.dart';
import 'package:makhbazak/core/labels_ar.dart';
import 'package:makhbazak/data/account_repository.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/distribution_repository.dart';
import 'package:makhbazak/data/expense_repository.dart';
import 'package:makhbazak/data/history_repository.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/remittance_repository.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:makhbazak/data/stock_repository.dart';
import 'package:makhbazak/features/accounts/receipt_photos.dart';
import 'package:sqflite/sqflite.dart';

/// بدائل المستودعات لاختبارات الواجهة: كل شيء في الذاكرة وبلا قاعدة بيانات،
/// فيعمل داخل الزمن المزيَّف لاختبارات الواجهة بلا أي دخل/خرج فعلي.
/// (القاعدة الحقيقية تُختبر في test/data وفي اختبارات المتحكمات.)
///
/// دوال `seed…` متزامنة لتجهيز الحالة قبل عرض الشاشة.

/// قاعدة وهمية: أي استعمال لها خطأ في الاختبار (البدائل لا تلمسها).
class _NoDatabase extends Fake implements Database {}

class FakeDays extends DayRepository {
  FakeDays({
    this.start = '2026-11-01',
    this.hasSettings = true,
    this.windowPrice = 100,
    this.distributionPrice = 90,
    this.targetPerSack = 900,
    this.kneaderRate = 0,
    this.bakerRate = 0,
    this.tawaljiRate = 0,
  }) : super(
          _NoDatabase(),
          bakeryId: 'bakery',
          agentId: 'agent',
          deviceId: 'device',
        );

  final String start;
  bool hasSettings;
  final int windowPrice;
  final int distributionPrice;
  final int targetPerSack;

  /// أجور العجنة التي تُنسخ إلى كل يوم جديد.
  final int kneaderRate;
  final int bakerRate;
  final int tawaljiRate;

  final Map<String, DayRecord> _byDate = <String, DayRecord>{};
  final Map<String, Map<int, int>> _sacksOfDay = <String, Map<int, int>>{};
  int _next = 0;

  /// ينشئ يوماً (مفتوحاً أو مقفلاً) بقطعيات الجوالات [loaves] بالترتيب.
  DayRecord seedDay(
    String date, {
    List<int> loaves = const <int>[],
    bool locked = false,
  }) {
    final record = DayRecord(
      id: 'day-${_next++}',
      date: date,
      status: locked ? 'locked' : 'open',
      windowPrice: windowPrice,
      distributionPrice: distributionPrice,
      targetPerSack: targetPerSack,
      batchSizeKg: 50,
      kneaderRate: kneaderRate,
      bakerRate: bakerRate,
      tawaljiRate: tawaljiRate,
    );
    _byDate[date] = record;
    final entries = <int, int>{};
    for (var i = 0; i < loaves.length; i++) {
      entries[i + 1] = loaves[i];
    }
    _sacksOfDay[record.id] = entries;
    return record;
  }

  /// كل الأيام مرتبة بالتاريخ.
  List<DayRecord> get allDays {
    final dates = _byDate.keys.toList()..sort();
    return <DayRecord>[for (final date in dates) _byDate[date]!];
  }

  /// يقفل اليوم [dayId] (كما يفعل قفل اليوم الحقيقي).
  void lockDay(String dayId) {
    for (final entry in _byDate.entries.toList()) {
      final old = entry.value;
      if (old.id != dayId) {
        continue;
      }
      _byDate[entry.key] = old.copyWith(status: 'locked');
    }
  }

  @override
  Future<List<DayRecord>> daysBetween(String? after, String before) async => [
        for (final day in allDays)
          if (day.date.compareTo(before) < 0 &&
              (after == null || day.date.compareTo(after) > 0))
            day,
      ];

  /// اليوم بتاريخه إن وُجد (متزامن، لتجهيز الحالة).
  DayRecord? peek(String date) => _byDate[date];

  @override
  Future<DayRecord?> find(String date) async => _byDate[date];

  @override
  Future<DayRecord> getOrCreate(String date) async => _byDate[date] ?? seedDay(date);

  @override
  Future<void> updatePrices(
    String dayId, {
    int? windowPrice,
    int? distributionPrice,
  }) async {
    for (final entry in _byDate.entries.toList()) {
      final old = entry.value;
      if (old.id != dayId) {
        continue;
      }
      if (old.isLocked) {
        throw StateError('day is locked');
      }
      _byDate[entry.key] = old.copyWith(
        windowPrice: windowPrice,
        distributionPrice: distributionPrice,
      );
    }
  }

  @override
  Future<void> updateBatchSize(String dayId, double sizeKg) async {
    if (sizeKg != 37.5 && sizeKg != 50) {
      throw ArgumentError('حجم العجنة 37.5 أو 50 كجم');
    }
    for (final entry in _byDate.entries.toList()) {
      final old = entry.value;
      if (old.id != dayId) {
        continue;
      }
      if (old.isLocked) {
        throw StateError('day is locked');
      }
      _byDate[entry.key] = old.copyWith(batchSizeKg: sizeKg);
    }
  }

  /// آخر أجور كُتبت عبر [updateWorkerRates].
  List<int>? lastWorkerRates;

  @override
  Future<void> updateWorkerRates(
    String dayId, {
    required int kneaderRate,
    required int bakerRate,
    required int tawaljiRate,
  }) async {
    if (kneaderRate < 0 || bakerRate < 0 || tawaljiRate < 0) {
      throw ArgumentError('الأجر لا يكون سالباً');
    }
    for (final entry in _byDate.entries.toList()) {
      final old = entry.value;
      if (old.id != dayId) {
        continue;
      }
      if (old.isLocked) {
        throw StateError('day is locked');
      }
      _byDate[entry.key] = old.copyWith(
        kneaderRate: kneaderRate,
        bakerRate: bakerRate,
        tawaljiRate: tawaljiRate,
      );
      lastWorkerRates = <int>[kneaderRate, bakerRate, tawaljiRate];
    }
  }

  final Map<String, int> _batchCounts = <String, int>{};

  /// يزرع عدد عجنات اليوم (أساس حساب العمال).
  void seedBatchCount(String dayId, int count) {
    _batchCounts[dayId] = count;
  }

  @override
  Future<int> batchCount(String dayId) async => _batchCounts[dayId] ?? 0;

  @override
  Future<bool> hasOpeningSettings() async => hasSettings;

  @override
  Future<String?> agentStartDate() async => start;

  @override
  Future<void> setSack(String dayId, int seq, int loaves) async {
    _sacksOfDay.putIfAbsent(dayId, () => <int, int>{})[seq] = loaves;
  }

  @override
  Future<void> cancelSack(String dayId, int seq) async {
    _sacksOfDay[dayId]?.remove(seq);
  }

  @override
  Future<List<SackEntry>> sacks(String dayId) async {
    final entries = _sacksOfDay[dayId] ?? const <int, int>{};
    final seqs = entries.keys.toList()..sort();
    return <SackEntry>[
      for (final seq in seqs) SackEntry(seq: seq, loaves: entries[seq]!),
    ];
  }
}

class FakeSettings extends SettingsRepository {
  FakeSettings() : super(_NoDatabase(), bakeryId: 'bakery', deviceId: 'device');

  /// ما كُتب في الإعدادات (المفتاح ← القيمة).
  final Map<String, Object> saved = <String, Object>{};

  @override
  Future<void> set(String key, Object value) async {
    saved[key] = value;
  }

  @override
  Future<String?> get(String key) async => saved[key]?.toString();
}

/// مخزون في الذاكرة: صفوف الدقيق/الخميرة/الغاز وعجنات كل يوم.
/// «المستخدم» من الدقيق يتبع مجموع العجنات كما في المستودع الحقيقي.
class FakeStock extends StockRepository {
  FakeStock() : super(_NoDatabase(), bakeryId: 'bakery', deviceId: 'device');

  final Map<String, Map<StockItem, Map<StockField, double>>> _lines =
      <String, Map<StockItem, Map<StockField, double>>>{};
  final Map<String, Map<double, int>> _batches = <String, Map<double, int>>{};
  final Map<String, Map<StockItem, double>> _counted = <String, Map<StockItem, double>>{};

  /// الخميرة لكل عجنة (باكو) كما في الإعدادات: «المستخدم» منها = عدد العجنات × هذا.
  double yeastPerBatch = 1;

  /// يزرع صف مخزون ليوم (الدقيق بالكجم).
  void seedLine(
    String dayId,
    StockItem item, {
    double opening = 0,
    double incoming = 0,
    double outgoing = 0,
    double used = 0,
  }) {
    _lines.putIfAbsent(dayId, () => <StockItem, Map<StockField, double>>{})[item] =
        <StockField, double>{
      StockField.opening: opening,
      StockField.incoming: incoming,
      StockField.outgoing: outgoing,
      StockField.used: used,
    };
  }

  /// يزرع عجنات حجم لليوم، ويحدّث «المستخدم» من الدقيق إن وُجد صفه.
  void seedBatches(String dayId, double sizeKg, int count) {
    _batches.putIfAbsent(dayId, () => <double, int>{})[sizeKg] = count;
    _syncUsed(dayId);
  }

  /// يزرع المتبقي الفعلي (الجرد) لصنف في يوم.
  void seedCounted(String dayId, StockItem item, double value) {
    _counted.putIfAbsent(dayId, () => <StockItem, double>{})[item] = value;
  }

  void _syncUsed(String dayId) {
    final flour = _lines[dayId]?[StockItem.flour];
    if (flour != null) {
      flour[StockField.used] = kneadedFlourKg(_batchLines(dayId));
    }
    final yeast = _lines[dayId]?[StockItem.yeast];
    if (yeast != null) {
      yeast[StockField.used] = yeastUsedPacks(
        batches: totalBatchCount(_batchLines(dayId)),
        perBatch: yeastPerBatch,
      );
    }
  }

  List<BatchLine> _batchLines(String dayId) {
    final byKg = _batches[dayId] ?? const <double, int>{};
    final sizes = byKg.keys.toList()..sort((a, b) => b.compareTo(a));
    return <BatchLine>[
      for (final size in sizes)
        if (byKg[size]! > 0) BatchLine(sizeKg: size, count: byKg[size]!),
    ];
  }

  @override
  Future<List<StockLine>> lines(String dayId) async {
    final byItem = _lines[dayId] ?? const <StockItem, Map<StockField, double>>{};
    return <StockLine>[
      for (final item in StockItem.values)
        if (byItem[item] != null)
          StockLine(
            item: item,
            opening: byItem[item]![StockField.opening]!,
            incoming: byItem[item]![StockField.incoming]!,
            outgoing: byItem[item]![StockField.outgoing]!,
            used: byItem[item]![StockField.used]!,
            counted: _counted[dayId]?[item],
          ),
    ];
  }

  @override
  Future<void> setCounted(String dayId, StockItem item, double? value) async {
    if (value != null && value < 0) {
      throw ArgumentError('الكمية لا تكون سالبة');
    }
    if (value == null) {
      _counted[dayId]?.remove(item);
    } else {
      seedCounted(dayId, item, value);
    }
  }

  /// الأصناف التي يعدّها هذا المزيّف «مرحَّلة من أمس» عند فتح اليوم.
  Set<StockItem> carriedItems = <StockItem>{};

  @override
  Future<Set<StockItem>> ensureDay(DayRecord day) async {
    for (final item in StockItem.values) {
      final byItem = _lines.putIfAbsent(day.id, () => <StockItem, Map<StockField, double>>{});
      if (byItem[item] == null) {
        seedLine(day.id, item);
      }
    }
    _syncUsed(day.id);
    return Set<StockItem>.of(carriedItems);
  }

  @override
  Future<void> setField(
    String dayId,
    StockItem item,
    StockField field,
    double value,
  ) async {
    if (value < 0) {
      throw ArgumentError('الكمية لا تكون سالبة');
    }
    if (_lines[dayId]?[item] == null) {
      seedLine(dayId, item);
    }
    _lines[dayId]![item]![field] = value;
  }

  @override
  Future<List<BatchLine>> batches(String dayId) async => _batchLines(dayId);

  @override
  Future<void> setBatchCount(String dayId, double sizeKg, int count) async {
    if (count < 0 || count > maxBatchesPerDay) {
      throw ArgumentError('عدد العجنات من 0 إلى $maxBatchesPerDay');
    }
    seedBatches(dayId, sizeKg, count);
  }

  @override
  Future<void> moveBatches(String dayId, double fromKg, double toKg) async {
    final byKg = _batches[dayId];
    final count = byKg?[fromKg] ?? 0;
    if (count == 0) {
      return;
    }
    byKg![fromKg] = 0;
    byKg[toKg] = count;
    _syncUsed(dayId);
  }
}

class FakeDistribution extends DistributionRepository {
  FakeDistribution()
      : super(_NoDatabase(), bakeryId: 'bakery', deviceId: 'device');

  final List<DistributorInfo> _people = <DistributorInfo>[];
  final Map<String, Map<String, int>> _loaves = <String, Map<String, int>>{};
  final Map<String, Map<String, int>> _paid = <String, Map<String, int>>{};
  int _next = 0;

  /// يضيف موزعاً باسمه (دون فحص).
  DistributorInfo seed(String name) {
    final info = DistributorInfo(id: 'dist-${_next++}', name: name);
    _people.add(info);
    return info;
  }

  void seedLoaves(String dayId, String distributorId, int loaves) {
    _loaves.putIfAbsent(dayId, () => <String, int>{})[distributorId] = loaves;
  }

  void seedPaid(String dayId, String distributorId, int paid) {
    _paid.putIfAbsent(dayId, () => <String, int>{})[distributorId] = paid;
  }

  bool _taken(String name, {String? exceptId}) =>
      _people.any((p) => p.name == name && p.id != exceptId);

  String _nextDefaultName() {
    var n = 1;
    while (_taken(defaultDistributorName(n))) {
      n++;
    }
    return defaultDistributorName(n);
  }

  @override
  Future<List<DistributorInfo>> distributors() async =>
      List<DistributorInfo>.of(_people);

  @override
  Future<DistributorInfo> addDistributor([String? name]) async {
    final String wanted = name == null ? _nextDefaultName() : name.trim();
    if (wanted.isEmpty) {
      throw ArgumentError('اكتب اسم الموزع');
    }
    if (_taken(wanted)) {
      throw StateError('يوجد موزع بهذا الاسم');
    }
    return seed(wanted);
  }

  @override
  Future<void> renameDistributor(String id, String name) async {
    final wanted = name.trim();
    if (wanted.isEmpty) {
      throw ArgumentError('اكتب اسم الموزع');
    }
    if (_taken(wanted, exceptId: id)) {
      throw StateError('يوجد موزع بهذا الاسم');
    }
    final index = _people.indexWhere((p) => p.id == id);
    if (index >= 0) {
      _people[index] = DistributorInfo(id: id, name: wanted);
    }
  }

  @override
  Future<List<DistributionRow>> rowsForDay(
    String dayId, {
    required bool onlyWithEntries,
  }) async {
    final loaves = _loaves[dayId] ?? const <String, int>{};
    final paid = _paid[dayId] ?? const <String, int>{};
    return <DistributionRow>[
      for (final p in _people)
        if (!onlyWithEntries || loaves.containsKey(p.id) || paid.containsKey(p.id))
          DistributionRow(
            distributorId: p.id,
            name: p.name,
            loaves: loaves[p.id] ?? 0,
            paid: paid[p.id] ?? 0,
          ),
    ];
  }

  @override
  Future<void> setLoaves(String dayId, String distributorId, int loaves) async {
    if (loaves < 0) {
      throw ArgumentError.value(loaves, 'loaves', 'الكمية لا تكون سالبة');
    }
    seedLoaves(dayId, distributorId, loaves);
  }

  @override
  Future<void> setPaid(String dayId, String distributorId, int paid) async {
    if (paid < 0) {
      throw ArgumentError.value(paid, 'paid', 'المبلغ لا يكون سالباً');
    }
    seedPaid(dayId, distributorId, paid);
  }
}

class FakeExpenses extends ExpenseRepository {
  FakeExpenses()
      : super(
          _NoDatabase(),
          bakeryId: 'bakery',
          agentId: 'agent',
          deviceId: 'device',
        );

  final Map<String, List<ExpenseRow>> _byDay = <String, List<ExpenseRow>>{};
  int _next = 0;

  /// إجمالي الشهر الشخصي المعروض. الافتراضي: يُحسب من بنود كل الأيام المزروعة.
  MonthlyPersonal? monthlyOverride;

  /// يضيف بنداً لليوم (دون فحص).
  ExpenseRow seed(String dayId, ExpenseKind kind, String name, int amount) {
    final row = ExpenseRow(id: 'exp-${_next++}', kind: kind, name: name, amount: amount);
    _byDay.putIfAbsent(dayId, () => <ExpenseRow>[]).add(row);
    return row;
  }

  bool _fixedTaken(String dayId, String name, {String? exceptId}) =>
      (_byDay[dayId] ?? const <ExpenseRow>[]).any(
        (row) => row.kind == ExpenseKind.fixed && row.name == name && row.id != exceptId,
      );

  String _clean(String name) {
    final cleaned = name.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError('اكتب اسم البند');
    }
    return cleaned;
  }

  @override
  Future<List<ExpenseRow>> forDay(String dayId) async =>
      List<ExpenseRow>.of(_byDay[dayId] ?? const <ExpenseRow>[]);

  @override
  Future<List<ExpenseRow>> templates() async => const <ExpenseRow>[];

  @override
  Future<ExpenseRow> add(
    String dayId,
    ExpenseKind kind,
    String name,
    int amount, {
    bool syncTemplate = false,
  }) async {
    final cleaned = _clean(name);
    if (amount < 0) {
      throw ArgumentError('المبلغ لا يكون سالباً');
    }
    if (kind == ExpenseKind.fixed && _fixedTaken(dayId, cleaned)) {
      throw StateError('يوجد بند ثابت بهذا الاسم');
    }
    return seed(dayId, kind, cleaned, amount);
  }

  @override
  Future<void> update(
    String id,
    String name,
    int amount, {
    bool syncTemplate = false,
  }) async {
    final cleaned = _clean(name);
    if (amount < 0) {
      throw ArgumentError('المبلغ لا يكون سالباً');
    }
    for (final entry in _byDay.entries) {
      final index = entry.value.indexWhere((row) => row.id == id);
      if (index < 0) {
        continue;
      }
      final old = entry.value[index];
      if (old.kind == ExpenseKind.fixed && _fixedTaken(entry.key, cleaned, exceptId: id)) {
        throw StateError('يوجد بند ثابت بهذا الاسم');
      }
      entry.value[index] = ExpenseRow(id: id, kind: old.kind, name: cleaned, amount: amount);
      return;
    }
    throw StateError('البند غير موجود');
  }

  @override
  Future<void> cancel(String id, {bool syncTemplate = false}) async {
    for (final rows in _byDay.values) {
      final index = rows.indexWhere((row) => row.id == id);
      if (index >= 0) {
        rows.removeAt(index);
        return;
      }
    }
    throw StateError('البند غير موجود');
  }

  @override
  Future<MonthlyPersonal> monthlyPersonal(String date) async {
    final fixed = monthlyOverride;
    if (fixed != null) {
      return fixed;
    }
    final personal = [
      for (final rows in _byDay.values)
        for (final row in rows)
          if (row.kind == ExpenseKind.personal) row,
    ];
    return MonthlyPersonal(
      count: personal.length,
      total: personal.fold<int>(0, (sum, row) => sum + row.amount),
    );
  }
}

/// توريدات في الذاكرة (يوم ← صاحب ← توريدة)، بنفس فحوص المستودع الحقيقي.
class FakeRemittances extends RemittanceRepository {
  FakeRemittances() : super(_NoDatabase(), bakeryId: 'bakery', deviceId: 'device');

  final Map<String, Map<RemittanceRole, RemittanceRow>> _byDay =
      <String, Map<RemittanceRole, RemittanceRow>>{};

  /// يزرع توريدة (دون فحص).
  void seed(
    String dayId,
    RemittanceRole role,
    int amount, {
    RemittanceMethod method = RemittanceMethod.cash,
    String? referenceNo,
    String? receiptImagePath,
  }) {
    _byDay.putIfAbsent(dayId, () => <RemittanceRole, RemittanceRow>{})[role] =
        RemittanceRow(
      amount: amount,
      method: method,
      referenceNo: referenceNo,
      receiptImagePath: receiptImagePath,
    );
  }

  /// آخر ما كُتب عبر [save] (للتحقق في الاختبارات).
  RemittanceRow? last;

  @override
  Future<RemittanceRow?> forDay(String dayId, RemittanceRole role) async =>
      _byDay[dayId]?[role];

  @override
  Future<void> save(
    String dayId,
    RemittanceRole role, {
    required int amount,
    required RemittanceMethod method,
    String? referenceNo,
    String? receiptImagePath,
  }) async {
    if (amount < 0) {
      throw ArgumentError('المبلغ لا يكون سالباً');
    }
    final reference = referenceNo?.trim();
    final hasReference = reference != null && reference.isNotEmpty;
    final hasReceipt = receiptImagePath != null && receiptImagePath.trim().isNotEmpty;
    final bank = method == RemittanceMethod.bank;
    if (bank && !hasReference && !hasReceipt) {
      throw ArgumentError('اكتب رقم العملية أو أرفق صورة الإشعار');
    }
    seed(
      dayId,
      role,
      amount,
      method: method,
      referenceNo: bank && hasReference ? reference : null,
      receiptImagePath: bank && hasReceipt ? receiptImagePath : null,
    );
    last = _byDay[dayId]![role];
  }
}

/// لقطات حساب الأيام وقفلها في الذاكرة، بنفس فحوص المستودع الحقيقي
/// (الترتيب، واليوم المقفل). القفل يغيّر حالة اليوم في [days].
class FakeAccounts extends AccountRepository {
  FakeAccounts(this.days) : super(_NoDatabase(), bakeryId: 'bakery', deviceId: 'device');

  final FakeDays days;

  /// لقطات الأيام المقفلة بالتاريخ: المرحَّل منها على الوكيل.
  final Map<String, int> carryByDate = <String, int>{};

  /// آخر حساب قُفل به يوم (للتحقق في الاختبارات).
  DayAccount? lastAccount;

  /// يزرع يوماً مقفلاً سابقاً بمرحَّله (دون فحص).
  void seedClosed(String date, int carryOut) {
    final day = days.peek(date) ?? days.seedDay(date, locked: true);
    days.lockDay(day.id);
    carryByDate[date] = carryOut;
  }

  @override
  Future<AgentCarry?> latestBefore(String date) async {
    final dates = carryByDate.keys.where((d) => d.compareTo(date) < 0).toList()..sort();
    if (dates.isEmpty) {
      return null;
    }
    return AgentCarry(date: dates.last, carryOut: carryByDate[dates.last]!);
  }

  @override
  Future<String?> firstOpenBefore(String date) async {
    for (final day in days.allDays) {
      if (day.date.compareTo(date) < 0 && !day.isLocked) {
        return day.date;
      }
    }
    return null;
  }

  @override
  Future<void> closeDay(
    DayRecord day, {
    required DayAccount account,
    required int totalLoaves,
    required int expectedLoaves,
    required int distributedLoaves,
  }) async {
    final earlier = await firstOpenBefore(day.date);
    if (earlier != null) {
      throw StateError('اقفل اليوم $earlier أولاً: الأيام تُقفل بالترتيب');
    }
    final current = await days.find(day.date);
    if (current == null || current.isLocked) {
      throw StateError('day is locked');
    }
    carryByDate[day.date] = account.agentCarryOut;
    lastAccount = account;
    days.lockDay(day.id);
  }
}

/// بديل في الذاكرة لـ [HistoryRepository]: أيام مقفلة مزروعة وطلبات تعديل.
class FakeHistory extends HistoryRepository {
  FakeHistory()
      : super(_NoDatabase(), bakeryId: 'bakery', agentId: 'agent', deviceId: 'device');

  final List<ClosedDay> _closed = <ClosedDay>[];
  final List<EditRequestRow> _requests = <EditRequestRow>[];

  /// إن لم يكن null رُفع هذا الخطأ عند أي قراءة (لاختبار فشل التحميل).
  Object? failReadsWith;

  /// عدد مرات قراءة الأيام (للتحقق من التحديث الصامت).
  int closedDaysCalls = 0;

  /// آخر طلب مسجَّل.
  ({String dayId, String reason})? lastRequest;

  /// يزرع يوماً مقفلاً. المعرّف `day-<date>`.
  ClosedDay seedClosed(
    String date, {
    int total = 9040,
    int expected = 9000,
    int distributed = 730,
    int windowPrice = 100,
    int distributionPrice = 90,
    int expenses = 245000,
    int bankajiRemitted = 586000,
    int carryIn = 0,
    int agentRemitted = 0,
    int personal = 0,
  }) {
    final account = computeDayAccount(
      totalLoaves: total,
      distributedLoaves: distributed,
      windowPrice: windowPrice,
      distributionPrice: distributionPrice,
      generalExpenses: expenses,
      bankajiRemitted: bankajiRemitted,
      agentCarryIn: carryIn,
      agentRemitted: agentRemitted,
      agentPersonalExpenses: personal,
    );
    final day = ClosedDay(
      dayId: 'day-$date',
      date: date,
      totalLoaves: total,
      expectedLoaves: expected,
      distributedLoaves: distributed,
      account: account,
    );
    _closed.add(day);
    return day;
  }

  /// يزرع طلب تعديل معلّقاً.
  void seedRequest(String date, String reason) {
    _requests.add(
      EditRequestRow(
        id: 'req-${_requests.length + 1}',
        dayId: 'day-$date',
        date: date,
        reason: reason,
        status: EditRequestStatus.pending,
        createdAt: '2026-11-24T10:00:00.000',
      ),
    );
  }

  void _maybeFail() {
    final failure = failReadsWith;
    if (failure != null) {
      throw failure;
    }
  }

  @override
  Future<List<String>> months() async {
    _maybeFail();
    final months = _closed.map((d) => d.date.substring(0, 7)).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    return months;
  }

  @override
  Future<List<ClosedDay>> closedDays(String month) async {
    _maybeFail();
    closedDaysCalls++;
    return _closed.where((d) => d.date.startsWith(month)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  @override
  Future<void> requestEdit({required String dayId, required String reason}) async {
    final text = reason.trim();
    if (text.isEmpty) {
      throw ArgumentError('اكتب سبب التعديل');
    }
    final matches = _closed.where((d) => d.dayId == dayId).toList();
    if (matches.isEmpty) {
      throw StateError('اليوم غير موجود');
    }
    if (_requests.any((r) => r.dayId == dayId && r.status == EditRequestStatus.pending)) {
      throw StateError('يوجد طلب معلّق لهذا اليوم');
    }
    lastRequest = (dayId: dayId, reason: text);
    seedRequest(matches.first.date, text);
  }

  @override
  Future<List<EditRequestRow>> requests() async {
    _maybeFail();
    return _requests.reversed.toList();
  }
}

/// صور إشعارات في الذاكرة: لا معرض ولا ملفات. [nextPath] ما يُرجعه الاختيار
/// التالي (null = ألغى المستخدم)، و[failWith] يجعل الاختيار يفشل.
class FakeReceiptPhotos implements ReceiptPhotos {
  String? nextPath;
  Object? failWith;
  int pickCount = 0;

  @override
  Future<String?> pick() async {
    pickCount++;
    final failure = failWith;
    if (failure != null) {
      throw failure;
    }
    return nextPath;
  }

  @override
  Widget image(String path, {double? size}) =>
      SizedBox(
        key: ValueKey<String>('receipt-image-$path-${size == null ? 'full' : 'thumb'}'),
        width: size,
        height: size,
      );
}
