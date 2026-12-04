/// المعادلات المحاسبية لتطبيق «مخبزك» (المواصفة الفنية §4).
///
/// كل المبالغ والكميات أعداد صحيحة (جنيه / عيشة)، والدقيق بالكيلو.
/// دوال نقية بلا قاعدة بيانات ولا واجهة، حتى يسهل اختبارها.
/// لا تحسب هنا الصفوف الملغاة (cancelled_at): الاستعلام هو الذي يستثنيها.

/// حجم العجنة الإضافية الاختيارية (كجم): عجنة أخيرة صغيرة عند الحاجة.
const double extraBatchKg = 25;

/// ملخص إنتاج اليوم (§4.1).
///
/// العجنة الإضافية (25 كجم) إن كُتبت قطعيتها تدخل في المجموع، وتُضاف إلى
/// القطعية المطلوبة حصتها من المستهدف: المستهدف × 25 ÷ حجم العجنة الثابت
/// (450 مع عجنة 50 كجم ومستهدف 900). المتوسط للجوالات العادية فقط.
class ProductionSummary {
  const ProductionSummary({
    required this.sacks,
    required this.total,
    required this.expected,
    this.extraLoaves,
    this.extraExpected = 0,
  });

  /// عدد الجوالات العادية المعبّأة (بلا العجنة الإضافية).
  final int sacks;

  /// المجموع الكلي للعيش = Σ قطعيات كل جوال + قطعية العجنة الإضافية.
  final int total;

  /// القطعية المطلوبة = عدد الجوالات × المستهدف للجوال + حصة العجنة الإضافية.
  final int expected;

  /// قطعية العجنة الإضافية، أو null إن لم تُكتب.
  final int? extraLoaves;

  /// حصة العجنة الإضافية من القطعية المطلوبة (0 إن لم تُكتب).
  final int extraExpected;

  /// الفرق عن القطعية المطلوبة: موجب = زائد، سالب = ناقص.
  int get diff => total - expected;

  /// المتوسط للجوال العادي الواحد = (المجموع − العجنة الإضافية) ÷ عدد الجوالات.
  double get average => sacks == 0 ? 0.0 : (total - (extraLoaves ?? 0)) / sacks;
}

ProductionSummary summarizeProduction({
  required List<int> loavesPerSack,
  required int targetPerSack,
  int? extraLoaves,
  double batchSizeKg = 50,
}) {
  final sacks = loavesPerSack.length;
  final regular = loavesPerSack.fold<int>(0, (sum, value) => sum + value);
  final extraExpected =
      extraLoaves == null ? 0 : (targetPerSack * extraBatchKg / batchSizeKg).round();
  return ProductionSummary(
    sacks: sacks,
    total: regular + (extraLoaves ?? 0),
    expected: sacks * targetPerSack + extraExpected,
    extraLoaves: extraLoaves,
    extraExpected: extraExpected,
  );
}

/// سطر موزع في جدول الموزعين (§4.2).
class DistributorLine {
  const DistributorLine({
    required this.name,
    required this.loaves,
    required this.paid,
    required this.distributionPrice,
  });

  final String name;
  final int loaves;
  final int paid;
  final int distributionPrice;

  /// المستحق = الكمية الموزعة × سعر عيشة التوزيع.
  int get due => loaves * distributionPrice;

  /// المتبقي على الموزع = المستحق − المسدد.
  int get remaining => due - paid;
}

/// إجمالي جدول الموزعين.
class DistributionTotals {
  const DistributionTotals({
    required this.loaves,
    required this.due,
    required this.paid,
  });

  final int loaves;
  final int due;
  final int paid;

  int get remaining => due - paid;
}

DistributionTotals totalDistribution(Iterable<DistributorLine> lines) {
  var loaves = 0;
  var due = 0;
  var paid = 0;
  for (final line in lines) {
    loaves += line.loaves;
    due += line.due;
    paid += line.paid;
  }
  return DistributionTotals(loaves: loaves, due: due, paid: paid);
}

