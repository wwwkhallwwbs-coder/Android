import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/device_repository.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/remittance_repository.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late DayRepository days;
  late RemittanceRepository remittances;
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
    remittances = RemittanceRepository(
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

  test('لا توريدة قبل التسجيل', () async {
    final day = await openDay('2026-11-21');

    expect(await remittances.forDay(day.id, RemittanceRole.bankaji), isNull);
  });

  test('توريدة نقداً: تُحفظ بلا رقم عملية', () async {
    final day = await openDay('2026-11-21');
    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 500000,
      method: RemittanceMethod.cash,
    );

    final saved = await remittances.forDay(day.id, RemittanceRole.bankaji);
    expect(saved!.amount, 500000);
    expect(saved.method, RemittanceMethod.cash);
    expect(saved.referenceNo, isNull);
  });

  test('تحويل بنكي: يحتاج رقم عملية ويُحفظ مقصوصاً', () async {
    final day = await openDay('2026-11-21');
    await expectLater(
      remittances.save(
        day.id,
        RemittanceRole.bankaji,
        amount: 586000,
        method: RemittanceMethod.bank,
      ),
      throwsArgumentError,
    );
    await expectLater(
      remittances.save(
        day.id,
        RemittanceRole.bankaji,
        amount: 586000,
        method: RemittanceMethod.bank,
        referenceNo: '   ',
      ),
      throwsArgumentError,
    );
    expect(await remittances.forDay(day.id, RemittanceRole.bankaji), isNull);

    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 586000,
      method: RemittanceMethod.bank,
      referenceNo: ' TX-1001 ',
    );

    final saved = await remittances.forDay(day.id, RemittanceRole.bankaji);
    expect(saved!.method, RemittanceMethod.bank);
    expect(saved.referenceNo, 'TX-1001');
  });

  test('تحويل بنكي بصورة إشعار فقط: يُقبل وتُحفظ الصورة', () async {
    final day = await openDay('2026-11-21');
    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 586000,
      method: RemittanceMethod.bank,
      receiptImagePath: '/data/receipts/a.jpg',
    );

    final saved = await remittances.forDay(day.id, RemittanceRole.bankaji);
    expect(saved!.method, RemittanceMethod.bank);
    expect(saved.referenceNo, isNull);
    expect(saved.receiptImagePath, '/data/receipts/a.jpg');
  });

  test('تحويل بنكي برقم وصورة معاً: يُحفظان، والنقد يمسحهما', () async {
    final day = await openDay('2026-11-21');
    await remittances.save(
      day.id,
      RemittanceRole.agent,
      amount: 100,
      method: RemittanceMethod.bank,
      referenceNo: 'B7',
      receiptImagePath: '/data/receipts/b.jpg',
    );
    var saved = await remittances.forDay(day.id, RemittanceRole.agent);
    expect(saved!.referenceNo, 'B7');
    expect(saved.receiptImagePath, '/data/receipts/b.jpg');

    await remittances.save(
      day.id,
      RemittanceRole.agent,
      amount: 100,
      method: RemittanceMethod.cash,
      referenceNo: 'B7',
      receiptImagePath: '/data/receipts/b.jpg',
    );
    saved = await remittances.forDay(day.id, RemittanceRole.agent);
    expect(saved!.referenceNo, isNull);
    expect(saved.receiptImagePath, isNull);
  });

  test('التعديل يحدّث الصف نفسه، والنقد يمسح رقم العملية', () async {
    final day = await openDay('2026-11-21');
    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 100,
      method: RemittanceMethod.bank,
      referenceNo: 'A1',
    );
    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 250,
      method: RemittanceMethod.cash,
      referenceNo: 'A1',
    );

    final saved = await remittances.forDay(day.id, RemittanceRole.bankaji);
    expect(saved!.amount, 250);
    expect(saved.method, RemittanceMethod.cash);
    expect(saved.referenceNo, isNull);
    final rows = await db.query('remittances');
    expect(rows.length, 1);
    expect(rows.single['synced'], 0);
    expect(rows.single['device_id'], isNotNull);
  });

  test('توريدة البنكجي وتوريدة الوكيل منفصلتان', () async {
    final day = await openDay('2026-11-21');
    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 10,
      method: RemittanceMethod.cash,
    );

    expect(await remittances.forDay(day.id, RemittanceRole.agent), isNull);
  });

  test('المبلغ السالب مرفوض، والصفر مقبول', () async {
    final day = await openDay('2026-11-21');
    await expectLater(
      remittances.save(
        day.id,
        RemittanceRole.bankaji,
        amount: -1,
        method: RemittanceMethod.cash,
      ),
      throwsArgumentError,
    );

    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 0,
      method: RemittanceMethod.cash,
    );
    expect((await remittances.forDay(day.id, RemittanceRole.bankaji))!.amount, 0);
  });

  test('اليوم المقفل للقراءة فقط: القاعدة ترفض التوريدة', () async {
    final day = await openDay('2026-11-21');
    await remittances.save(
      day.id,
      RemittanceRole.bankaji,
      amount: 100,
      method: RemittanceMethod.cash,
    );
    await db.rawUpdate(
      "UPDATE days SET status = 'locked', locked_at = '2026-11-21T20:00:00Z' WHERE id = ?",
      [day.id],
    );

    await expectLater(
      remittances.save(
        day.id,
        RemittanceRole.bankaji,
        amount: 200,
        method: RemittanceMethod.cash,
      ),
      throwsA(predicate((Object e) => e.toString().contains('day is locked'))),
    );
    expect((await remittances.forDay(day.id, RemittanceRole.bankaji))!.amount, 100);
  });
}
