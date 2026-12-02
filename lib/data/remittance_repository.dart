import 'package:sqflite/sqflite.dart';

import 'util.dart';

/// طريقة التوريد: نقداً أو تحويل بنكي (يحتاج رقم العملية).
enum RemittanceMethod { cash, bank }

/// صاحب التوريدة: البنكجي (من وردية الشباك) أو الوكيل لصاحب المخبز.
enum RemittanceRole { bankaji, agent }

/// أكبر طول لرقم العملية.
const int maxReferenceLength = 40;

/// توريدة محفوظة ليوم.
class RemittanceRow {
  const RemittanceRow({
    required this.amount,
    required this.method,
    this.referenceNo,
    this.receiptImagePath,
  });

  final int amount;
  final RemittanceMethod method;

  /// رقم عملية التحويل (للتحويل البنكي فقط).
  final String? referenceNo;

  /// مسار صورة إشعار التحويل على الجهاز (للتحويل البنكي فقط).
  final String? receiptImagePath;
}

/// التوريدات اليومية (جدول `remittances`): توريدة واحدة لكل يوم ولكل صاحب.
///
/// التحويل البنكي يحتاج رقم العملية أو صورة الإشعار (أحدهما على الأقل، كما يشترط
/// المخطط). لا حذف فعلي، ولا UPSERT: يُحدَّث الصف إن وُجد وإلا يُضاف. اليوم المقفل للقراءة فقط: أي كتابة عليه ترفعها القاعدة نفسها.
class RemittanceRepository {
  RemittanceRepository(
    this._db, {
    required this.bakeryId,
    required this.deviceId,
  });

  final Database _db;
  final String bakeryId;
  final String deviceId;

  /// توريدة اليوم، أو null إن لم تُسجَّل بعد.
  Future<RemittanceRow?> forDay(String dayId, RemittanceRole role) async {
    final rows = await _db.query(
      'remittances',
      columns: ['amount', 'method', 'reference_no', 'receipt_image_path'],
      where: 'day_id = ? AND role = ? AND cancelled_at IS NULL',
      whereArgs: [dayId, role.name],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.first;
    return RemittanceRow(
      amount: row['amount']! as int,
      method: row['method'] == 'bank' ? RemittanceMethod.bank : RemittanceMethod.cash,
      referenceNo: row['reference_no'] as String?,
      receiptImagePath: row['receipt_image_path'] as String?,
    );
  }

  /// يسجّل توريدة اليوم (يعدّل الموجودة أو يضيف). المبلغ صفر أو أكثر، والتحويل
  /// البنكي يحتاج رقم عملية أو صورة إشعار [receiptImagePath]. النقد يمسحهما.
  Future<void> save(
    String dayId,
    RemittanceRole role, {
    required int amount,
    required RemittanceMethod method,
    String? referenceNo,
    String? receiptImagePath,
  }) async {
    if (amount < 0) {
      throw ArgumentError('المبلغ لا يكون سالباً');
    }
    final reference = referenceNo?.trim();
    final hasReference = reference != null && reference.isNotEmpty;
    final receipt = receiptImagePath?.trim();
    final hasReceipt = receipt != null && receipt.isNotEmpty;
    if (method == RemittanceMethod.bank) {
      if (!hasReference && !hasReceipt) {
        throw ArgumentError('اكتب رقم العملية أو أرفق صورة الإشعار');
      }
      if (hasReference && reference.length > maxReferenceLength) {
        throw ArgumentError('رقم العملية أطول من $maxReferenceLength حرفاً');
      }
    }
    final stamp = nowIso();
    final values = <String, Object?>{
      'amount': amount,
      'method': method.name,
      'reference_no': method == RemittanceMethod.bank && hasReference ? reference : null,
      'receipt_image_path': method == RemittanceMethod.bank && hasReceipt ? receipt : null,
      'cancelled_at': null,
      'updated_at': stamp,
      'synced': 0,
      'device_id': deviceId,
    };
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'remittances',
        values,
        where: 'day_id = ? AND role = ?',
        whereArgs: [dayId, role.name],
      );
      if (updated == 0) {
        await txn.insert('remittances', <String, Object?>{
          'id': newId(),
          'day_id': dayId,
          'role': role.name,
          ...values,
          'created_at': stamp,
        });
      }
    });
  }
}
