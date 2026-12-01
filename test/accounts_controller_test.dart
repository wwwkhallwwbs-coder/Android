import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/app_database.dart';
import 'package:makhbazak/data/day_repository.dart';
import 'package:makhbazak/data/device_repository.dart';
import 'package:makhbazak/data/distribution_repository.dart';
import 'package:makhbazak/data/expense_repository.dart';
import 'package:makhbazak/data/models.dart';
import 'package:makhbazak/data/remittance_repository.dart';
import 'package:makhbazak/data/settings_repository.dart';
import 'package:makhbazak/features/accounts/accounts_controller.dart';
import 'package:makhbazak/features/production/production_controller.dart'
    show lockedDayMessage;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// أرقام المواصفة والتصميم: المجموع 9,040، الموزَّع 730، سعر الشباك 100،
/// فإيراد الشباك 831,000، ومصروفات البنكجي 245,000، وحساب البنكجي 586,000.
const List<int> _specSacks = [905, 900, 910, 895, 902, 908, 899, 905, 903, 913];

void main() {
  sqfliteFfiInit();

  late Database db;
  late DeviceInfo device;
  late DayRepository days;
  late DistributionRepository distribution;
  late ExpenseRepository expenses;
  late SettingsRepository settings;
  late AccountsController controller;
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
    distribution = DistributionRepository(
      db,
      bakeryId: device.bakeryId!,
      deviceId: device.id,
    );
    expenses = ExpenseRepository(
      db,
      bakeryId: device.bakeryId!,
      agentId: device.agentId!,
      deviceId: device.id,
    );
    controller = AccountsController(
      days: days,
      distribution: distribution,
      expenses: expenses,
      remittances: RemittanceRepository(
        db,
        bakeryId: device.bakeryId!,
        deviceId: device.id,
      ),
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

  /// يوم اليوم بأرقام التصميم.
  Future<DayRecord> seedDesignDay() async {
    await setPrices();
    final day = await days.getOrCreate('2026-11-24');
    for (var i = 0; i < _specSacks.length; i++) {
      await days.setSack(day.id, i + 1, _specSacks[i]);
    }
    final person = await distribution.addDistributor('أحمد');
    await distribution.setLoaves(day.id, person.id, 730);
    await expenses.add(day.id, ExpenseKind.fixed, 'إيجار', 220000);
    await expenses.add(day.id, ExpenseKind.variable, 'كهرباء', 25000);
    return day;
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
    test('يوم غير مفتوح: لا حساب، ثم يُفتح بأصفار', () async {
      await setPrices();
      await controller.load();
      expect(controller.date, '2026-11-24');
      expect(controller.day, isNull);
      expect(controller.bankaji, isNull);

      await controller.openDay();

      expect(controller.day, isNotNull);
      expect(controller.bankaji!.required, 0);
      expect(controller.remittance, isNull);
    });

    test('بلا أسعار لا يُفتح اليوم ويُطلب إكمال الإعدادات', () async {
      await controller.load();
      await controller.openDay();

      expect(controller.needsSettings, isTrue);
      expect(controller.day, isNull);
    });
  });

  group('حساب البنكجي', () {
    test('أرقام التصميم: 831,000 − 245,000 = 586,000', () async {
      await seedDesignDay();
      await controller.load();

      final bankaji = controller.bankaji!;
      expect(controller.window!.windowLoaves, 8310);
      expect(bankaji.windowRevenue, 831000);
      expect(bankaji.generalExpenses, 245000);
      expect(bankaji.required, 586000);
      expect(bankaji.remitted, 0);
      expect(controller.remittance, isNull);
    });

    test('مصروفات الوكيل الشخصية لا تدخل حساب البنكجي', () async {
      final day = await seedDesignDay();
      await expenses.add(day.id, ExpenseKind.personal, 'غداء', 7000);
      await controller.load();

      expect(controller.expenseTotals!.personal, 7000);
      expect(controller.bankaji!.generalExpenses, 245000);
      expect(controller.bankaji!.required, 586000);
    });

    test('تغيّر كمية الموزعين يغيّر إيراد الشباك عند التحديث الصامت', () async {
      final day = await seedDesignDay();
      await controller.load();
      expect(controller.bankaji!.required, 586000);

      final person = (await distribution.distributors()).single;
      await distribution.setLoaves(day.id, person.id, 830);
      final states = <bool>[];
      controller.addListener(() => states.add(controller.loading));
      await controller.refresh();

      expect(controller.bankaji!.windowRevenue, 821000);
      expect(controller.bankaji!.required, 576000);
      expect(states.every((loading) => !loading), isTrue);
    });
  });

  group('توريدة البنكجي', () {
    test('توريدة 500,000 نقداً: فرق 86,000', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveBankajiRemittance(
        amount: 500000,
        method: RemittanceMethod.cash,
      );

      expect(controller.error, isNull);
      expect(controller.justSaved, isTrue);
      expect(controller.remittance!.amount, 500000);
      expect(controller.bankaji!.remitted, 500000);
      expect(controller.bankaji!.diff, 86000);
      expect(controller.bankaji!.hasDiff, isTrue);
    });

    test('توريدة بالمطلوب كاملاً: لا فرق', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveBankajiRemittance(
        amount: 586000,
        method: RemittanceMethod.bank,
        referenceNo: 'TX-77',
      );

      expect(controller.bankaji!.diff, 0);
      expect(controller.bankaji!.hasDiff, isFalse);
      expect(controller.remittance!.method, RemittanceMethod.bank);
      expect(controller.remittance!.referenceNo, 'TX-77');
    });

    test('التعديل يغيّر الفرق، والتوريدة تبقى بعد إعادة التحميل', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveBankajiRemittance(
        amount: 500000,
        method: RemittanceMethod.cash,
      );
      await controller.saveBankajiRemittance(
        amount: 580000,
        method: RemittanceMethod.cash,
      );
      expect(controller.bankaji!.diff, 6000);

      await controller.load();
      expect(controller.remittance!.amount, 580000);
      expect(controller.justSaved, isFalse);
    });

    test('تحويل بنكي بلا رقم عملية يُرفض برسالة ولا يُحفظ', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveBankajiRemittance(
        amount: 586000,
        method: RemittanceMethod.bank,
      );

      expect(controller.error, contains('رقم عملية'));
      expect(controller.justSaved, isFalse);
      expect(controller.remittance, isNull);
      expect(await db.query('remittances'), isEmpty);
    });

    test('مبلغ سالب يُرفض', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveBankajiRemittance(
        amount: -5,
        method: RemittanceMethod.cash,
      );

      expect(controller.error, isNotNull);
      expect(controller.remittance, isNull);
    });

    test('قبل فتح اليوم: افتح اليوم أولاً', () async {
      await controller.load();
      await controller.saveBankajiRemittance(
        amount: 100,
        method: RemittanceMethod.cash,
      );

      expect(controller.error, 'افتح اليوم أولاً');
      expect(await db.query('remittances'), isEmpty);
    });
  });

  group('اليوم المقفل', () {
    test('للقراءة فقط: الكتابة ترجع رسالة القفل والتوريدة المحفوظة تبقى', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveBankajiRemittance(
        amount: 500000,
        method: RemittanceMethod.cash,
      );
      await lockToday();
      expect(controller.isLocked, isTrue);

      await controller.saveBankajiRemittance(
        amount: 1,
        method: RemittanceMethod.cash,
      );

      expect(controller.error, lockedDayMessage);
      expect(controller.remittance!.amount, 500000);
      expect(controller.bankaji!.diff, 86000);
    });
  });

  group('التنقل', () {
    test('لا يتجاوز اليوم ولا بداية الوكيل', () async {
      await controller.load();
      expect(controller.canGoNext, isFalse);
      expect(controller.canGoPrevious, isTrue);

      await controller.goToPrevious();
      expect(controller.date, '2026-11-23');
      expect(controller.canGoPrevious, isFalse);
      await controller.goToPrevious();
      expect(controller.date, '2026-11-23');
    });
  });
}