/// حساب اليوم (§4.2 و §4.5).
class DayAccount {
  const DayAccount({
    required this.windowLoaves,
    required this.windowRevenue,
    required this.distributionTotal,
    required this.generalExpenses,
    required this.bankajiRequired,
    required this.bankajiRemitted,
    required this.bankajiDiff,
    required this.agentCarryIn,
    required this.agentPersonalExpenses,
    required this.agentRequired,
    required this.agentRemitted,
    required this.agentCarryOut,
  });

  /// عيش الشباك = المجموع الكلي − الموزع للخارج.
  final int windowLoaves;

  /// إيراد الشباك = عيش الشباك × سعر الشباك.
  final int windowRevenue;

  /// مبيعات توزيع اليوم الجديدة فقط = الكمية الموزعة × سعر التوزيع.
  final int distributionTotal;

  /// إجمالي المصروفات العامة (الثابتة + المتحركة). الشخصية للوكيل لا تدخل هنا.
  final int generalExpenses;

  /// «حساب البنكجي» = إيراد الشباك − المصروفات العامة.
  final int bankajiRequired;

  final int bankajiRemitted;

  /// «فرق البنكجي» = حساب البنكجي − المورَّد منه (صفر = لا تنبيه).
  final int bankajiDiff;

  /// المرحَّل من أمس على الوكيل.
  final int agentCarryIn;

  /// مصروفات الوكيل الشخصية في اليوم: تُنقص المطلوب منه (قرار المستخدم
  /// 2026-12-01)، وتتجمع شهرياً للخصم من راتبه آخر الشهر. لا تدخل حساب البنكجي.
  final int agentPersonalExpenses;

  /// المطلوب الكلي من الوكيل = حساب البنكجي + مبيعات التوزيع + المرحَّل من أمس
  /// − مصروفاته الشخصية.
  final int agentRequired;

  final int agentRemitted;

  /// المتبقي على الوكيل، يُرحَّل لحساب الغد = المطلوب الكلي − توريدة اليوم.
  final int agentCarryOut;

  bool get hasBankajiDiff => bankajiDiff != 0;
}

/// حساب الشباك (§4.2): ما يبقى من عيش اليوم بعد الموزَّع للخارج، وإيراده.
class WindowAccount {
  const WindowAccount({
    required this.totalLoaves,
    required this.distributedLoaves,
    required this.windowLoaves,
    required this.windowRevenue,
  });

  /// المجموع الكلي للعيش (من القطعيات).
  final int totalLoaves;

  /// الموزَّع للخارج (مجموع كميات الموزعين).
  final int distributedLoaves;

  /// عيش الشباك = المجموع الكلي − الموزَّع للخارج.
  final int windowLoaves;

  /// إيراد الشباك = عيش الشباك × سعر الشباك.
  final int windowRevenue;
}

WindowAccount computeWindowAccount({
  required int totalLoaves,
  required int distributedLoaves,
  required int windowPrice,
}) {
  final windowLoaves = totalLoaves - distributedLoaves;
  return WindowAccount(
    totalLoaves: totalLoaves,
    distributedLoaves: distributedLoaves,
    windowLoaves: windowLoaves,
    windowRevenue: windowLoaves * windowPrice,
  );
}

/// عدد العجانين في العجنة الواحدة. العمال أربعة: عجانان وفران وطاولجي.
const int kneadersPerBatch = 2;

/// أجر عمال العجنة الواحدة: عجانان (لكل عجان [kneaderRate]) + فران + طاولجي.
int workersPayPerBatch({
  required int kneaderRate,
  required int bakerRate,
  required int tawaljiRate,
}) =>
    kneadersPerBatch * kneaderRate + bakerRate + tawaljiRate;

