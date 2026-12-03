import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/accounting.dart';
import 'package:makhbazak/data/account_repository.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/device_repository.dart';
import 'package:makhbazak/data/history_repository.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late DayRepository days;
  late AccountRepository accounts;
  late HistoryRepository history;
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
      startedAt: '2026-10-01',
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
    history = HistoryRepository(
      db,
      bakeryId: device.bakeryId!,
      agentId: device.agentId!,
      deviceId: device.id,
    );
    await settings.set(SettingKeys.windowPrice, 100);
    await settings.set(SettingKeys.distributionPrice, 90);
  });

  tearDown(() async {
    await db.close();
  });

  DayAccount account({int total = 9040, int carryIn = 0, int personal = 0}) =>
      computeDayAccount(
        totalLoaves: total,
        distributedLoaves: 730,
        windowPrice: 100,
        distributionPrice: 90,
        generalExpenses: 245000,
        bankajiRemitted: 500000,
        agentCarryIn: carryIn,
        agentRemitted: 600000,
        agentPersonalExpenses: personal,
      );

  /// يفتح اليوم ويقفله بلقطة [total] عيشة.
  Future<DayRecord> closed(String date, {int total = 9040, int personal = 0}) async {
    final day = await days.getOrCreate(date);
    await accounts.closeDay(
      day,
      account: account(total: total, personal: personal),
      totalLoaves: total,
      expectedLoaves: 9000,
      distributedLoaves: 730,
    );
    return day;
  }

  group('الأيام المقفلة', () {
    test('لا أشهر ولا أيام قبل أي قفل، والأيام المفتوحة لا تظهر', () async {
      await days.getOrCreate('2026-11-18');

      expect(await history.months(), isEmpty);
      expect(await history.closedDays('2026-11'), isEmpty);
    });

    test('الأشهر من الأحدث إلى الأقدم، والأيام الأحدث أولاً بأرقام اللقطة', () async {
      await closed('2026-10-30');
      await closed('2026-11-18', total: 9040, personal: 12000);
      await closed('2026-11-19', total: 9210);

      expect(await history.months(), ['2026-11', '2026-10']);

      final november = await history.closedDays('2026-11');
      expect(november.map((d) => d.date), ['2026-11-19', '2026-11-18']);
      final eighteenth = november.last;
      expect(eighteenth.totalLoaves, 9040);
      expect(eighteenth.expectedLoaves, 9000);
      expect(eighteenth.distributedLoaves, 730);
      expect(eighteenth.account.bankajiRequired, 586000);
      expect(eighteenth.account.bankajiDiff, 86000);
      expect(eighteenth.account.agentPersonalExpenses, 12000);
      expect(
        eighteenth.account.agentCarryOut,
        account(personal: 12000).agentCarryOut,
      );

      final october = await history.closedDays('2026-10');
      expect(october.map((d) => d.date), ['2026-10-30']);
      expect(await history.closedDays('2026-09'), isEmpty);
    });

    test('حساب الشهر من أيام الشهر المقفلة فقط', () async {
      await closed('2026-10-30');
      await closed('2026-11-18');
      await closed('2026-11-19', total: 9210);
      await days.getOrCreate('2026-11-20');

      final november = await history.closedDays('2026-11');
      final month = summarizeMonth([for (final d in november.reversed) d.figures]);
      expect(month.days, 2);
      expect(month.totalLoaves, 9040 + 9210);
    });
  });

  group('طلب تعديل يوم مقفل', () {
    test('يُسجَّل معلّقاً باسم الوكيل ويظهر في الطلبات', () async {
      final day = await closed('2026-11-18');

      await history.requestEdit(dayId: day.id, reason: '  خطأ في كمية أحد الموزعين  ');

      final requests = await history.requests();
      expect(requests.length, 1);
      expect(requests.first.dayId, day.id);
      expect(requests.first.date, '2026-11-18');
      expect(requests.first.reason, 'خطأ في كمية أحد الموزعين');
      expect(requests.first.status, EditRequestStatus.pending);

      final row = (await db.query('edit_requests')).single;
      expect(row['requested_by'], 'agent');
      expect(row['synced'], 0);
      expect(row['device_id'], isNotNull);
    });

    test('يرفض سبباً فارغاً', () async {
      final day = await closed('2026-11-18');

      await expectLater(
        history.requestEdit(dayId: day.id, reason: '   '),
        throwsArgumentError,
      );
      expect(await history.requests(), isEmpty);
    });

    test('يرفض يوماً غير موجود ويوماً مفتوحاً', () async {
      final open = await days.getOrCreate('2026-11-18');

      await expectLater(
        history.requestEdit(dayId: 'لا-يوجد', reason: 'سبب'),
        throwsStateError,
      );
      await expectLater(
        history.requestEdit(dayId: open.id, reason: 'سبب'),
        throwsStateError,
      );
      expect(await history.requests(), isEmpty);
    });

    test('لا يتكرر طلب معلّق لليوم نفسه، ولكل يوم طلبه', () async {
      final first = await closed('2026-11-18');
      final second = await closed('2026-11-19');

      await history.requestEdit(dayId: first.id, reason: 'الأول');
      await expectLater(
        history.requestEdit(dayId: first.id, reason: 'مرة ثانية'),
        throwsStateError,
      );
      await history.requestEdit(dayId: second.id, reason: 'الثاني');

      final requests = await history.requests();
      expect(requests.length, 2);
      expect(requests.map((r) => r.reason).toSet(), {'الأول', 'الثاني'});
    });

    test('تسجيل الطلب لا يغيّر اليوم ولا لقطته (يبقى مقفلاً)', () async {
      final day = await closed('2026-11-18');
      final before = await db.query('day_accounts');

      await history.requestEdit(dayId: day.id, reason: 'سبب');

      expect((await days.find('2026-11-18'))!.isLocked, isTrue);
      expect(await db.query('day_accounts'), before);
    });
  });
}
