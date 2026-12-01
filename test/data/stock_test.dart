import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/accounting.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/device_repository.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:makhbazak/data/stock_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late DayRepository days;
  late StockRepository stock;
  late String schemaSql;

  setUpAll(() {
    schemaSql = File('assets/db/schema.sql').readAsStringSync();
  });

  setUp(() async {
    db = await openAppDatabase(
      schemaSql: schemaSql,
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final device = await DeviceRepository(db).activateAsAgent(
      codeHash: 'a' * 64,
      bakeryName: 'مخبز التجربة',
      agentName: 'وكيل التجربة',
      startedAt: '2026-01-01',
    );
    final settings = SettingsRepository(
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
    stock = StockRepository(
      db,
      bakeryId: device.bakeryId!,
      deviceId: device.id,
    );
    await settings.set(SettingKeys.windowPrice, 100);
    await settings.set(SettingKeys.distributionPrice, 90);
  });

  tearDown(() async {
    await db.close();
  });

  Future<DayRecord> openDay(String date) => days.getOrCreate(date);

  Future<void> lock(String dayId) async {
    await db.rawUpdate(
      "UPDATE days SET status = 'locked', locked_at = '2026-11-21T20:00:00Z' WHERE id = ?",
      [dayId],
    );
  }

  StockLine lineOf(List<StockLine> lines, StockItem item) =>
      lines.firstWhere((line) => line.item == item);

  double closingOf(StockLine line) => stockClosing(
        opening: line.opening,
        incoming: line.incoming,
        outgoing: line.outgoing,
        used: line.used,
      );

  group('صفوف اليوم', () {
    test('أول يوم: ثلاثة صفوف بالترتيب وكلها أصفار', () async {
      final day = await openDay('2026-11-20');
      expect(await stock.lines(day.id), isEmpty);

      await stock.ensureDay(day);
      final lines = await stock.lines(day.id);

      expect(lines.map((l) => l.item).toList(), [
        StockItem.flour,
        StockItem.yeast,
        StockItem.gas,
      ]);
      expect(
        lines.every(
          (l) => l.opening == 0 && l.incoming == 0 && l.outgoing == 0 && l.used == 0,
        ),
        isTrue,
      );
    });

    test('الاستدعاء المتكرر لا يكرر الصفوف ولا يمسح القيم', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.setField(day.id, StockItem.flour, StockField.incoming, 1000);
      await stock.ensureDay(day);

      expect((await db.query('stock_daily')).length, 3);
      expect(lineOf(await stock.lines(day.id), StockItem.flour).incoming, 1000);
    });

    test('كتابة الخانات بكسور، ورفض السالب', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.setField(day.id, StockItem.gas, StockField.opening, 6);
      await stock.setField(day.id, StockItem.gas, StockField.used, 0.5);
      await stock.setField(day.id, StockItem.yeast, StockField.incoming, 2.25);

      final lines = await stock.lines(day.id);
      expect(lineOf(lines, StockItem.gas).opening, 6);
      expect(lineOf(lines, StockItem.gas).used, 0.5);
      expect(closingOf(lineOf(lines, StockItem.gas)), 5.5);
      expect(lineOf(lines, StockItem.yeast).incoming, 2.25);

      await expectLater(
        stock.setField(day.id, StockItem.gas, StockField.used, -1),
        throwsArgumentError,
      );
    });

    test('الكتابة قبل إنشاء الصفوف تنشئ الصف عند الحاجة', () async {
      final day = await openDay('2026-11-20');
      await stock.setField(day.id, StockItem.yeast, StockField.opening, 12);

      final lines = await stock.lines(day.id);
      expect(lines.single.item, StockItem.yeast);
      expect(lines.single.opening, 12);
    });
  });

  group('الموجود أول اليوم يُنقل من المتبقي', () {
    test('أرقام التصميم: دقيق 2,400 كجم وخميرة 9 وغاز 5', () async {
      final d1 = await openDay('2026-11-19');
      await stock.ensureDay(d1);
      await stock.setField(d1.id, StockItem.flour, StockField.opening, 2000);
      await stock.setField(d1.id, StockItem.flour, StockField.incoming, 1000);
      await stock.setField(d1.id, StockItem.flour, StockField.outgoing, 100);
      await stock.setBatchCount(d1.id, 50, 10);
      await stock.setField(d1.id, StockItem.yeast, StockField.opening, 12);
      await stock.setField(d1.id, StockItem.yeast, StockField.used, 3);
      await stock.setField(d1.id, StockItem.gas, StockField.opening, 6);
      await stock.setField(d1.id, StockItem.gas, StockField.used, 1);

      final first = await stock.lines(d1.id);
      expect(closingOf(lineOf(first, StockItem.flour)), 2400);
      expect(closingOf(lineOf(first, StockItem.yeast)), 9);
      expect(closingOf(lineOf(first, StockItem.gas)), 5);

      final d2 = await openDay('2026-11-20');
      await stock.ensureDay(d2);
      final second = await stock.lines(d2.id);
      expect(lineOf(second, StockItem.flour).opening, 2400);
      expect(lineOf(second, StockItem.yeast).opening, 9);
      expect(lineOf(second, StockItem.gas).opening, 5);
      expect(lineOf(second, StockItem.flour).incoming, 0);
      expect(lineOf(second, StockItem.flour).used, 0);
    });

    test('يوم بلا مخزون في الوسط: يؤخذ من آخر يوم سابق له مخزون', () async {
      final d1 = await openDay('2026-11-10');
      await stock.ensureDay(d1);
      await stock.setField(d1.id, StockItem.yeast, StockField.opening, 8);
      await openDay('2026-11-11');
      final d3 = await openDay('2026-11-12');

      await stock.ensureDay(d3);
      expect(lineOf(await stock.lines(d3.id), StockItem.yeast).opening, 8);
    });

    test('الموجود أول اليوم يتبع أمس تلقائياً: تعديل أمس يغيّر اليوم', () async {
      final d1 = await openDay('2026-11-19');
      await stock.ensureDay(d1);
      await stock.setField(d1.id, StockItem.flour, StockField.incoming, 1000);
      final d2 = await openDay('2026-11-20');
      final carried = await stock.ensureDay(d2);
      expect(carried, {StockItem.flour});
      expect(lineOf(await stock.lines(d2.id), StockItem.flour).opening, 1000);

      await stock.setField(d1.id, StockItem.flour, StockField.incoming, 1500);
      await stock.ensureDay(d2);

      expect(lineOf(await stock.lines(d2.id), StockItem.flour).opening, 1500);
    });

    test('أمس بلا حركة لا يفرض صفراً: الموجود يُكتب يدوياً ويبقى', () async {
      final d1 = await openDay('2026-11-19');
      await stock.ensureDay(d1);
      final d2 = await openDay('2026-11-20');
      expect(await stock.ensureDay(d2), isEmpty);

      await stock.setField(d2.id, StockItem.flour, StockField.opening, 2000);
      expect(await stock.ensureDay(d2), isEmpty);

      expect(lineOf(await stock.lines(d2.id), StockItem.flour).opening, 2000);
    });

    test('يوم أقدم من الموجودين لا يرث من المتأخر عنه', () async {
      final later = await openDay('2026-11-20');
      await stock.ensureDay(later);
      await stock.setField(later.id, StockItem.gas, StockField.opening, 7);

      final earlier = await openDay('2026-11-10');
      await stock.ensureDay(earlier);
      expect(lineOf(await stock.lines(earlier.id), StockItem.gas).opening, 0);
    });
  });

  group('العجنات', () {
    test('العدد يُحفظ ويُحسب الدقيق المستخدم: 10 × 50 = 500 كجم', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.setBatchCount(day.id, 50, 10);

      final batches = await stock.batches(day.id);
      expect(batches.single.sizeKg, 50);
      expect(batches.single.count, 10);
      expect(kneadedFlourKg(batches), 500);
      expect(lineOf(await stock.lines(day.id), StockItem.flour).used, 500);
    });

    test('عجنة 25 كجم اختيارية تضاف إلى المجموع وتُلغى بالصفر', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.setBatchCount(day.id, 37.5, 8);
      await stock.setBatchCount(day.id, 25, 1);
      expect(lineOf(await stock.lines(day.id), StockItem.flour).used, 325);

      await stock.setBatchCount(day.id, 25, 0);
      expect(lineOf(await stock.lines(day.id), StockItem.flour).used, 300);
      expect((await stock.batches(day.id)).single.sizeKg, 37.5);
      // الصف يبقى في السجل ملغى ولا يُحذف.
      expect((await db.query('kneading_batches')).length, 2);
    });

    test('إعادة إضافة حجم ملغى تعيد تفعيل صفه (لا يتكرر)', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.setBatchCount(day.id, 25, 1);
      await stock.setBatchCount(day.id, 25, 0);
      await stock.setBatchCount(day.id, 25, 1);

      expect((await stock.batches(day.id)).single.count, 1);
      expect((await db.query('kneading_batches')).length, 1);
      expect(lineOf(await stock.lines(day.id), StockItem.flour).used, 25);
    });

    test('تغيير حجم العجنة الثابت ينقل العدد: 10 × 50 تصير 10 × 37.5', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.setBatchCount(day.id, 50, 10);
      await stock.setBatchCount(day.id, 25, 1);

      await stock.moveBatches(day.id, 50, 37.5);

      final batches = await stock.batches(day.id);
      expect(batches.map((b) => b.sizeKg).toList(), [37.5, 25]);
      expect(batches.map((b) => b.count).toList(), [10, 1]);
      expect(lineOf(await stock.lines(day.id), StockItem.flour).used, 400);
    });

    test('النقل بلا عجنات أو بالحجم نفسه لا يفعل شيئاً', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.moveBatches(day.id, 50, 37.5);
      expect(await stock.batches(day.id), isEmpty);

      await stock.setBatchCount(day.id, 50, 3);
      await stock.moveBatches(day.id, 50, 50);
      expect((await stock.batches(day.id)).single.count, 3);
    });

    test('عجنات سابقة لصفوف المخزون: تُحسب في المستخدم عند إنشاء الصفوف', () async {
      final day = await openDay('2026-11-20');
      await stock.setBatchCount(day.id, 50, 4);
      expect(await stock.lines(day.id), isEmpty);

      await stock.ensureDay(day);
      expect(lineOf(await stock.lines(day.id), StockItem.flour).used, 200);
    });

    test('حجم غير مسموح وعدد خارج الحدود مرفوضان', () async {
      final day = await openDay('2026-11-20');
      await expectLater(stock.setBatchCount(day.id, 40, 1), throwsArgumentError);
      await expectLater(stock.setBatchCount(day.id, 50, -1), throwsArgumentError);
      await expectLater(
        stock.setBatchCount(day.id, 50, maxBatchesPerDay + 1),
        throwsArgumentError,
      );
      await expectLater(stock.moveBatches(day.id, 40, 50), throwsArgumentError);
    });
  });

  group('حجم العجنة في اليوم', () {
    test('تعديله في اليوم المفتوح، ورفض الحجم غير المسموح', () async {
      final day = await openDay('2026-11-20');
      await days.updateBatchSize(day.id, 37.5);
      expect((await days.find('2026-11-20'))!.batchSizeKg, 37.5);

      await expectLater(days.updateBatchSize(day.id, 25), throwsArgumentError);
      await expectLater(days.updateBatchSize(day.id, 40), throwsArgumentError);
    });

    test('اليوم المقفل يرفضه', () async {
      final day = await openDay('2026-11-20');
      await lock(day.id);
      await expectLater(
        days.updateBatchSize(day.id, 37.5),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('اليوم المقفل', () {
    test('الكتابة على المخزون والعجنات مرفوضة من القاعدة', () async {
      final day = await openDay('2026-11-20');
      await stock.ensureDay(day);
      await stock.setBatchCount(day.id, 50, 2);
      await lock(day.id);

      await expectLater(
        stock.setField(day.id, StockItem.flour, StockField.incoming, 5),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        stock.setBatchCount(day.id, 50, 9),
        throwsA(isA<DatabaseException>()),
      );
      expect((await stock.batches(day.id)).single.count, 2);
    });

    test('إنشاء صفوف مخزون ليوم مقفل لا مخزون له مرفوض', () async {
      final day = await openDay('2026-11-20');
      await lock(day.id);
      await expectLater(stock.ensureDay(day), throwsA(isA<DatabaseException>()));
      expect(await stock.lines(day.id), isEmpty);
    });
  });
}