/// حساب العمال في اليوم: عدد العجنات × أجر عمال العجنة الواحدة. يُعدّ بنداً ثابتاً
/// في مصروفات اليوم فيدخل في مصروفات البنكجي.
int computeWorkersPay({
  required int batches,
  required int kneaderRate,
  required int bakerRate,
  required int tawaljiRate,
}) =>
    batches *
    workersPayPerBatch(
      kneaderRate: kneaderRate,
      bakerRate: bakerRate,
      tawaljiRate: tawaljiRate,
    );

/// مجموع مصروفات اليوم: العامة (الثابتة والمتحركة) تُخصم من إيراد الشباك (حساب
/// البنكجي)، أما مصروفات الوكيل الشخصية [personal] فلا تدخل فيها لأنها تُخصم من
/// راتبه آخر الشهر، وتُعرض منفصلة. [fixed] يشمل [workers] (حساب العمال).
class ExpenseTotals {
  const ExpenseTotals({
    required this.fixed,
    required this.variable,
    this.personal = 0,
    this.workers = 0,
  });

  /// إجمالي الثابتة، ومنها حساب العمال [workers].
  final int fixed;
  final int variable;
  final int personal;

  /// حساب العمال (داخل [fixed]).
  final int workers;

  /// إجمالي مصروفات البنكجي (المخصوم من إيراد الشباك). لا يشمل [personal].
  int get general => fixed + variable;
}

ExpenseTotals summarizeExpenses({
  required List<int> fixed,
  required List<int> variable,
  List<int> personal = const <int>[],
  int workersPay = 0,
}) {
  int sum(List<int> values) => values.fold<int>(0, (total, value) => total + value);
  return ExpenseTotals(
    fixed: sum(fixed) + workersPay,
    variable: sum(variable),
    personal: sum(personal),
    workers: workersPay,
  );
}

/// حساب البنكجي (§4.2): ما على البنكجي توريده من وردية اليوم، وفرقه عن المورَّد.
class BankajiAccount {
  const BankajiAccount({
    required this.windowRevenue,
    required this.generalExpenses,
    required this.required,
    required this.remitted,
    required this.diff,
  });

  /// إيراد الشباك.
  final int windowRevenue;

  /// المصروفات العامة (الثابتة والمتحركة). الشخصية لا تدخل هنا.
  final int generalExpenses;

  /// «حساب البنكجي» = إيراد الشباك − المصروفات العامة = المطلوب توريده.
  final int required;

  /// المورَّد فعلاً (0 إن لم تُسجَّل توريدة).
  final int remitted;

  /// «فرق البنكجي» = حساب البنكجي − المورَّد (صفر = لا تنبيه).
  final int diff;

  bool get hasDiff => diff != 0;
}

BankajiAccount computeBankajiAccount({
  required int windowRevenue,
  required int generalExpenses,
  int remitted = 0,
}) {
  final required = windowRevenue - generalExpenses;
  return BankajiAccount(
    windowRevenue: windowRevenue,
    generalExpenses: generalExpenses,
    required: required,
    remitted: remitted,
    diff: required - remitted,
  );
}

