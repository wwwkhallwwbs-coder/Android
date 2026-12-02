import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/device_repository.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// أجور العمال في اليوم: تُنسخ من الإعدادات عند فتحه، وتُعدَّل في اليوم وحده،
/// وعدد العجنات (أساس الحساب) يُقرأ من kneading_batches.
void main() {
  sqfliteFfiInit();

  late Database db;
  late DayRepository days;
  late SettingsRepository settings;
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
    await settings.set(SettingKeys.windowPrice, 100);
    await settings.set(SettingKeys.distributionPrice, 90);
    await settings.set(SettingKeys.targetPerSack, 900);
    await settings.set(SettingKeys.batchSizeKg, 50);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> setRates(int kneader, int baker, int tawalji) async {
    await settings.set(SettingKeys.kneaderRate, kneader);
    await settings.set(SettingKeys.bakerRate, baker);
    await settings.set(SettingKeys.tawaljiRate, tawalji);
  }

  Future<void> addBatches(String dayId, double sizeKg, int count) => db.insert(
        'kneading_batches',
        {'id': 'k-$sizeKg', 'day_id': dayId, 'size_kg': sizeKg, 'batches': count},
      );

  test('بلا أجور في الإعدادات: اليوم يُفتح بأصفار', () async {
    final day = await days.getOrCreate('2026-11-21');

    expect(day.kneaderRate, 0);
    expect(day.bakerRate, 0);
    expect(day.tawaljiRate, 0);
  });

  test('الأجور تُنسخ من الإعدادات إلى اليوم عند فتحه', () async {
    await setRates(1000, 1500, 1200);
    final day = await days.getOrCreate('2026-11-21');

    expect(day.kneaderRate, 1000);
    expect(day.bakerRate, 1500);
    expect(day.tawaljiRate, 1200);
  });

  test('تغيير الإعدادات لا يمس يوماً مفتوحاً سابقاً', () async {
    await setRates(1000, 1500, 1200);
    await days.getOrCreate('2026-11-21');
    await setRates(2000, 2500, 2200);

    final old = await days.find('2026-11-21');
    final fresh = await days.getOrCreate('2026-11-22');
    expect(old!.kneaderRate, 1000);
    expect(fresh.kneaderRate, 2000);
    expect(fresh.bakerRate, 2500);
    expect(fresh.tawaljiRate, 2200);
  });

  test('تعديل أجور اليوم يخصه وحده', () async {
    await setRates(1000, 1500, 1200);
    final day = await days.getOrCreate('2026-11-21');
    await days.updateWorkerRates(
      day.id,
      kneaderRate: 3000,
      bakerRate: 0,
      tawaljiRate: 100,
    );

    final updated = await days.find('2026-11-21');
    expect(updated!.kneaderRate, 3000);
    expect(updated.bakerRate, 0);
    expect(updated.tawaljiRate, 100);
    expect(await settings.getInt(SettingKeys.kneaderRate), 1000);
    final row = (await db.query('days', where: 'id = ?', whereArgs: [day.id])).single;
    expect(row['synced'], 0);
  });

  test('أجر سالب يُرفض، واليوم المقفل لا يُعدَّل', () async {
    final day = await days.getOrCreate('2026-11-21');
    await expectLater(
      days.updateWorkerRates(day.id, kneaderRate: -1, bakerRate: 0, tawaljiRate: 0),
      throwsArgumentError,
    );

    await db.execute(
      "UPDATE days SET status = 'locked', locked_at = '2026-11-21T20:00:00Z' WHERE id = ?",
      [day.id],
    );
    await expectLater(
      days.updateWorkerRates(day.id, kneaderRate: 5, bakerRate: 5, tawaljiRate: 5),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('عدد العجنات: مجموع الأحجام الفعالة بما فيها الإضافية، وصفر بلا عجنات', () async {
    final day = await days.getOrCreate('2026-11-21');
    expect(await days.batchCount(day.id), 0);

    await addBatches(day.id, 50, 6);
    expect(await days.batchCount(day.id), 6);

    await addBatches(day.id, 25, 1);
    expect(await days.batchCount(day.id), 7);

    await db.execute(
      "UPDATE kneading_batches SET cancelled_at = '2026-11-21T10:00:00Z' WHERE size_kg = 25",
    );
    expect(await days.batchCount(day.id), 6);
  });
}
