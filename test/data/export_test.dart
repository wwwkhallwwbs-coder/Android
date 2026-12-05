import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/core/accounting.dart';
import 'package:makhbazak/data/account_repository.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/device_repository.dart';
import 'package:makhbazak/data/export_repository.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// التصدير على المخطط الحقيقي: كل جداول البيانات تخرج بكل صفوفها، ولا يخرج
/// ما يخص الجهاز (بصمة التفعيل)، والـ CSV لحسابات الأيام المقفلة فقط.
void main() {
  sqfliteFfiInit();

  late Database db;
  late DayRepository days;
  late AccountRepository accounts;
  late ExportRepository export;
  late String bakeryId;
  late String deviceId;
  late String agentId;
  late String schemaSql;

  final now = DateTime.utc(2027, 1, 15, 8);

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
      bakeryName: 'مخبز، "التجربة"',
      agentName: 'وكيل التجربة',
      startedAt: '2026-10-01',
    );
    bakeryId = device.bakeryId!;
    agentId = device.agentId!;
    deviceId = device.id;
    final settings = SettingsRepository(db, bakeryId: bakeryId, deviceId: deviceId);
    days = DayRepository(db, bakeryId: bakeryId, agentId: agentId, deviceId: deviceId);
    accounts = AccountRepository(db, bakeryId: bakeryId, deviceId: deviceId);
    export = ExportRepository(db, bakeryId: bakeryId);
    await settings.set(SettingKeys.windowPrice, 100);
    await settings.set(SettingKeys.distributionPrice, 90);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> closed(String date) async {
    final day = await days.getOrCreate(date);
    await accounts.closeDay(
      day,
      account: computeDayAccount(
        totalLoaves: 9040,
        distributedLoaves: 730,
        windowPrice: 100,
        distributionPrice: 90,
        generalExpenses: 245000,
        bankajiRemitted: 500000,
        agentCarryIn: 0,
        agentRemitted: 600000,
        agentPersonalExpenses: 0,
      ),
      totalLoaves: 9040,
      expectedLoaves: 9000,
      distributedLoaves: 730,
    );
  }

  Future<Map<String, Object?>> build() async {
    final bundle = await export.build(now: now, appVersion: '0.12.0+16');
    return jsonDecode(bundle.json) as Map<String, Object?>;
  }

  test('الرأس: الصيغة والإصدارات والوقت والهوية', () async {
    final doc = await build();

    expect(doc['format'], 'makhbazak-backup');
    expect(doc['formatVersion'], exportFormatVersion);
    expect(doc['appVersion'], '0.12.0+16');
    expect(doc['schemaVersion'], await db.getVersion());
    expect(doc['exportedAt'], '2027-01-15T08:00:00.000Z');
    final identity = doc['identity']! as Map<String, Object?>;
    expect(identity['deviceId'], deviceId);
    expect(identity['role'], 'agent');
    expect(identity['bakeryId'], bakeryId);
    expect(identity['agentId'], agentId);
    expect(identity['activatedAt'], isNotNull);
    expect(identity.containsKey('activation_code_hash'), isFalse);
  });

  test('كل جداول البيانات تخرج بعدد صفوفها، وجداول الجهاز لا تخرج', () async {
    await closed('2026-11-18');
    await closed('2026-11-19');
    await days.getOrCreate('2026-11-20');

    final doc = await build();
    final tables = doc['tables']! as Map<String, Object?>;
    final counts = doc['counts']! as Map<String, Object?>;

    final names = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    );
    var total = 0;
    for (final entry in names) {
      final name = entry['name']! as String;
      if (exportSkippedTables.contains(name)) {
        expect(tables.containsKey(name), isFalse, reason: name);
        continue;
      }
      final countRows = await db.rawQuery('SELECT COUNT(*) AS n FROM "$name"');
      final expected = countRows.single['n']! as int;
      expect((tables[name]! as List<Object?>).length, expected, reason: name);
      expect(counts[name], expected, reason: name);
      total += expected;
    }
    expect(tables.containsKey('device'), isFalse);
    expect((tables['days']! as List<Object?>).length, 3);
    expect((tables['day_accounts']! as List<Object?>).length, 2);
    final bakeries = tables['bakeries']! as List<Object?>;
    expect((bakeries.single! as Map<String, Object?>)['id'], bakeryId);

    final bundle = await export.build(now: now, appVersion: 'x');
    expect(bundle.rows, total);
  });

  test('بصمة التفعيل لا تظهر في أي مكان من الملف', () async {
    final bundle = await export.build(now: now, appVersion: 'x');

    expect(bundle.json.contains('a' * 64), isFalse);
    expect(bundle.json.contains('activation_code_hash'), isFalse);
  });

  test('الصفوف تحمل معرّفاتها وأعمدتها كما في القاعدة (للاستيراد لاحقاً)', () async {
    await closed('2026-11-18');

    final doc = await build();
    final tables = doc['tables']! as Map<String, Object?>;
    final dayRows = tables['days']! as List<Object?>;
    final fromDb = await db.query('days');

    expect(dayRows.length, 1);
    final exported = dayRows.single! as Map<String, Object?>;
    expect(exported.keys.toSet(), fromDb.single.keys.toSet());
    expect(exported['id'], fromDb.single['id']);
    expect(exported['date'], '2026-11-18');
    expect(exported['bakery_id'], bakeryId);
  });

  group('CSV', () {
    test('بلا أيام مقفلة: العناوين فقط وفي أولها BOM', () async {
      await days.getOrCreate('2026-11-18');

      final bundle = await export.build(now: now, appVersion: 'x');

      expect(bundle.closedDays, 0);
      expect(bundle.csv.startsWith('﻿'), isTrue);
      final lines = const LineSplitter().convert(bundle.csv.substring(1));
      expect(lines.length, 1);
      expect(lines.single.split(',').length, exportCsvColumns.length);
      expect(lines.single.startsWith('التاريخ,إجمالي العيش'), isTrue);
    });

    test('الأيام المقفلة فقط، مرتبة بالتاريخ، بأرقام لقطتها', () async {
      await closed('2026-11-19');
      await closed('2026-11-18');
      await days.getOrCreate('2026-11-20');

      final bundle = await export.build(now: now, appVersion: 'x');

      expect(bundle.closedDays, 2);
      final lines = const LineSplitter().convert(bundle.csv.substring(1));
      expect(lines.length, 3);
      expect(
        lines[1],
        '2026-11-18,9040,9000,730,8310,831000,65700,245000,586000,500000,86000,0,0,651700,600000,51700',
      );
      expect(lines[2].startsWith('2026-11-19,'), isTrue);
    });

    test('أعمدة CSV بعدد الأعمدة المعرّفة وكلها موجودة في الاستعلام', () async {
      await closed('2026-11-18');

      final bundle = await export.build(now: now, appVersion: 'x');
      final lines = const LineSplitter().convert(bundle.csv.substring(1));

      expect(lines[1].split(',').length, exportCsvColumns.length);
      expect(exportCsvColumns.length, 16);
    });
  });
}