/// دين الموزعين المتبقي لا يُجمع هنا مرة ثانية: هو محسوب مسبقاً ضمن رصيد الوكيل
/// المرحَّل (§5)، ويُعرض في جدول الموزعين للمتابعة فقط.
DayAccount computeDayAccount({
  required int totalLoaves,
  required int distributedLoaves,
  required int windowPrice,
  required int distributionPrice,
  required int generalExpenses,
  required int bankajiRemitted,
  required int agentCarryIn,
  required int agentRemitted,
  int agentPersonalExpenses = 0,
}) {
  final window = computeWindowAccount(
    totalLoaves: totalLoaves,
    distributedLoaves: distributedLoaves,
    windowPrice: windowPrice,
  );
  final windowLoaves = window.windowLoaves;
  final windowRevenue = window.windowRevenue;
  final distributionTotal = distributedLoaves * distributionPrice;
  final bankaji = computeBankajiAccount(
    windowRevenue: windowRevenue,
    generalExpenses: generalExpenses,
    remitted: bankajiRemitted,
  );
  final bankajiRequired = bankaji.required;
  final agentRequired =
      bankajiRequired + distributionTotal + agentCarryIn - agentPersonalExpenses;
  return DayAccount(
    windowLoaves: windowLoaves,
    windowRevenue: windowRevenue,
    distributionTotal: distributionTotal,
    generalExpenses: generalExpenses,
    bankajiRequired: bankajiRequired,
    bankajiRemitted: bankajiRemitted,
    bankajiDiff: bankaji.diff,
    agentCarryIn: agentCarryIn,
    agentPersonalExpenses: agentPersonalExpenses,
    agentRequired: agentRequired,
    agentRemitted: agentRemitted,
    agentCarryOut: agentRequired - agentRemitted,
  );
}

/// عجنة بحجم ثابت وعدد مرات (§4.4): الحجم 50 أو 37.5 كجم، وعجنة 25 كجم اختيارية.
class BatchLine {
  const BatchLine({required this.sizeKg, required this.count});

  final double sizeKg;
  final int count;
}

/// الدقيق المعجون (كجم) = Σ (حجم العجنة × عددها).
double kneadedFlourKg(Iterable<BatchLine> batches) {
  var total = 0.0;
  for (final batch in batches) {
    total += batch.sizeKg * batch.count;
  }
  return total;
}

double kgToSacks(double kg, double sackSizeKg) => kg / sackSizeKg;

/// المتبقي = الموجود أول اليوم + الوارد − الصادر (خارج المخبز) − المستهلك/المعجون.
double stockClosing({
  required double opening,
  required double incoming,
  required double outgoing,
  required double used,
}) {
  return opening + incoming - outgoing - used;
}

/// الخميرة (بالباكو) في العجنة الواحدة: باكو كامل، أو إلا ربع (ثلاثة أرباع باكو).
/// يختارها الوكيل في الإعدادات، وتُحسب منها الخميرة المستخدمة تلقائياً.
const double yeastFullPack = 1;
const double yeastThreeQuartersPack = 0.75;

/// الخميرة لكل عجنة: المحفوظ في الإعدادات إن كان 1 أو 0.75، وإلا فتتبع حجم العجنة
/// (عجين إلا ربع 37.5 كجم ← إلا ربع، وغيره ← كامل).
double yeastPerBatchOf({double? stored, double? batchKg}) {
  if (stored != null && (stored == yeastFullPack || stored == yeastThreeQuartersPack)) {
    return stored;
  }
  return batchKg == 37.5 ? yeastThreeQuartersPack : yeastFullPack;
}

/// عدد العجنات الكلي في اليوم (كل الأحجام).
int totalBatchCount(Iterable<BatchLine> batches) {
  var total = 0;
  for (final batch in batches) {
    total += batch.count;
  }
  return total;
}

/// الخميرة المستخدمة (باكو) = عدد العجنات × الخميرة لكل عجنة.
double yeastUsedPacks({required int batches, required double perBatch}) {
  return batches * perBatch;
}

/// عجز الخميرة (باكو): كم نقص المتبقي الفعلي (الذي عدّه الوكيل) عن المحسوب.
/// صفر إن لم ينقص. مقرَّب لخانتين فلا يظهر كسر عائم.
double yeastShortfall({required double expectedClosing, required double counted}) {
  final diff = ((expectedClosing - counted) * 100).round() / 100;
  return diff > 0 ? diff : 0;
}

/// أرقام يوم مقفل تدخل في حساب الشهر: العيش الكلي ولقطة الحساب المحفوظة.
class DayFigures {
  const DayFigures({required this.totalLoaves, required this.account});

  final int totalLoaves;
  final DayAccount account;
}

