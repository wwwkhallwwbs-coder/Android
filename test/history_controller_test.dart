import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/features/history/history_controller.dart';

import 'support/fakes.dart';

void main() {
  late FakeHistory repo;
  late HistoryController controller;

  HistoryController build() => HistoryController(
        history: repo,
        clock: () => DateTime(2026, 11, 24, 9),
      );

  setUp(() {
    repo = FakeHistory();
    controller = build();
  });

  tearDown(() => controller.dispose());

  group('التحميل', () {
    test('الشهر الحالي دائماً ضمن الأشهر، ولو بلا أيام مقفلة', () async {
      repo.seedClosed('2026-10-30');

      await controller.load();

      expect(controller.loading, isFalse);
      expect(controller.loadFailed, isFalse);
      expect(controller.months, ['2026-11', '2026-10']);
      expect(controller.month, '2026-11');
      expect(controller.days, isEmpty);
      expect(controller.monthAccount!.days, 0);
      expect(controller.canGoPrevious, isTrue);
      expect(controller.canGoNext, isFalse);
    });

    test('الأيام الأحدث أولاً وحساب الشهر من أرقام اللقطات', () async {
      repo
        ..seedClosed('2026-11-18')
        ..seedClosed('2026-11-19', total: 9210, expenses: 250000, bankajiRemitted: 598000)
        ..seedClosed('2026-10-30');

      await controller.load();

      expect(controller.days.map((d) => d.date), ['2026-11-19', '2026-11-18']);
      final month = controller.monthAccount!;
      expect(month.days, 2);
      expect(month.totalLoaves, 9040 + 9210);
      // (9210 − 730) × 100 − 250,000 = 598,000
      expect(month.bankajiRequired, 586000 + 598000);
      expect(month.hasBankajiDiff, isFalse);
      // اليوم الأول (الأقدم) يعطي الافتتاحي، والأخير (الأحدث) الختامي.
      expect(month.agentOpeningCarry, controller.days.last.account.agentCarryIn);
      expect(month.agentCarryOut, controller.days.first.account.agentCarryOut);
    });

    test('فشل التحميل يظهر مع إمكان إعادة المحاولة', () async {
      repo.failReadsWith = Exception('عطل');

      await controller.load();

      expect(controller.loadFailed, isTrue);
      expect(controller.loading, isFalse);
      expect(controller.error, contains('تعذر تحميل الأيام السابقة'));

      repo.failReadsWith = null;
      repo.seedClosed('2026-11-18');
      await controller.load();

      expect(controller.loadFailed, isFalse);
      expect(controller.error, isNull);
      expect(controller.days.length, 1);
    });
  });

  group('التنقل بين الأشهر', () {
    test('السابق والتالي بين الأشهر التي فيها أيام فقط', () async {
      repo
        ..seedClosed('2026-09-12')
        ..seedClosed('2026-11-18');

      await controller.load();
      expect(controller.month, '2026-11');
      expect(controller.canGoNext, isFalse);

      await controller.goToPrevious();
      // لا شهر أكتوبر: يقفز إلى سبتمبر مباشرة.
      expect(controller.month, '2026-09');
      expect(controller.days.map((d) => d.date), ['2026-09-12']);
      expect(controller.canGoPrevious, isFalse);
      expect(controller.canGoNext, isTrue);

      await controller.goToPrevious();
      expect(controller.month, '2026-09');

      await controller.goToNext();
      expect(controller.month, '2026-11');
      await controller.goToNext();
      expect(controller.month, '2026-11');
    });

    test('شهر غير معروف يرجع إلى الشهر الحالي', () async {
      repo.seedClosed('2026-10-30');

      await controller.load('2025-01');

      expect(controller.month, '2026-11');
    });
  });

  group('التحديث', () {
    test('ensureLoaded: أول مرة تحميل، وبعدها تحديث صامت يلتقط الجديد', () async {
      repo.seedClosed('2026-11-18');
      var loadingSeen = false;
      controller.addListener(() {
        if (controller.loading) {
          loadingSeen = true;
        }
      });

      await controller.ensureLoaded();
      expect(controller.days.length, 1);
      expect(loadingSeen, isTrue);

      loadingSeen = false;
      repo.seedClosed('2026-11-19');
      await controller.ensureLoaded();

      expect(controller.days.length, 2);
      expect(loadingSeen, isFalse);
    });

    test('refresh قبل أول تحميل لا يفعل شيئاً', () async {
      await controller.refresh();

      expect(repo.closedDaysCalls, 0);
      expect(controller.month, '');
    });
  });

  group('طلب تعديل يوم مقفل', () {
    test('ينجح: رسالة معلّق وطلب في القائمة، ويرجع null', () async {
      final day = repo.seedClosed('2026-11-18');
      await controller.load();

      final failure = await controller.requestEdit(dayId: day.dayId, reason: ' خطأ في التوزيع ');

      expect(failure, isNull);
      expect(controller.notice, editRequestSavedMessage);
      expect(controller.requests.length, 1);
      expect(controller.requests.first.reason, 'خطأ في التوزيع');
      expect(repo.lastRequest!.dayId, day.dayId);

      controller.dismissNotice();
      expect(controller.notice, isNull);
    });

    test('يرجع رسالة الخطأ: سبب فارغ، يوم غير موجود، طلب مكرر', () async {
      final day = repo.seedClosed('2026-11-18');
      await controller.load();

      expect(await controller.requestEdit(dayId: day.dayId, reason: '  '), 'اكتب سبب التعديل');
      expect(await controller.requestEdit(dayId: 'مجهول', reason: 'سبب'), 'اليوم غير موجود');
      expect(controller.notice, isNull);

      expect(await controller.requestEdit(dayId: day.dayId, reason: 'أول'), isNull);
      expect(
        await controller.requestEdit(dayId: day.dayId, reason: 'ثانٍ'),
        'يوجد طلب معلّق لهذا اليوم',
      );
      expect(controller.requests.length, 1);
    });
  });

  test('إخفاء الخطأ', () async {
    repo.failReadsWith = Exception('عطل');
    await controller.load();
    expect(controller.error, isNotNull);

    controller.dismissError();

    expect(controller.error, isNull);
  });
}
