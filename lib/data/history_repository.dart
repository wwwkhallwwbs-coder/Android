import 'package:sqflite/sqflite.dart';

import '../core/accounting.dart';
import 'util.dart';

/// يوم مقفل كما حُفظ: تاريخه وعيشه ولقطة حسابه (جدول `day_accounts`).
class ClosedDay {
  const ClosedDay({
    required this.dayId,
    required this.date,
    required this.totalLoaves,
    required this.expectedLoaves,
    required this.distributedLoaves,
    required this.account,
  });

  final String dayId;
  final String date;
  final int totalLoaves;
  final int expectedLoaves;
  final int distributedLoaves;
  final DayAccount account;

  DayFigures get figures => DayFigures(totalLoaves: totalLoaves, account: account);
}

/// حالة طلب تعديل يوم مقفل.
enum EditRequestStatus {
  pending,
  approved,
  rejected,
  applied;

  static EditRequestStatus parse(String value) {
    return EditRequestStatus.values.firstWhere(
      (status) => status.name == value,
      orElse: () => EditRequestStatus.pending,
    );
  }
}

/// طلب تعديل يوم مقفل (جدول `edit_requests`).
class EditRequestRow {
  const EditRequestRow({
    required this.id,
    required this.dayId,
    required this.date,
    required this.reason,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String dayId;

  /// تاريخ اليوم المطلوب تعديله.
  final String date;
  final String reason;
  final EditRequestStatus status;
  final String createdAt;
}

/// قراءة الأيام المقفلة (للمراجعة فقط) وتسجيل طلبات تعديلها.
///
/// لا يكتب هذا المستودع في الأيام ولا في لقطاتها: الأيام المقفلة للقراءة فقط. يكتب
/// فقط صفاً جديداً في `edit_requests` بحالة «معلّق». وفي النسخة 1 لا يُعتمد طلب
/// ولا يُفتح يوم (الموافقة تحتاج جهازين)، فيبقى الطلب معلّقاً. لا حذف فعلي.
class HistoryRepository {
  HistoryRepository(
    this._db, {
    required this.bakeryId,
    required this.agentId,
    required this.deviceId,
  });

  final Database _db;
  final String bakeryId;
  final String agentId;
  final String deviceId;

  /// الشهور التي فيها أيام مقفلة (`YYYY-MM`)، من الأحدث إلى الأقدم.
  Future<List<String>> months() async {
    final rows = await _db.rawQuery(
      'SELECT DISTINCT substr(d.date, 1, 7) AS month '
      'FROM day_accounts a JOIN days d ON d.id = a.day_id '
      'WHERE d.bakery_id = ? AND a.cancelled_at IS NULL '
      'ORDER BY month DESC',
      [bakeryId],
    );
    return [for (final row in rows) row['month']! as String];
  }

  /// الأيام المقفلة في [month] (`YYYY-MM`)، الأحدث أولاً كما في التصميم.
  Future<List<ClosedDay>> closedDays(String month) async {
    final rows = await _db.rawQuery(
      'SELECT d.id AS day_id, d.date AS date, a.total_loaves AS total_loaves, '
      'a.expected_loaves AS expected_loaves, a.distributed_loaves AS distributed_loaves, '
      'a.window_loaves AS window_loaves, a.window_revenue AS window_revenue, '
      'a.distribution_total AS distribution_total, a.general_expenses AS general_expenses, '
      'a.bankaji_required AS bankaji_required, a.bankaji_remitted AS bankaji_remitted, '
      'a.bankaji_diff AS bankaji_diff, a.agent_carry_in AS agent_carry_in, '
      'a.agent_required AS agent_required, a.agent_remitted AS agent_remitted, '
      'a.agent_carry_out AS agent_carry_out, '
      'a.agent_personal_expenses AS agent_personal_expenses '
      'FROM day_accounts a JOIN days d ON d.id = a.day_id '
      'WHERE d.bakery_id = ? AND substr(d.date, 1, 7) = ? AND a.cancelled_at IS NULL '
      'ORDER BY d.date DESC',
      [bakeryId, month],
    );
    return [for (final row in rows) _closedDay(row)];
  }

  ClosedDay _closedDay(Map<String, Object?> row) {
    int number(String key) => row[key]! as int;
    return ClosedDay(
      dayId: row['day_id']! as String,
      date: row['date']! as String,
      totalLoaves: number('total_loaves'),
      expectedLoaves: number('expected_loaves'),
      distributedLoaves: number('distributed_loaves'),
      account: DayAccount(
        windowLoaves: number('window_loaves'),
        windowRevenue: number('window_revenue'),
        distributionTotal: number('distribution_total'),
        generalExpenses: number('general_expenses'),
        bankajiRequired: number('bankaji_required'),
        bankajiRemitted: number('bankaji_remitted'),
        bankajiDiff: number('bankaji_diff'),
        agentCarryIn: number('agent_carry_in'),
        agentPersonalExpenses: number('agent_personal_expenses'),
        agentRequired: number('agent_required'),
        agentRemitted: number('agent_remitted'),
        agentCarryOut: number('agent_carry_out'),
      ),
    );
  }

  /// يسجّل طلب تعديل [dayId] بحالة «معلّق».
  ///
  /// يرفض: سبباً فارغاً، ويوماً غير موجود في هذا المخبز، ويوماً غير مقفل (يُعدَّل
  /// مباشرة)، ويوماً له طلب معلّق (لا يتكرر).
  Future<void> requestEdit({required String dayId, required String reason}) async {
    final text = reason.trim();
    if (text.isEmpty) {
      throw ArgumentError('اكتب سبب التعديل');
    }
    final stamp = nowIso();
    await _db.transaction((txn) async {
      final found = await txn.query(
        'days',
        columns: ['status'],
        where: 'id = ? AND bakery_id = ?',
        whereArgs: [dayId, bakeryId],
        limit: 1,
      );
      if (found.isEmpty) {
        throw StateError('اليوم غير موجود');
      }
      if (found.first['status'] != 'locked') {
        throw StateError('هذا اليوم غير مقفل: عدّله مباشرة');
      }
      final pending = await txn.query(
        'edit_requests',
        columns: ['id'],
        where: "day_id = ? AND status = 'pending'",
        whereArgs: [dayId],
        limit: 1,
      );
      if (pending.isNotEmpty) {
        throw StateError('يوجد طلب معلّق لهذا اليوم');
      }
      await txn.insert('edit_requests', <String, Object?>{
        'id': newId(),
        'day_id': dayId,
        'agent_id': agentId,
        'requested_by': 'agent',
        'reason': text,
        'status': 'pending',
        'device_id': deviceId,
        'created_at': stamp,
        'updated_at': stamp,
        'synced': 0,
      });
    });
  }

  /// طلبات التعديل في هذا المخبز، الأحدث أولاً.
  Future<List<EditRequestRow>> requests() async {
    final rows = await _db.rawQuery(
      'SELECT r.id AS id, r.day_id AS day_id, d.date AS date, r.reason AS reason, '
      'r.status AS status, r.created_at AS created_at '
      'FROM edit_requests r JOIN days d ON d.id = r.day_id '
      'WHERE d.bakery_id = ? '
      'ORDER BY r.created_at DESC, r.rowid DESC',
      [bakeryId],
    );
    return [
      for (final row in rows)
        EditRequestRow(
          id: row['id']! as String,
          dayId: row['day_id']! as String,
          date: row['date']! as String,
          reason: row['reason']! as String,
          status: EditRequestStatus.parse(row['status']! as String),
          createdAt: row['created_at']! as String,
        ),
    ];
  }
}
