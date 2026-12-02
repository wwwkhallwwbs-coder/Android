import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makhbazak/data/account_repository.dart';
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
      accounts: AccountRepository(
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

  /// يوم [date] بأرقام التصميم (اليوم الافتراضي 2026-11-24). [personal] مصروف
  /// شخصي للوكيل اختياري.
  Future<DayRecord> seedDesignDay({String date = '2026-11-24', int personal = 0}) async {
    await setPrices();
    final day = await days.getOrCreate(date);
    for (var i = 0; i < _specSacks.length; i++) {
      await days.setSack(day.id, i + 1, _specSacks[i]);
    }
    final known = await distribution.distributors();
    final person =
        known.isNotEmpty ? known.first : await distribution.addDistributor('أحمد');
    await distribution.setLoaves(day.id, person.id, 730);
    await expenses.add(day.id, ExpenseKind.fixed, 'إيجار', 220000);
    await expenses.add(day.id, ExpenseKind.variable, 'كهرباء', 25000);
    if (personal > 0) {
      await expenses.add(day.id, ExpenseKind.personal, 'غداء', personal);
    }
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

      expect(controller.error, contains('رقم العملية'));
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

  group('حساب العمال يخصم من حساب البنكجي', () {
    test('6 عجنات × 4,500 = 27,000: المطلوب من البنكجي 559,000', () async {
      await settings.set(SettingKeys.kneaderRate, 1000);
      await settings.set(SettingKeys.bakerRate, 1500);
      await settings.set(SettingKeys.tawaljiRate, 1000);
      final day = await seedDesignDay();
      await db.insert(
        'kneading_batches',
        {'id': 'k1', 'day_id': day.id, 'size_kg': 50.0, 'batches': 6},
      );
      await controller.load();

      expect(controller.expenseTotals!.workers, 27000);
      expect(controller.expenseTotals!.fixed, 247000);
      expect(controller.bankaji!.generalExpenses, 272000);
      expect(controller.bankaji!.required, 559000);
      expect(controller.dayAccount!.bankajiRequired, 559000);
      expect(controller.dayAccount!.agentRequired, 559000 + 65700);
    });

    test('تدخل في لقطة قفل اليوم ضمن المصروفات العامة', () async {
      await settings.set(SettingKeys.kneaderRate, 1000);
      await settings.set(SettingKeys.bakerRate, 1500);
      await settings.set(SettingKeys.tawaljiRate, 1000);
      final day = await seedDesignDay();
      await db.insert(
        'kneading_batches',
        {'id': 'k1', 'day_id': day.id, 'size_kg': 50.0, 'batches': 6},
      );
      await controller.load();
      await controller.closeDay();

      expect(controller.error, isNull);
      final row = (await db.query('day_accounts')).single;
      expect(row['general_expenses'], 272000);
      expect(row['bankaji_required'], 559000);
    });

    test('بلا أجور: لا أثر على حساب البنكجي', () async {
      await seedDesignDay();
      await controller.load();

      expect(controller.expenseTotals!.workers, 0);
      expect(controller.bankaji!.required, 586000);
    });
  });

  group('حساب الوكيل', () {
    test('أرقام التصميم: 586,000 + 65,700 + 0 − 7,000 = 644,700', () async {
      await seedDesignDay(personal: 7000);
      await controller.load();

      final account = controller.dayAccount!;
      expect(account.bankajiRequired, 586000);
      expect(account.distributionTotal, 65700);
      expect(account.agentCarryIn, 0);
      expect(account.agentPersonalExpenses, 7000);
      expect(account.agentRequired, 644700);
      expect(account.agentRemitted, 0);
      expect(account.agentCarryOut, 644700);
    });

    test('المصروفات الشخصية تنقص المطلوب من الوكيل فقط', () async {
      await seedDesignDay(personal: 7000);
      await controller.load();

      expect(controller.bankaji!.required, 586000);
      expect(controller.dayAccount!.agentRequired, 586000 + 65700 - 7000);
    });

    test('توريدة الوكيل 600,000: يبقى 44,700 للمرحَّل ولا تمس توريدة البنكجي', () async {
      await seedDesignDay(personal: 7000);
      await controller.load();
      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 600000,
        method: RemittanceMethod.cash,
      );

      expect(controller.error, isNull);
      expect(controller.justSaved, isTrue);
      expect(controller.agentRemittance!.amount, 600000);
      expect(controller.remittance, isNull);
      expect(controller.dayAccount!.agentRemitted, 600000);
      expect(controller.dayAccount!.agentCarryOut, 44700);
    });

    test('توريدة زائدة: المرحَّل سالب (يُخصم من الغد)', () async {
      await seedDesignDay(personal: 7000);
      await controller.load();
      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 650000,
        method: RemittanceMethod.cash,
      );

      expect(controller.dayAccount!.agentCarryOut, -5300);
    });

    test('توريدة الوكيل بنقد وبنك: التحويل البنكي يلزمه رقم العملية', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 1000,
        method: RemittanceMethod.bank,
      );
      expect(controller.error, contains('رقم العملية'));
      expect(controller.agentRemittance, isNull);
    });
  });

  group('المرحَّل من أمس', () {
    test('يوم مفتوح سابق: يُحسب مرحَّله مباشرة ويدخل في حساب اليوم التالي', () async {
      await seedDesignDay(date: '2026-11-23', personal: 7000);
      await seedDesignDay();
      await controller.load('2026-11-23');
      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 600000,
        method: RemittanceMethod.cash,
      );
      await controller.load('2026-11-24');

      expect(controller.dayAccount!.agentCarryIn, 44700);
      expect(controller.dayAccount!.agentRequired, 586000 + 65700 + 44700);
    });

    test('بعد قفل اليوم السابق: المرحَّل من لقطته المحفوظة', () async {
      await seedDesignDay(date: '2026-11-23', personal: 7000);
      await controller.load('2026-11-23');
      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 600000,
        method: RemittanceMethod.cash,
      );
      await controller.closeDay();
      expect(controller.error, isNull);

      await controller.goToNext();
      await controller.openDay();

      expect(controller.date, '2026-11-24');
      expect(controller.dayAccount!.agentCarryIn, 44700);
      expect(controller.dayAccount!.agentRequired, 44700);
    });

    test('أول يوم للوكيل: لا مرحَّل', () async {
      await seedDesignDay(date: '2026-11-23');
      await controller.load('2026-11-23');

      expect(controller.dayAccount!.agentCarryIn, 0);
    });
  });

  group('حفظ حساب اليوم (القفل)', () {
    test('يحفظ اللقطة ويقفل اليوم', () async {
      await seedDesignDay(personal: 7000);
      await controller.load();
      await controller.saveRemittance(
        RemittanceRole.bankaji,
        amount: 586000,
        method: RemittanceMethod.cash,
      );
      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 600000,
        method: RemittanceMethod.cash,
      );
      await controller.closeDay();

      expect(controller.error, isNull);
      expect(controller.justClosed, isTrue);
      expect(controller.isLocked, isTrue);
      final rows = await db.query('day_accounts');
      expect(rows, hasLength(1));
      expect(rows.single['agent_required'], 644700);
      expect(rows.single['agent_remitted'], 600000);
      expect(rows.single['agent_carry_out'], 44700);
      expect(rows.single['agent_personal_expenses'], 7000);
      expect(rows.single['bankaji_required'], 586000);
      expect(rows.single['bankaji_diff'], 0);
      expect(rows.single['total_loaves'], 9040);
      expect(rows.single['distributed_loaves'], 730);
    });

    test('بعد القفل: لا توريدة جديدة ولا قفل ثانٍ', () async {
      await seedDesignDay();
      await controller.load();
      await controller.closeDay();
      expect(controller.isLocked, isTrue);

      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 5,
        method: RemittanceMethod.cash,
      );
      expect(controller.error, lockedDayMessage);

      await controller.closeDay();
      expect(controller.error, lockedDayMessage);
      expect(controller.justClosed, isFalse);
      expect(await db.query('day_accounts'), hasLength(1));
    });

    test('لا يُقفل يوم وقبله يوم مفتوح', () async {
      await seedDesignDay(date: '2026-11-23');
      await seedDesignDay();
      await controller.load('2026-11-24');
      await controller.closeDay();

      expect(controller.error, contains('اقفل اليوم 2026-11-23 أولاً'));
      expect(controller.isLocked, isFalse);
      expect(controller.justClosed, isFalse);
      expect(await db.query('day_accounts'), isEmpty);
    });

    test('قبل فتح اليوم: افتح اليوم أولاً', () async {
      await controller.load();
      await controller.closeDay();

      expect(controller.error, 'افتح اليوم أولاً');
      expect(await db.query('day_accounts'), isEmpty);
    });

    test('تنبيهات قبل القفل: ما نسيه الوكيل', () async {
      await setPrices();
      await controller.load();
      await controller.openDay();

      expect(controller.closeWarnings, [
        'لم يُسجَّل إنتاج اليوم.',
        'لم تُسجَّل مصروفات عامة اليوم.',
        'لم تُسجَّل توريدة البنكجي.',
        'لم تُسجَّل توريدة الوكيل.',
      ]);
    });

    test('يوم مكتمل: لا تنبيهات', () async {
      await seedDesignDay();
      await controller.load();
      await controller.saveRemittance(
        RemittanceRole.bankaji,
        amount: 586000,
        method: RemittanceMethod.cash,
      );
      await controller.saveRemittance(
        RemittanceRole.agent,
        amount: 65700,
        method: RemittanceMethod.cash,
      );

      expect(controller.closeWarnings, isEmpty);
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
