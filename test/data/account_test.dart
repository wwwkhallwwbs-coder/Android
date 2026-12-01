import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/accounting.dart';
import 'package:makhbazak/data/account_repository.dart';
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
  late AccountRepository accounts;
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
      startedAt: '2026-11-01',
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
    accounts = AccountRepository(
      db,
      bakeryId: device.bakeryId!,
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

  /// حساب بأرقام التصميم: المرحَّل للغد 51,700 (مع 12,000 شخصية: 39,700).
  DayAccount account({int carryIn = 0, int personal = 0}) => computeDayAccount(
        totalLoaves: 9040,
        distributedLoaves: 730,
        windowPrice: 100,
        distributionPrice: 90,
        generalExpenses: 245000,
        bankajiRemitted: 500000,
        agentCarryIn: carryIn,
        agentRemitted: 600000,
        agentPersonalExpenses: personal,
      );

  Future<void> close(DayRecord day, DayAccount value) => accounts.closeDay(
        day,
        account: value,
        totalLoaves: 9040,
        expectedLoaves: 9000,
        distributedLoaves: 730,
      );

  test('لا لقطة قبل أي قفل', () async {
    await days.getOrCreate('2026-11-21');

    expect(await accounts.latestBefore('2026-11-22'), isNull);
    expect(await accounts.firstOpenBefore('2026-11-22'), '2026-11-21');
  });

  test('القفل يحفظ لقطة الحساب ويغيّر الحالة إلى مقفل', () async {
    final day = await days.getOrCreate('2026-11-21');
    await close(day, account(personal: 12000));

    final locked = await days.find('2026-11-21');
    expect(locked!.isLocked, isTrue);
    final rows = await db.query('day_accounts');
    expect(rows.length, 1);
    final row = rows.single;
    expect(row['day_id'], day.id);
    expect(row['window_revenue'], 831000);
    expect(row['bankaji_required'], 586000);
    expect(row['bankaji_diff'], 86000);
    expect(row['agent_personal_expenses'], 12000);
    expect(row['agent_required'], 639700);
    expect(row['agent_carry_out'], 39700);
    expect(row['synced'], 0);
    final dayRow = (await db.query('days', where: 'id = ?', whereArgs: [day.id])).single;
    expect(dayRow['locked_at'], isNotNull);
  });

  test('اللقطة تعطي المرحَّل لليوم التالي', () async {
    final day = await days.getOrCreate('2026-11-21');
    await close(day, account());

    final carry = await accounts.latestBefore('2026-11-22');
    expect(carry!.date, '2026-11-21');
    expect(carry.carryOut, 51700);
    expect(await accounts.latestBefore('2026-11-21'), isNull);
    expect(await accounts.firstOpenBefore('2026-11-22'), isNull);
  });

  test('بعد القفل: الكتابة على اليوم مرفوضة من القاعدة', () async {
    final day = await days.getOrCreate('2026-11-21');
    await close(day, account());

    await expectLater(
      days.setSack(day.id, 1, 900),
      throwsA(predicate((Object e) => e.toString().contains('day is locked'))),
    );
    await expectLater(
      remittances.save(
        day.id,
        RemittanceRole.agent,
        amount: 1,
        method: RemittanceMethod.cash,
      ),
      throwsA(predicate((Object e) => e.toString().contains('day is locked'))),
    );
  });

  test('لا يُقفل يوم مقفل مرة ثانية ولا تُكرَّر لقطته', () async {
    final day = await days.getOrCreate('2026-11-21');
    await close(day, account());

    await expectLater(
      close(day, account()),
      throwsA(predicate((Object e) => e.toString().contains('day is locked'))),
    );
    expect((await db.query('day_accounts')).length, 1);
  });

  test('الأيام تُقفل بالترتيب: يوم قبله مفتوح يمنع القفل', () async {
    await days.getOrCreate('2026-11-21');
    final second = await days.getOrCreate('2026-11-22');

    await expectLater(
      close(second, account()),
      throwsA(predicate((Object e) => e.toString().contains('2026-11-21'))),
    );
    expect((await days.find('2026-11-22'))!.isLocked, isFalse);
    expect(await db.query('day_accounts'), isEmpty);
  });

  test('تسلسل المرحَّل: لقطتان متتاليتان، والأحدث هي التي تُرجَع', () async {
    final first = await days.getOrCreate('2026-11-21');
    await close(first, account());
    final second = await days.getOrCreate('2026-11-22');
    await close(second, account(carryIn: 51700));

    final carry = await accounts.latestBefore('2026-11-23');
    expect(carry!.date, '2026-11-22');
    expect(carry.carryOut, 51700 + 51700);
  });

  test('daysBetween: الأيام الموجودة فقط بترتيب التاريخ', () async {
    await days.getOrCreate('2026-11-23');
    await days.getOrCreate('2026-11-21');
    await days.getOrCreate('2026-11-25');

    expect((await days.daysBetween(null, '2026-11-25')).map((d) => d.date), [
      '2026-11-21',
      '2026-11-23',
    ]);
    expect((await days.daysBetween('2026-11-21', '2026-11-26')).map((d) => d.date), [
      '2026-11-23',
      '2026-11-25',
    ]);
    expect(await days.daysBetween('2026-11-25', '2026-11-26'), isEmpty);
  });
}
