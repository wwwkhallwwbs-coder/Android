import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/device_repository.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:makhbazak/data/stock_repository.dart';
import 'package:makhbazak/features/production/production_controller.dart'
    show lockedDayMessage;
import 'package:makhbazak/features/stock/stock_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// متحكم المخزون على القاعدة الحقيقية (المخطط نفسه). «اليوم» 2026-11-24،
/// وبداية الوكيل 2026-11-23. أرقام التصميم: 40 + 20 − 2 − 10 = 48 شوال.
void main() {
  sqfliteFfiInit();

  late Database db;
  late DeviceInfo device;
  late DayRepository days;
  late SettingsRepository settings;
  late StockRepository stockRepo;
  late StockController controller;
  late String schemaSql;

  final DateTime today = DateTime(2026, 11, 24, 10);

  setUpAll(() {
    schemaSql = File('assets/db/schema.sql').readAsStringSync();
  });

  setUp(() async {
    db = await openAppDatabase(
      schemaSql: schemaSql,
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    device = await DeviceRepository(db).activateAsAgent(
      codeHash: 'a' * 64,
      bakeryName: 'مخبز التجربة',
      agentName: 'وكيل التجربة',
      startedAt: '2026-11-23',
    );
    settings = SettingsRepository(
      db,
      bakeryId: device.bakeryId!,
      deviceId: device.id,
    );
    days = DayRepository(
      db,
      bakeryId: device.bakeryId!,
      agentId: device.agentId!,
      deviceId: device.id,
    );
    stockRepo = StockRepository(
      db,
      bakeryId: device.bakeryId!,
      deviceId: device.id,
    );
    controller = StockController(
      days: days,
      stock: stockRepo,
      settings: settings,
      clock: () => today,
    );
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  Future<void> setPrices() async {
    await settings.set(SettingKeys.windowPrice, 100);
    await settings.set(SettingKeys.distributionPrice, 90);
  }

  Future<void> openToday() async {
    await setPrices();
    await controller.load();
    await controller.openDay();
  }

  /// العجنات تُسجَّل من شاشة الإنتاج: هنا نكتبها عبر المستودع ثم نحدّث الشاشة.
  Future<void> setBatches(double sizeKg, int count) async {
    final day = await days.find(controller.date);
    await stockRepo.setBatchCount(day!.id, sizeKg, count);
    await controller.refresh();
  }

  Future<void> lockToday() async {
    final day = await days.find('2026-11-24');
    await db.execute(
      "UPDATE days SET status = 'locked', locked_at = '2026-11-24T20:00:00Z' WHERE id = ?",
      [day!.id],
    );
    await controller.load();
  }

  group('التحميل وفتح اليوم', () {
    test('يوم غير مفتوح: لا مخزون، ثم يُفتح بصفوف صفرية', () async {
      await setPrices();
      await controller.load();
      expect(controller.date, '2026-11-24');
      expect(controller.day, isNull);
      expect(controller.hasStock, isFalse);

      await controller.openDay();

      expect(controller.day, isNotNull);
      expect(controller.hasStock, isTrue);
      expect(controller.flour!.opening, 0);
      expect(controller.sackKg, 50);
      expect(controller.carried, isEmpty);
      expect(controller.kneadedKg, 0);
    });

    test('بلا أسعار لا يُفتح اليوم ويُطلب إكمال الإعدادات', () async {
      await controller.load();
      await controller.openDay();

      expect(controller.needsSettings, isTrue);
      expect(controller.day, isNull);
    });
  });

  group('الدقيق بالشوال', () {
    test('أرقام التصميم: 40 + 20 − 2 − 10 = 48 شوال', () async {
      await openToday();
      await controller.setFlour(StockField.opening, 40);
      await controller.setFlour(StockField.incoming, 20);
      await controller.setFlour(StockField.outgoing, 2);
      // 10 عجنات تستهلك 10 باكو خميرة تلقائياً، فنكتب موجوداً يكفيها.
      await controller.setUnits(StockItem.yeast, StockField.opening, 12);
      await setBatches(50, 10);

      final flour = controller.flour!;
      expect(flour.opening, 2000);
      expect(flour.incoming, 1000);
      expect(flour.outgoing, 100);
      expect(flour.used, 500);
      expect(controller.sacksOf(controller.closingOf(flour)), 48);
      expect(controller.kneadedKg, 500);
      expect(controller.kneadedSacks, 10);
      expect(controller.hasNegativeClosing, isFalse);
      expect(controller.error, isNull);
    });

    test('كسر الشوال يُحفظ بالكجم: 0.5 شوال = 25 كجم', () async {
      await openToday();
      await controller.setFlour(StockField.incoming, 0.5);

      expect(controller.flour!.incoming, 25);
      expect(controller.sacksOf(controller.flour!.incoming), 0.5);
    });

    test('تغيير حجم الشوال إلى 25 يغيّر العرض فقط لا الكميات', () async {
      await openToday();
      await controller.setFlour(StockField.incoming, 20);
      await controller.setSackSize(25);

      expect(controller.sackKg, 25);
      expect(controller.flour!.incoming, 1000);
      expect(controller.sacksOf(controller.flour!.incoming), 40);
      expect(await settings.getDouble(SettingKeys.sackSizeKg), 25);

      await controller.setFlour(StockField.outgoing, 4);
      expect(controller.flour!.outgoing, 100);
    });

    test('المستخدم من الدقيق لا يُكتب يدوياً', () async {
      await openToday();
      await controller.setFlour(StockField.used, 5);

      expect(controller.error, contains('يُحسب من العجنات'));
      expect(controller.flour!.used, 0);
    });

    test('كمية سالبة تُرفض', () async {
      await openToday();
      await controller.setFlour(StockField.incoming, -1);

      expect(controller.error, isNotNull);
      expect(controller.flour!.incoming, 0);
    });

    test('متبقٍ سالب ينبّه', () async {
      await openToday();
      await setBatches(50, 3);

      expect(controller.hasNegativeClosing, isTrue);
    });
  });

  group('الدقيق المعجون (من شاشة الإنتاج)', () {
    test('عدد العجنات يحدّث المستخدم والمعجون كجم وشوالاً', () async {
      await openToday();
      await setBatches(50, 10);
      expect(controller.flour!.used, 500);
      expect(controller.kneadedKg, 500);
      expect(controller.kneadedSacks, 10);

      await setBatches(50, 0);
      expect(controller.flour!.used, 0);
      expect(controller.kneadedKg, 0);
    });

    test('عجنة 25 كجم تضيف نصف شوال إلى المعجون', () async {
      await openToday();
      await setBatches(50, 10);
      await setBatches(25, 1);

      expect(controller.kneadedKg, 525);
      expect(controller.kneadedSacks, 10.5);
      expect(controller.flour!.used, 525);
    });

    test('المعجون بشوال 25 كجم يُعرض بعدد الشوالات الصغيرة', () async {
      await openToday();
      await setBatches(50, 4);
      await controller.setSackSize(25);

      expect(controller.kneadedKg, 200);
      expect(controller.kneadedSacks, 8);
    });
  });

  group('الخميرة والغاز', () {
    test('خميرة: 12 − (4 عجنات × 0.75) = 9، وغاز: 6 − 1 = 5', () async {
      await settings.set(SettingKeys.yeastPerBatch, 0.75);
      await openToday();
      await controller.setUnits(StockItem.yeast, StockField.opening, 12);
      await setBatches(50, 4);
      await controller.setUnits(StockItem.gas, StockField.opening, 6);
      await controller.setUnits(StockItem.gas, StockField.used, 1);

      expect(controller.yeastPerBatch, 0.75);
      expect(controller.batchCount, 4);
      expect(controller.yeast!.used, 3);
      expect(controller.closingOf(controller.yeast!), 9);
      expect(controller.closingOf(controller.gas!), 5);
    });

    test('الخميرة المستخدمة لا تُكتب يدوياً: تُحسب من العجنات فقط', () async {
      await openToday();
      await controller.setUnits(StockItem.yeast, StockField.used, 3);

      expect(controller.error, isNotNull);
      expect(controller.yeast!.used, 0);
    });

    test('الخميرة لكل عجنة بلا إعداد تتبع حجم العجنة: 50 كامل، و37.5 إلا ربع', () async {
      await openToday();
      await setBatches(50, 4);
      expect(controller.yeastPerBatch, 1);
      expect(controller.yeast!.used, 4);

      await settings.set(SettingKeys.batchSizeKg, 37.5);
      await controller.refresh();
      expect(controller.yeastPerBatch, 0.75);
      expect(controller.yeast!.used, 3);
    });

    test('تغيير إعداد الخميرة يحدّث مستخدم اليوم المفتوح عند التحديث', () async {
      await settings.set(SettingKeys.yeastPerBatch, 1);
      await openToday();
      await setBatches(50, 6);
      expect(controller.yeast!.used, 6);

      await settings.set(SettingKeys.yeastPerBatch, 0.75);
      await controller.refresh();

      expect(controller.yeastPerBatch, 0.75);
      expect(controller.yeast!.used, 4.5);
    });

    test('المتبقي الفعلي أقل من المحسوب: عجز بالباكو، والصفر عدٌّ صحيح', () async {
      await settings.set(SettingKeys.yeastPerBatch, 0.75);
      await openToday();
      await controller.setUnits(StockItem.yeast, StockField.opening, 10);
      await setBatches(50, 6);
      // المحسوب: 10 − 4.5 = 5.5
      expect(controller.closingOf(controller.yeast!), 5.5);
      expect(controller.yeastCounted, isNull);
      expect(controller.yeastShortfallPacks, isNull);

      await controller.setYeastCounted(4);
      expect(controller.yeastCounted, 4);
      expect(controller.yeastShortfallPacks, 1.5);
      expect(controller.yeastSurplusPacks, 0);

      await controller.setYeastCounted(0);
      expect(controller.yeastCounted, 0);
      expect(controller.yeastShortfallPacks, 5.5);

      await controller.setYeastCounted(5.5);
      expect(controller.yeastShortfallPacks, 0);
      expect(controller.yeastSurplusPacks, 0);

      await controller.setYeastCounted(7);
      expect(controller.yeastShortfallPacks, 0);
      expect(controller.yeastSurplusPacks, 1.5);

      await controller.setYeastCounted(null);
      expect(controller.yeastCounted, isNull);
      expect(controller.yeastShortfallPacks, isNull);
    });

    test('المتبقي الفعلي السالب مرفوض', () async {
      await openToday();
      await controller.setYeastCounted(-1);

      expect(controller.error, isNotNull);
      expect(controller.yeastCounted, isNull);
    });

    test('الدقيق لا يُكتب من setUnits', () async {
      await openToday();
      await controller.setUnits(StockItem.flour, StockField.incoming, 5);

      expect(controller.error, isNotNull);
      expect(controller.flour!.incoming, 0);
    });
  });

  group('ترحيل المتبقي بين الأيام', () {
    Future<void> fillYesterday() async {
      await setPrices();
      await settings.set(SettingKeys.yeastPerBatch, 0.75);
      await controller.load();
      await controller.goToPrevious();
      await controller.openDay();
      await controller.setFlour(StockField.opening, 2);
      await controller.setFlour(StockField.incoming, 10);
      await setBatches(50, 4);
      await controller.setUnits(StockItem.yeast, StockField.opening, 12);
    }

    test('متبقي أمس يصير الموجود أول اليوم تلقائياً', () async {
      await fillYesterday();

      await controller.goToNext();
      await controller.openDay();

      expect(controller.date, '2026-11-24');
      expect(controller.sacksOf(controller.flour!.opening), 8);
      expect(controller.yeast!.opening, 9);
      expect(controller.carried, contains(StockItem.flour));
      expect(controller.carried, contains(StockItem.yeast));
      expect(controller.isOpeningAuto(StockItem.flour), isTrue);
    });

    test('الموجود المرحَّل لا يُكتب يدوياً', () async {
      await fillYesterday();
      await controller.goToNext();
      await controller.openDay();

      await controller.setFlour(StockField.opening, 99);
      expect(controller.error, contains('متبقي اليوم السابق'));
      expect(controller.sacksOf(controller.flour!.opening), 8);

      await controller.setUnits(StockItem.yeast, StockField.opening, 99);
      expect(controller.error, contains('متبقي اليوم السابق'));
      expect(controller.yeast!.opening, 9);
    });

    test('أول يوم: الموجود يُكتب يدوياً، والغاز غير المرحَّل أيضاً', () async {
      await fillYesterday();
      await controller.goToNext();
      await controller.openDay();

      expect(controller.isOpeningAuto(StockItem.gas), isFalse);
      await controller.setUnits(StockItem.gas, StockField.opening, 5);
      expect(controller.error, isNull);
      expect(controller.gas!.opening, 5);
    });

    test('المتبقي الفعلي للخميرة هو الذي ينتقل لليوم التالي، وبلا عدٍّ ينتقل المحسوب', () async {
      await fillYesterday();
      // أمس: 12 − (4 × 0.75) = 9 محسوباً. لا عدّ بعد: ينتقل 9.
      await controller.goToNext();
      await controller.openDay();
      expect(controller.yeast!.opening, 9);

      // عدّ الوكيل أمس 8 باكو: ينتقل 8 بدل المحسوب 9.
      await controller.goToPrevious();
      await controller.setYeastCounted(8);
      expect(controller.yeastShortfallPacks, 1);
      await controller.goToNext();
      expect(controller.yeast!.opening, 8);

      // مسح العدّ يعيد المحسوب.
      await controller.goToPrevious();
      await controller.setYeastCounted(null);
      await controller.goToNext();
      expect(controller.yeast!.opening, 9);
    });

    test('تعديل أمس بعد فتح اليوم ينعكس على موجود اليوم عند التحديث', () async {
      await fillYesterday();
      await controller.goToNext();
      await controller.openDay();
      expect(controller.sacksOf(controller.flour!.opening), 8);

      final yesterday = await days.find('2026-11-23');
      await stockRepo.setField(
          yesterday!.id, StockItem.flour, StockField.outgoing, 100);
      await controller.refresh();

      expect(controller.sacksOf(controller.flour!.opening), 6);
    });
  });

  group('اليوم المقفل', () {
    test('للقراءة فقط: كل كتابة ترجع رسالة القفل', () async {
      await openToday();
      await controller.setFlour(StockField.incoming, 5);
      await lockToday();
      expect(controller.isLocked, isTrue);

      await controller.setFlour(StockField.incoming, 9);
      expect(controller.error, lockedDayMessage);
      await controller.setUnits(StockItem.yeast, StockField.incoming, 4);
      expect(controller.error, lockedDayMessage);
      await controller.setYeastCounted(3);
      expect(controller.error, lockedDayMessage);
      expect(controller.flour!.incoming, 250);
      expect(controller.yeast!.incoming, 0);
      expect(controller.yeastCounted, isNull);
    });

    test('حجم الشوال وحدة عرض: يتغير حتى في اليوم المقفل', () async {
      await openToday();
      await lockToday();
      await controller.setSackSize(25);

      expect(controller.error, isNull);
      expect(controller.sackKg, 25);
    });
  });

  group('التنقل والتحديث الصامت', () {
    test('لا يتجاوز اليوم ولا بداية الوكيل', () async {
      await setPrices();
      await controller.load();
      expect(controller.canGoNext, isFalse);
      expect(controller.canGoPrevious, isTrue);

      await controller.goToPrevious();
      expect(controller.date, '2026-11-23');
      expect(controller.canGoPrevious, isFalse);
      await controller.goToPrevious();
      expect(controller.date, '2026-11-23');
    });

    test('refresh يقرأ تغيير قسم آخر بلا شاشة تحميل', () async {
      await openToday();
      expect(controller.flour!.used, 0);

      final day = await days.find('2026-11-24');
      await stockRepo.setBatchCount(day!.id, 50, 2);
      final loadingStates = <bool>[];
      controller.addListener(() => loadingStates.add(controller.loading));
      await controller.refresh();

      expect(controller.flour!.used, 100);
      expect(loadingStates, isNotEmpty);
      expect(loadingStates.every((loading) => !loading), isTrue);
    });
  });
}