/// حساب الشهر: مجاميع لقطات الأيام **المقفلة** في الشهر (طلب المستخدم: الحساب
/// الشهري يُبنى من الحسابات اليومية بعد التوريدات).
///
/// الأيام المفتوحة لا تدخل فيه. أما رصيد الوكيل فيمتد عبر الأيام: يبدأ بالمرحَّل من
/// قبل أول يوم مقفل في الشهر، وينتهي بالمرحَّل من آخر يوم مقفل.
class MonthAccount {
  const MonthAccount({
    required this.days,
    required this.totalLoaves,
    required this.windowRevenue,
    required this.distributionTotal,
    required this.generalExpenses,
    required this.bankajiRequired,
    required this.bankajiRemitted,
    required this.bankajiDiff,
    required this.agentPersonalExpenses,
    required this.agentRemitted,
    required this.agentOpeningCarry,
    required this.agentCarryOut,
  });

  /// عدد الأيام المقفلة.
  final int days;

  final int totalLoaves;
  final int windowRevenue;
  final int distributionTotal;
  final int generalExpenses;

  /// مجموع «حساب البنكجي» اليومي = إيراد الشباك − المصروفات العامة للشهر.
  final int bankajiRequired;

  final int bankajiRemitted;

  /// مجموع فروق البنكجي اليومية = المطلوب − المورَّد (صفر = لا تنبيه).
  final int bankajiDiff;

  /// مصروفات الوكيل الشخصية في الشهر: تُخصم من راتبه آخر الشهر.
  final int agentPersonalExpenses;

  final int agentRemitted;

  /// المرحَّل على الوكيل قبل أول يوم مقفل في الشهر.
  final int agentOpeningCarry;

  /// المتبقي على الوكيل بعد آخر يوم مقفل (سالب = زاد ما ورَّده).
  final int agentCarryOut;

  /// مستحق الشهر على الوكيل قبل توريداته = المرحَّل الافتتاحي + حساب البنكجي
  /// + مبيعات التوزيع − مصروفاته الشخصية. وبعد توريداته يبقى [agentCarryOut].
  int get agentDue =>
      agentOpeningCarry + bankajiRequired + distributionTotal - agentPersonalExpenses;

  bool get hasBankajiDiff => bankajiDiff != 0;
}

/// يجمع الأيام المقفلة لشهر واحد. [days] مرتبة بالتاريخ تصاعدياً: أولها يعطي
/// المرحَّل الافتتاحي وآخرها المرحَّل الختامي.
MonthAccount summarizeMonth(List<DayFigures> days) {
  var totalLoaves = 0;
  var windowRevenue = 0;
  var distributionTotal = 0;
  var generalExpenses = 0;
  var bankajiRequired = 0;
  var bankajiRemitted = 0;
  var bankajiDiff = 0;
  var personal = 0;
  var agentRemitted = 0;
  for (final day in days) {
    final account = day.account;
    totalLoaves += day.totalLoaves;
    windowRevenue += account.windowRevenue;
    distributionTotal += account.distributionTotal;
    generalExpenses += account.generalExpenses;
    bankajiRequired += account.bankajiRequired;
    bankajiRemitted += account.bankajiRemitted;
    bankajiDiff += account.bankajiDiff;
    personal += account.agentPersonalExpenses;
    agentRemitted += account.agentRemitted;
  }
  return MonthAccount(
    days: days.length,
    totalLoaves: totalLoaves,
    windowRevenue: windowRevenue,
    distributionTotal: distributionTotal,
    generalExpenses: generalExpenses,
    bankajiRequired: bankajiRequired,
    bankajiRemitted: bankajiRemitted,
    bankajiDiff: bankajiDiff,
    agentPersonalExpenses: personal,
    agentRemitted: agentRemitted,
    agentOpeningCarry: days.isEmpty ? 0 : days.first.account.agentCarryIn,
    agentCarryOut: days.isEmpty ? 0 : days.last.account.agentCarryOut,
  );
}
