import 'package:flutter/foundation.dart';

import '../../core/accounting.dart';
import '../../data/history_repository.dart';
import '../../data/util.dart';

/// رسالة نجاح تسجيل طلب التعديل.
const String editRequestSavedMessage =
    'سُجّل الطلب معلّقاً. لا يُفتح اليوم إلا بموافقة صاحب المخبز والوكيل معاً.';

/// حالة «الأيام السابقة»: الأيام المقفلة في شهر (للمراجعة فقط) وحساب الشهر
/// وطلبات تعديل الأيام المقفلة.
///
/// المعادلات من `lib/core/accounting.dart` (`summarizeMonth`) فقط. المتحكم يقرأ
/// اللقطات المحفوظة ولا يعدّل يوماً مقفلاً. التنقل بين الأشهر التي فيها أيام مقفلة
/// (والشهر الحالي دائماً). العمليات تُنفَّذ بالترتيب، وأخطاؤها تُحفظ في [error].
class HistoryController extends ChangeNotifier {
  HistoryController({
    required HistoryRepository history,
    DateTime Function()? clock,
  })  : _history = history,
        _clock = clock ?? DateTime.now;

  final HistoryRepository _history;
  final DateTime Function() _clock;

  Future<void> _pending = Future<void>.value();
  bool _disposed = false;
  bool _loaded = false;

  /// جارٍ التحميل (أول مرة أو عند تغيير الشهر).
  bool loading = true;

  /// فشل التحميل نفسه (يُعرض معه زر إعادة المحاولة).
  bool loadFailed = false;

  /// رسالة آخر خطأ، أو null.
  String? error;

  /// رسالة نجاح عابرة (تسجيل الطلب)، أو null.
  String? notice;

  /// الأشهر المتاحة `YYYY-MM` من الأحدث إلى الأقدم (فيها الشهر الحالي دائماً).
  List<String> months = const <String>[];

  /// الشهر المعروض `YYYY-MM` (فارغ قبل أول تحميل).
  String month = '';

  /// الأيام المقفلة في الشهر، الأحدث أولاً.
  List<ClosedDay> days = const <ClosedDay>[];

  /// حساب الشهر من الأيام المقفلة (null قبل التحميل).
  MonthAccount? monthAccount;

  /// طلبات التعديل، الأحدث أولاً.
  List<EditRequestRow> requests = const <EditRequestRow>[];

  String get _currentMonth => formatDate(_clock()).substring(0, 7);

  int get _index => months.indexOf(month);

  /// الشهر الأقدم التالي (أقدم منه شهر فيه أيام مقفلة).
  bool get canGoPrevious => _index >= 0 && _index < months.length - 1;

  /// الشهر الأحدث التالي.
  bool get canGoNext => _index > 0;

  /// يحمّل أول مرة فقط (الشهر الحالي)، وبعدها يحدّث بصمت.
  Future<void> ensureLoaded() {
    return _loaded ? refresh() : load();
  }

  /// يحمّل [targetMonth] (الافتراضي: المعروض، وأول مرة الشهر الحالي) مع شاشة تحميل.
  Future<void> load([String? targetMonth]) {
    return _enqueue(() async {
      loading = true;
      loadFailed = false;
      error = null;
      _notify();
      try {
        await _read(targetMonth ?? (month.isEmpty ? _currentMonth : month));
        _loaded = true;
      } on Object catch (e) {
        loadFailed = true;
        error = 'تعذر تحميل الأيام السابقة: $e';
      }
      loading = false;
      _notify();
    });
  }

  /// يعيد القراءة بصمت (بلا شاشة تحميل): عند فتح التبويب وبعد تسجيل طلب.
  Future<void> refresh() {
    return _enqueue(() async {
      if (!_loaded) {
        return;
      }
      try {
        await _read(month);
      } on Object catch (e) {
        error = 'تعذر تحديث الأيام السابقة: $e';
      }
      _notify();
    });
  }

  Future<void> goToPrevious() async {
    if (canGoPrevious) {
      await load(months[_index + 1]);
    }
  }

  Future<void> goToNext() async {
    if (canGoNext) {
      await load(months[_index - 1]);
    }
  }

  /// يسجّل طلب تعديل [dayId] بحالة «معلّق». يرجع رسالة الخطأ، أو null عند النجاح.
  Future<String?> requestEdit({required String dayId, required String reason}) async {
    String? failure;
    await _enqueue(() async {
      error = null;
      notice = null;
      try {
        await _history.requestEdit(dayId: dayId, reason: reason);
        notice = editRequestSavedMessage;
        await _read(month);
      } on ArgumentError catch (e) {
        failure = '${e.message}';
      } on StateError catch (e) {
        failure = e.message;
      } on Object catch (e) {
        failure = 'تعذر تسجيل الطلب: $e';
      }
      _notify();
    });
    return failure;
  }

  void dismissError() {
    if (error != null) {
      error = null;
      _notify();
    }
  }

  void dismissNotice() {
    if (notice != null) {
      notice = null;
      _notify();
    }
  }

  Future<void> _read(String target) async {
    final available = await _history.months();
    final merged = <String>{...available, _currentMonth}.toList()
      ..sort((a, b) => b.compareTo(a));
    months = merged;
    month = merged.contains(target) ? target : _currentMonth;
    final closed = await _history.closedDays(month);
    days = closed;
    // الأقدم أولاً: أول يوم يعطي المرحَّل الافتتاحي وآخرها الختامي.
    monthAccount = summarizeMonth([
      for (final day in closed.reversed) day.figures,
    ]);
    requests = await _history.requests();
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
