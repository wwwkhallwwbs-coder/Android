import 'package:sqflite/sqflite.dart';

import '../core/accounting.dart';
import 'models.dart';
import 'settings_repository.dart';
import 'util.dart';

/// أكبر عدد عجنات في اليوم (حماية من رقم خاطئ).
const int maxBatchesPerDay = 100;

/// أحجام العجنات المسموحة في المخطط (كجم).
const List<double> allowedBatchSizesKg = <double>[25, 37.5, 50];

/// المخزون اليومي (الدقيق والخميرة والغاز) والعجنات.
///
/// الدقيق يُخزَّن بالكيلو، والخميرة والغاز بالوحدة. «الموجود أول اليوم» يأخذه
/// التطبيق تلقائياً من متبقي آخر يوم سابق كانت له حركة ([ensureDay])، ويبقى
/// تابعاً له كلما تغيّر متبقي ذلك اليوم، فلا يكتبه الوكيل إلا في أول يوم. وإن عدّ
/// الوكيل المتبقي الفعلي ([setCounted]) فهو الذي ينتقل بدل المحسوب.
/// «المستخدم» من الدقيق = مجموع (حجم العجنة × عددها)، و«المستخدم» من الخميرة =
/// عدد العجنات × الخميرة لكل عجنة (من الإعدادات)، ويُحدَّثان مع كل تغيير في العجنات. لا حذف فعلي. اليوم المقفل للقراءة فقط: أي كتابة عليه ترفعها
/// القاعدة نفسها (DatabaseException من الـ triggers).
class StockRepository {
  StockRepository(
    this._db, {
    required this.bakeryId,
    required this.deviceId,
  });

  final Database _db;
  final String bakeryId;
  final String deviceId;

  static const Map<StockItem, String> _codes = <StockItem, String>{
    StockItem.flour: 'flour',
    StockItem.yeast: 'yeast',
    StockItem.gas: 'gas',
  };

  static const Map<StockField, String> _columns = <StockField, String>{
    StockField.opening: 'opening',
    StockField.incoming: 'incoming',
    StockField.outgoing: 'outgoing',
    StockField.used: 'used',
  };

  /// صفوف اليوم الفعالة بترتيب الدقيق فالخميرة فالغاز (الناقص منها لا يظهر).
  Future<List<StockLine>> lines(String dayId) async {
    final rows = await _db.query(
      'stock_daily',
      columns: ['item', 'opening', 'incoming', 'outgoing', 'used', 'counted'],
      where: 'day_id = ? AND cancelled_at IS NULL',
      whereArgs: [dayId],
    );
    final byItem = <StockItem, StockLine>{};
    for (final row in rows) {
      final item = _itemOf(row['item']! as String);
      byItem[item] = StockLine(
        item: item,
        opening: _num(row['opening']),
        incoming: _num(row['incoming']),
        outgoing: _num(row['outgoing']),
        used: _num(row['used']),
        counted: row['counted'] == null ? null : _num(row['counted']),
      );
    }
    return <StockLine>[
      for (final item in StockItem.values)
        if (byItem[item] != null) byItem[item]!,
    ];
  }

  /// ينشئ صفوف المخزون الناقصة لليوم المفتوح، ويُحدّث «الموجود أول اليوم» من
  /// متبقي آخر يوم سابق كانت له حركة في الصنف نفسه. يرجع الأصناف التي أُخذ
  /// موجودها من يوم سابق (لا يكتبها الوكيل)، وغيرها يكتبه الوكيل (أول يوم).
  /// لا يُستدعى لليوم المقفل (القاعدة ترفض الإضافة إليه).
  Future<Set<StockItem>> ensureDay(DayRecord day) async {
    final stamp = nowIso();
    final carried = <StockItem>{};
    await _db.transaction((txn) async {
      final batches = await _batches(txn, day.id);
      final kneaded = kneadedFlourKg(batches);
      final yeastUsed = yeastUsedPacks(
        batches: totalBatchCount(batches),
        perBatch: await _yeastPerBatch(txn),
      );
      for (final item in StockItem.values) {
        final code = _codes[item]!;
        final previous = await _previousClosing(txn, code, day.date);
        if (previous != null) {
          carried.add(item);
        }
        final existing = await txn.query(
          'stock_daily',
          columns: ['id', 'opening', 'used'],
          where: 'day_id = ? AND item = ?',
          whereArgs: [day.id, code],
          limit: 1,
        );
        if (existing.isEmpty) {
          var used = 0.0;
          if (item == StockItem.flour) {
            used = kneaded;
          } else if (item == StockItem.yeast) {
            used = yeastUsed;
          }
          await txn.insert('stock_daily', {
            'id': newId(),
            'day_id': day.id,
            'item': code,
            'opening': previous ?? 0.0,
            'incoming': 0.0,
            'outgoing': 0.0,
            'used': used,
            'device_id': deviceId,
            'created_at': stamp,
            'updated_at': stamp,
          });
          continue;
        }
        // الخميرة المستخدمة مشتقة دائماً من العجنات والإعدادات، فتُحدَّث إن تغيّر أحدهما.
        final changes = <String, Object?>{};
        if (previous != null && _num(existing.first['opening']) != previous) {
          changes['opening'] = previous;
        }
        if (item == StockItem.yeast && _num(existing.first['used']) != yeastUsed) {
          changes['used'] = yeastUsed;
        }
        if (changes.isNotEmpty) {
          await txn.update(
            'stock_daily',
            {
              ...changes,
              'cancelled_at': null,
              'updated_at': stamp,
              'synced': 0,
              'device_id': deviceId,
            },
            where: 'day_id = ? AND item = ?',
            whereArgs: [day.id, code],
          );
        }
      }
    });
    return carried;
  }

