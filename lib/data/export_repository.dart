import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// جداول لا تُصدَّر: هوية الجهاز (فيها بصمة التفعيل) وحالة المزامنة.
const Set<String> exportSkippedTables = <String>{'device', 'sync_state', 'sync_conflicts'};

/// أعمدة ملف CSV: (العنوان العربي، عمود `day_accounts` أو `date`).
const List<(String, String)> exportCsvColumns = <(String, String)>[
  ('التاريخ', 'date'),
  ('إجمالي العيش', 'total_loaves'),
  ('المتوقع', 'expected_loaves'),
  ('الموزع', 'distributed_loaves'),
  ('عيش الشباك', 'window_loaves'),
  ('إيراد الشباك', 'window_revenue'),
  ('مبيعات التوزيع', 'distribution_total'),
  ('المصروفات العامة', 'general_expenses'),
  ('مطلوب من البنكجي', 'bankaji_required'),
  ('ورّد البنكجي', 'bankaji_remitted'),
  ('فرق البنكجي', 'bankaji_diff'),
  ('المرحّل من أمس', 'agent_carry_in'),
  ('مصروفات الوكيل الشخصية', 'agent_personal_expenses'),
  ('مطلوب من الوكيل', 'agent_required'),
  ('ورّد الوكيل', 'agent_remitted'),
  ('المرحّل لغد', 'agent_carry_out'),
];

/// ملفا التصدير: نسخة كاملة JSON، وحسابات الأيام المقفلة CSV.
class ExportBundle {
  const ExportBundle({
    required this.json,
    required this.csv,
    required this.closedDays,
    required this.rows,
  });

  /// كل جداول البيانات (ما عدا [exportSkippedTables]) بصيغة JSON.
  final String json;

  /// حسابات الأيام المقفلة، يُفتح في Excel (UTF-8 مع BOM لتظهر العربية سليمة).
  final String csv;

  /// عدد الأيام المقفلة في الـ CSV.
  final int closedDays;

  /// عدد الصفوف في الـ JSON كله.
  final int rows;
}

/// صيغة ملف النسخة الكاملة. الإضافة فقط داخل الرقم نفسه (حقول أو جداول أو أعمدة
/// جديدة)، وأي حذف أو تغيير معنى يرفع الرقم. انظر docs/EXPORT_FORMAT.md: هذا ما
/// يقرؤه استيراد نسخة المالك والسحابة لاحقاً.
const int exportFormatVersion = 1;

/// يجهّز نسخة من بيانات المخبز لنقلها: للقراءة فقط، ويعمل في أي حالة للترخيص
/// (حتى بعد انتهاء الاشتراك). لا يكتب شيئاً في القاعدة.
class ExportRepository {
  ExportRepository(this._db, {required this.bakeryId});

  final Database _db;
  final String bakeryId;

  Future<ExportBundle> build({required DateTime now, required String appVersion}) async {
    final names = await _db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    final tables = <String, List<Map<String, Object?>>>{};
    final counts = <String, int>{};
    var rows = 0;
    for (final entry in names) {
      final name = entry['name']! as String;
      if (exportSkippedTables.contains(name)) {
        continue;
      }
      final data = await _db.rawQuery('SELECT * FROM "$name"');
      tables[name] = [for (final row in data) Map<String, Object?>.of(row)];
      counts[name] = data.length;
      rows += data.length;
    }
    final document = <String, Object?>{
      'app': 'مخبزك',
      'format': 'makhbazak-backup',
      'formatVersion': exportFormatVersion,
      'appVersion': appVersion,
      'schemaVersion': await _schemaVersion(),
      'exportedAt': now.toUtc().toIso8601String(),
      'note': 'صور إشعارات التحويل لا تُصدَّر، وإنما مساراتها على الجهاز فقط.',
      'identity': await _identity(),
      'counts': counts,
      'tables': tables,
    };
    final json = const JsonEncoder.withIndent(' ').convert(document);
    final csvRows = await _closedDayRows();
    return ExportBundle(
      json: json,
      csv: _csv(csvRows),
      closedDays: csvRows.length,
      rows: rows,
    );
  }

  Future<int> _schemaVersion() async {
    final rows = await _db.rawQuery('PRAGMA user_version');
    return rows.first['user_version']! as int;
  }

  /// من أين جاءت النسخة: الجهاز والدور والمخبز والوكيل (بلا بصمة التفعيل).
  /// يعرفها المستورد ليربط البيانات بحساب المالك دون تخمين.
  Future<Map<String, Object?>?> _identity() async {
    final rows = await _db.rawQuery(
      'SELECT id, role, bakery_id, agent_id, activated_at FROM device LIMIT 1',
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.first;
    return <String, Object?>{
      'deviceId': row['id'],
      'role': row['role'],
      'bakeryId': row['bakery_id'],
      'agentId': row['agent_id'],
      'activatedAt': row['activated_at'],
    };
  }

  Future<List<Map<String, Object?>>> _closedDayRows() {
    return _db.rawQuery(
      'SELECT d.date AS date, a.total_loaves, a.expected_loaves, a.distributed_loaves, '
      'a.window_loaves, a.window_revenue, a.distribution_total, a.general_expenses, '
      'a.bankaji_required, a.bankaji_remitted, a.bankaji_diff, a.agent_carry_in, '
      'a.agent_personal_expenses, a.agent_required, a.agent_remitted, a.agent_carry_out '
      'FROM day_accounts a JOIN days d ON d.id = a.day_id '
      'WHERE d.bakery_id = ? AND a.cancelled_at IS NULL ORDER BY d.date',
      [bakeryId],
    );
  }

  String _csv(List<Map<String, Object?>> rows) {
    final out = StringBuffer('﻿');
    out.write('${exportCsvColumns.map((c) => _field(c.$1)).join(',')}\r\n');
    for (final row in rows) {
      out.write('${exportCsvColumns.map((c) => _field(row[c.$2])).join(',')}\r\n');
    }
    return out.toString();
  }

  /// خانة CSV: النص الذي فيه فاصلة أو علامة اقتباس أو سطر جديد يُحاط بعلامات اقتباس.
  String _field(Object? value) {
    final text = value?.toString() ?? '';
    if (text.contains(',') || text.contains('"') || text.contains('\n') || text.contains('\r')) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }
}
