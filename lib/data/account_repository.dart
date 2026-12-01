import 'package:sqflite/sqflite.dart';

import '../core/accounting.dart';
import 'models.dart';
import 'util.dart';

/// آخر لقطة حساب محفوظة (يوم مقفل): تاريخه والمرحَّل منه على الوكيل لليوم التالي.
class AgentCarry {
  const AgentCarry({required this.date, required this.carryOut});

  final String date;
  final int carryOut;
}

/// لقطات حساب الأيام (جدول `day_accounts`) وقفل اليوم.
///
/// قفل اليوم يكتب لقطة حسابه ثم يغيّر حالته إلى `locked` في عملية واحدة، فلا
/// يبقى يوم مقفل بلا لقطة. ولا يُقفل يوم وقبله يوم مفتوح، حتى يبقى المرحَّل على
/// الوكيل متسلسلاً. بعد القفل تمنع الـ triggers أي تعديل على اليوم (للقراءة فقط)،
/// ولا يُفتح من جديد في النسخة 1. لا حذف فعلي ولا UPSERT.
class AccountRepository {
  AccountRepository(
    this._db, {
    required this.bakeryId,
    required this.deviceId,
  });

  final Database _db;
  final String bakeryId;
  final String deviceId;

  /// آخر لقطة محفوظة قبل [date] (تاريخ اليوم الأحدث الذي سبقه)، أو null إن لم
  /// يُقفل يوم قبله.
  Future<AgentCarry?> latestBefore(String date) async {
    final rows = await _db.rawQuery(
      'SELECT d.date AS date, a.agent_carry_out AS carry_out '
      'FROM day_accounts a JOIN days d ON d.id = a.day_id '
      'WHERE d.bakery_id = ? AND d.date < ? AND a.cancelled_at IS NULL '
      'ORDER BY d.date DESC LIMIT 1',
      [bakeryId, date],
    );
    if (rows.isEmpty) {
      return null;
    }
    return AgentCarry(
      date: rows.first['date']! as String,
      carryOut: rows.first['carry_out']! as int,
    );
  }

  /// أقدم يوم مفتوح (غير مقفل) قبل [date]، أو null إن كانت الأيام السابقة كلها مقفلة.
  Future<String?> firstOpenBefore(String date) async {
    final rows = await _db.query(
      'days',
      columns: ['date'],
      where: "bakery_id = ? AND date < ? AND status = 'open'",
      whereArgs: [bakeryId, date],
      orderBy: 'date',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['date']! as String;
  }

  /// يحفظ لقطة حساب [day] ويقفله. الأرقام من [account] (معادلات lib/core)، و
  /// عدد العيش الكلي والقطعية والموزَّع للتوثيق في اللقطة.
  Future<void> closeDay(
    DayRecord day, {
    required DayAccount account,
    required int totalLoaves,
    required int expectedLoaves,
    required int distributedLoaves,
  }) async {
    final earlier = await firstOpenBefore(day.date);
    if (earlier != null) {
      throw StateError('اقفل اليوم $earlier أولاً: الأيام تُقفل بالترتيب');
    }
    final stamp = nowIso();
    await _db.transaction((txn) async {
      final current = await txn.query(
        'days',
        columns: ['status'],
        where: 'id = ?',
        whereArgs: [day.id],
        limit: 1,
      );
      if (current.isEmpty) {
        throw StateError('اليوم غير موجود');
      }
      if (current.first['status'] == 'locked') {
        throw StateError('day is locked');
      }
      await txn.insert('day_accounts', <String, Object?>{
        'id': newId(),
        'day_id': day.id,
        'total_loaves': totalLoaves,
        'expected_loaves': expectedLoaves,
        'distributed_loaves': distributedLoaves,
        'window_loaves': account.windowLoaves,
        'window_revenue': account.windowRevenue,
        'distribution_total': account.distributionTotal,
        'general_expenses': account.generalExpenses,
        'bankaji_required': account.bankajiRequired,
        'bankaji_remitted': account.bankajiRemitted,
        'bankaji_diff': account.bankajiDiff,
        'agent_carry_in': account.agentCarryIn,
        'agent_required': account.agentRequired,
        'agent_remitted': account.agentRemitted,
        'agent_carry_out': account.agentCarryOut,
        'agent_personal_expenses': account.agentPersonalExpenses,
        'device_id': deviceId,
        'created_at': stamp,
        'updated_at': stamp,
      });
      await txn.update(
        'days',
        <String, Object?>{
          'status': 'locked',
          'locked_at': stamp,
          'updated_at': stamp,
          'synced': 0,
          'device_id': deviceId,
        },
        where: 'id = ?',
        whereArgs: [day.id],
      );
    });
  }
}