  /// يكتب خانة من صف المخزون (الصف يُنشأ إن لم يوجد).
  Future<void> setField(
    String dayId,
    StockItem item,
    StockField field,
    double value,
  ) async {
    if (value < 0 || value.isNaN || value.isInfinite) {
      throw ArgumentError.value(value, 'value', 'الكمية لا تكون سالبة');
    }
    final stamp = nowIso();
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'stock_daily',
        {
          _columns[field]!: value,
          'cancelled_at': null,
          'updated_at': stamp,
          'synced': 0,
          'device_id': deviceId,
        },
        where: 'day_id = ? AND item = ?',
        whereArgs: [dayId, _codes[item]],
      );
      if (updated == 0) {
        await txn.insert('stock_daily', {
          'id': newId(),
          'day_id': dayId,
          'item': _codes[item],
          'opening': 0.0,
          'incoming': 0.0,
          'outgoing': 0.0,
          'used': 0.0,
          _columns[field]!: value,
          'device_id': deviceId,
          'created_at': stamp,
          'updated_at': stamp,
        });
      }
    });
  }

  /// يكتب المتبقي الفعلي الذي عدّه الوكيل لصنف في يوم، أو يمسحه بـ null (لم يعدّ).
  /// الصفر عدٌّ صحيح (لم يبق شيء)، وليس «لم يعدّ».
  Future<void> setCounted(String dayId, StockItem item, double? value) async {
    if (value != null && (value < 0 || value.isNaN || value.isInfinite)) {
      throw ArgumentError.value(value, 'value', 'الكمية لا تكون سالبة');
    }
    final stamp = nowIso();
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'stock_daily',
        {
          'counted': value,
          'cancelled_at': null,
          'updated_at': stamp,
          'synced': 0,
          'device_id': deviceId,
        },
        where: 'day_id = ? AND item = ?',
        whereArgs: [dayId, _codes[item]],
      );
      if (updated == 0 && value != null) {
        await txn.insert('stock_daily', {
          'id': newId(),
          'day_id': dayId,
          'item': _codes[item],
          'opening': 0.0,
          'incoming': 0.0,
          'outgoing': 0.0,
          'used': 0.0,
          'counted': value,
          'device_id': deviceId,
          'created_at': stamp,
          'updated_at': stamp,
        });
      }
    });
  }

  /// عجنات اليوم الفعالة (الأكبر حجماً أولاً).
  Future<List<BatchLine>> batches(String dayId) => _batches(_db, dayId);

  /// يضبط عدد عجنات حجم [sizeKg] في اليوم. الصفر يلغي ذلك الحجم. ويُحدَّث
  /// «المستخدم» من الدقيق ليساوي مجموع العجنات.
  Future<void> setBatchCount(String dayId, double sizeKg, int count) async {
    _checkSize(sizeKg);
    if (count < 0 || count > maxBatchesPerDay) {
      throw ArgumentError.value(
        count,
        'count',
        'عدد العجنات من 0 إلى $maxBatchesPerDay',
      );
    }
    final stamp = nowIso();
    await _db.transaction((txn) async {
      await _writeBatches(txn, dayId, sizeKg, count, stamp);
      await _syncFlourUsed(txn, dayId, stamp);
      await _syncYeastUsed(txn, dayId, stamp);
    });
  }

  /// يغيّر حجم العجنة الثابت: يحوّل عدد عجنات [fromKg] إلى [toKg] ويلغي الأولى.
  Future<void> moveBatches(String dayId, double fromKg, double toKg) async {
    _checkSize(fromKg);
    _checkSize(toKg);
    if (fromKg == toKg) {
      return;
    }
    final stamp = nowIso();
    await _db.transaction((txn) async {
      final current = (await _batches(txn, dayId))
          .where((line) => line.sizeKg == fromKg)
          .toList();
      if (current.isEmpty) {
        return;
      }
      final count = current.single.count;
      await _writeBatches(txn, dayId, fromKg, 0, stamp);
      await _writeBatches(txn, dayId, toKg, count, stamp);
      await _syncFlourUsed(txn, dayId, stamp);
      await _syncYeastUsed(txn, dayId, stamp);
    });
  }

  Future<List<BatchLine>> _batches(DatabaseExecutor db, String dayId) async {
    final rows = await db.query(
      'kneading_batches',
      columns: ['size_kg', 'batches'],
      where: 'day_id = ? AND cancelled_at IS NULL',
      whereArgs: [dayId],
      orderBy: 'size_kg DESC',
    );
    return rows
        .map(
          (row) => BatchLine(
            sizeKg: _num(row['size_kg']),
            count: row['batches']! as int,
          ),
        )
        .toList();
  }

  /// تحديث ثم إضافة (بلا UPSERT). الصفر يلغي الصف دون حذفه.
  Future<void> _writeBatches(
    DatabaseExecutor txn,
    String dayId,
    double sizeKg,
    int count,
    String stamp,
  ) async {
    if (count == 0) {
      await txn.update(
        'kneading_batches',
        {
          'cancelled_at': stamp,
          'updated_at': stamp,
          'synced': 0,
          'device_id': deviceId,
        },
        where: 'day_id = ? AND size_kg = ? AND cancelled_at IS NULL',
        whereArgs: [dayId, sizeKg],
      );
      return;
    }
    final updated = await txn.update(
      'kneading_batches',
      {
        'batches': count,
        'cancelled_at': null,
        'updated_at': stamp,
        'synced': 0,
        'device_id': deviceId,
      },
      where: 'day_id = ? AND size_kg = ?',
      whereArgs: [dayId, sizeKg],
    );
    if (updated == 0) {
      await txn.insert('kneading_batches', {
        'id': newId(),
        'day_id': dayId,
        'size_kg': sizeKg,
        'batches': count,
        'device_id': deviceId,
        'created_at': stamp,
        'updated_at': stamp,
      });
    }
  }

  Future<double> _kneadedKg(DatabaseExecutor db, String dayId) async {
    return kneadedFlourKg(await _batches(db, dayId));
  }

  /// «المستخدم» من الدقيق = مجموع العجنات (إن وُجد صف الدقيق لليوم).
  Future<void> _syncFlourUsed(
    DatabaseExecutor txn,
    String dayId,
    String stamp,
  ) async {
    final kneaded = await _kneadedKg(txn, dayId);
    await txn.update(
      'stock_daily',
      {
        'used': kneaded,
        'updated_at': stamp,
        'synced': 0,
        'device_id': deviceId,
      },
      where: 'day_id = ? AND item = ?',
      whereArgs: [dayId, _codes[StockItem.flour]],
    );
  }

  /// «المستخدم» من الخميرة = عدد العجنات × الخميرة لكل عجنة (إن وُجد صف الخميرة لليوم).
  Future<void> _syncYeastUsed(
    DatabaseExecutor txn,
    String dayId,
    String stamp,
  ) async {
    final used = yeastUsedPacks(
      batches: totalBatchCount(await _batches(txn, dayId)),
      perBatch: await _yeastPerBatch(txn),
    );
    await txn.update(
      'stock_daily',
      {
        'used': used,
        'updated_at': stamp,
        'synced': 0,
        'device_id': deviceId,
      },
      where: 'day_id = ? AND item = ?',
      whereArgs: [dayId, _codes[StockItem.yeast]],
    );
  }

  /// الخميرة لكل عجنة: من الإعدادات، وإلا تتبع حجم العجنة المحفوظ (انظر [yeastPerBatchOf]).
  Future<double> _yeastPerBatch(DatabaseExecutor txn) async {
    final settings = SettingsRepository(txn, bakeryId: bakeryId, deviceId: deviceId);
    return yeastPerBatchOf(
      stored: await settings.getDouble(SettingKeys.yeastPerBatch),
      batchKg: await settings.getDouble(SettingKeys.batchSizeKg),
    );
  }

  /// متبقي [code] في آخر يوم سابق لـ [date] كانت له حركة في هذا الصنف، أو null.
  /// هو المتبقي الفعلي الذي عدّه الوكيل إن وُجد، وإلا المتبقي المحسوب.
  /// صف كله أصفار (فُتحت شاشته ولم يُكتب فيه شيء) لا يُعدّ يوماً سابقاً، فلا
  /// يفرض صفراً على الموجود أول اليوم.
  Future<double?> _previousClosing(
    DatabaseExecutor txn,
    String code,
    String date,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT COALESCE(s.counted, s.opening + s.incoming - s.outgoing - s.used) AS closing '
      'FROM stock_daily s JOIN days d ON d.id = s.day_id '
      'WHERE d.bakery_id = ? AND d.date < ? AND s.item = ? '
      'AND s.cancelled_at IS NULL '
      'AND (s.opening <> 0 OR s.incoming <> 0 OR s.outgoing <> 0 OR s.used <> 0 '
      'OR s.counted IS NOT NULL) '
      'ORDER BY d.date DESC LIMIT 1',
      [bakeryId, date, code],
    );
    return rows.isEmpty ? null : _num(rows.first['closing']);
  }

  void _checkSize(double sizeKg) {
    if (!allowedBatchSizesKg.contains(sizeKg)) {
      throw ArgumentError.value(sizeKg, 'sizeKg', 'حجم العجنة 25 أو 37.5 أو 50 كجم');
    }
  }

  StockItem _itemOf(String code) =>
      _codes.entries.firstWhere((entry) => entry.value == code).key;

  double _num(Object? value) => (value! as num).toDouble();
}
