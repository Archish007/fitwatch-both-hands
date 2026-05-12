import 'dart:async';
import 'package:intl/intl.dart';
import 'package:fitwatch/utilities/databaseHelper.dart';
import 'package:sqflite/sqflite.dart';
import 'package:synchronized/synchronized.dart'; // Add this package to pubspec.yaml

class SensorDataRepository {
  static final SensorDataRepository _instance =
      SensorDataRepository._internal(DatabaseHelper.instance);
  factory SensorDataRepository() => _instance;
  SensorDataRepository._internal(this.dbHelper);

  final DatabaseHelper dbHelper;
  final _lock = Lock(); // Mutex for database access

  // --- STREAM CONTROLLERS ---
  final StreamController<List<Map<String, dynamic>>> _controllerDevice1 =
      StreamController.broadcast();

  final StreamController<List<Map<String, dynamic>>> _controllerDevice2 =
      StreamController.broadcast();

  // --- STREAMING LOGIC ---

  Stream<List<Map<String, dynamic>>> getRealtimeDataStream(
      {String tableName = 'device1_logs', int limit = 1000}) {
    // 1. Send the current data immediately (Initial Load)
    getRawData(tableName: tableName, limit: limit).then((data) {
      if (tableName == 'device1_logs') {
        _controllerDevice1.add(data);
      } else {
        _controllerDevice2.add(data);
      }
    });

    // 2. Return the correct stream "Pipe"
    if (tableName == 'device1_logs') {
      return _controllerDevice1.stream;
    } else {
      return _controllerDevice2.stream;
    }
  }

  // --- DUAL DEVICE INSERTION LOGIC ---

  Future<int> insertRawData(String tableName, Map<String, dynamic> data) async {
    final db = await dbHelper.database;
    try {
      final id = await db.insert(tableName, data,
          conflictAlgorithm: ConflictAlgorithm.replace);

      // Notify listeners (Optional: You might want to separate streams for d1/d2)
      // For now, we refresh the view for the table that was just updated
      getRawData(tableName: tableName, limit: 500).then((data) {
        if (tableName == 'device1_logs') {
          _controllerDevice1.add(data);
        } else {
          _controllerDevice2.add(data);
        }
      });

      return id;
    } catch (e) {
      print("DB INSERT ERROR ($tableName): $e");
      return -1;
    }
  }

  Future<void> insertBatch(
      String tableName, List<Map<String, dynamic>> batch) async {
    if (batch.isEmpty) return;

    // Wrap in a lock to prevent "Database is locked" errors
    await _lock.synchronized(() async {
      final db = await dbHelper.database;
      await db.transaction((txn) async {
        final batchOp = txn.batch();
        for (final row in batch) {
          // Ensure your 'row' map here actually contains 'predicted_activity'
          // The map comes directly from HomePage, so it should be correct.
          batchOp.insert(tableName, row,
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batchOp.commit(noResult: true);
      });
    });

    // Notify listeners
    getRawData(tableName: tableName, limit: 500).then((data) {
      if (tableName == 'device1_logs') {
        _controllerDevice1.add(data);
      } else {
        _controllerDevice2.add(data);
      }
    });
  }

  // --- RETRIEVAL LOGIC ---

  Future<List<Map<String, dynamic>>> getRawData({
    String tableName = 'device1_logs', // Default to device 1
    int? beforeId,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 1000,
  }) async {
    final db = await dbHelper.database;

    String where = '1=1';
    List<dynamic> whereArgs = [];

    if (beforeId != null) {
      where += ' AND id < ?';
      whereArgs.add(beforeId);
    }

    if (startDate != null) {
      where += ' AND timestamp >= ?';
      whereArgs.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND timestamp <= ?';
      whereArgs.add(endDate.toIso8601String());
    }

    return await db.query(
      tableName,
      where: where,
      whereArgs: whereArgs,
      orderBy: 'timestamp DESC',
      limit: limit,
    );
  }

  // Fetch data for CSV export within a date range
  Future<List<Map<String, dynamic>>> getDataForExport(
      DateTime start, DateTime end) async {
    final db = await dbHelper.database;

    // 1. Fetch Device 1
    final d1 = await db.query(
      'device1_logs',
      where: 'timestamp >= ? AND timestamp <= ?',
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
      orderBy: 'timestamp ASC',
    );

    // 2. Fetch Device 2
    final d2 = await db.query(
      'device2_logs',
      where: 'timestamp >= ? AND timestamp <= ?',
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
      orderBy: 'timestamp ASC',
    );

    // 3. Label and Merge (Simple approach)
    // For a cleaner CSV, you usually export two separate files,
    // or you can return a combined list here.
    List<Map<String, dynamic>> combined = [];

    for (var row in d1) {
      final newMap = Map<String, dynamic>.from(row);
      newMap['device'] = 'Device_1';
      combined.add(newMap);
    }
    for (var row in d2) {
      final newMap = Map<String, dynamic>.from(row);
      newMap['device'] = 'Device_2';
      combined.add(newMap);
    }

    // Sort combined list by timestamp
    combined.sort((a, b) => a['timestamp'].compareTo(b['timestamp']));

    return combined;
  }

  Future<Map<String, Duration>> getTodayActivityDuration(
      {String tableName = 'device1_logs'}) async {
    final db = await dbHelper.database;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);

    final todayData = await db.query(
      tableName,
      columns: ['timestamp', 'activity'],
      where: 'timestamp >= ?',
      whereArgs: [todayStart.toIso8601String()],
      orderBy: 'timestamp ASC',
    );

    final durations = <String, Duration>{
      "walking": Duration.zero,
      "walking_upstairs": Duration.zero,
      "walking_downstairs": Duration.zero,
      "sitting": Duration.zero,
      "standing": Duration.zero,
      "laying": Duration.zero,
    };

    const gapThreshold = Duration(seconds: 2);

    String? currentActivity;
    DateTime? segmentStartTime;
    DateTime? lastTimestamp;

    for (final entry in todayData) {
      final entryActivity = entry['activity']?.toString().toLowerCase();
      if (entryActivity == null || !durations.containsKey(entryActivity))
        continue;

      final entryTime = DateTime.parse(entry['timestamp'].toString());

      if (currentActivity == null) {
        currentActivity = entryActivity;
        segmentStartTime = entryTime;
      } else if (entryActivity != currentActivity ||
          (lastTimestamp != null &&
              entryTime.difference(lastTimestamp) > gapThreshold)) {
        if (segmentStartTime != null && lastTimestamp != null) {
          final duration = lastTimestamp.difference(segmentStartTime);
          if (duration.inSeconds > 0) {
            durations[currentActivity] = durations[currentActivity]! + duration;
          }
        }
        currentActivity = entryActivity;
        segmentStartTime = entryTime;
      }
      lastTimestamp = entryTime;
    }

    if (currentActivity != null &&
        segmentStartTime != null &&
        lastTimestamp != null) {
      final duration = lastTimestamp.difference(segmentStartTime);
      if (duration.inSeconds > 0) {
        durations[currentActivity] = durations[currentActivity]! + duration;
      }
    }

    return durations;
  }

  // --- PRESERVED DEBUGGING FUNCTION ---

  Future<void> printAllTableContents() async {
    final db = await dbHelper.database;

    // Get all table names (excluding system tables)
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%';",
    );

    for (final table in tables) {
      final tableName = table['name'];
      final data = await db.query(tableName.toString());

      print('\n===== TABLE: $tableName =====');
      for (var row in data) {
        print(row);
      }
    }
  }

  // --- ANALYTICS & SUMMARIES (Compatible with Dual Device) ---
  // Note: Analytics still rely on the 'activity' column which is shared/merged
  // in the raw_logs table.

  Future<void> updateDailySummary(
      String date, String activity, int duration) async {
    final db = await dbHelper.database;

    await db.rawInsert('''
      INSERT OR REPLACE INTO daily_summary (date, activity, duration)
      VALUES (?, ?, COALESCE((SELECT duration FROM daily_summary WHERE date = ? AND activity = ?), 0) + ?)
    ''', [date, activity, date, activity, duration]);
  }

  // Preserved: Get weekly data (from daily summaries)
  Future<List<Map<String, dynamic>>> getWeeklyData() async {
    final db = await dbHelper.database;

    // Get last 7 days of daily summaries
    final sevenDaysAgo = DateTime.now().subtract(Duration(days: 7));

    return await db.query(
      'daily_summary',
      where: 'date >= ?',
      whereArgs: [sevenDaysAgo.toIso8601String()],
    );
  }

  Future<void> updateWeeklySummary(
      String weekId, String activity, int duration) async {
    final db = await dbHelper.database;

    await db.rawInsert('''
      INSERT OR REPLACE INTO weekly_summary (week_id, activity, duration)
      VALUES (?, ?, COALESCE((SELECT duration FROM weekly_summary WHERE week_id = ? AND activity = ?), 0) + ?)
    ''', [weekId, activity, weekId, activity, duration]);
  }

  Future<void> cleanupOldData() async {
    final db = await dbHelper.database;

    // Delete daily summaries older than 7 days
    final sevenDaysAgo = DateTime.now().subtract(Duration(days: 7));
    await db.delete(
      'daily_summary',
      where: 'date < ?',
      whereArgs: [sevenDaysAgo.toIso8601String()],
    );

    // Delete weekly summaries older than 4 weeks
    final fourWeeksAgo = DateTime.now().subtract(Duration(days: 28));
    await db.delete(
      'weekly_summary',
      where: 'week_id < ?',
      whereArgs: [getWeekId(fourWeeksAgo)],
    );
  }

  String getWeekId(DateTime date) {
    final year = date.year;
    final weekNumber =
        ((date.difference(DateTime(year, 1, 1)).inDays) / 7).floor() + 1;
    return '$year-W${weekNumber.toString().padLeft(2, '0')}';
  }

  // --- ROLLING SUMMARIES ---

  Future<Map<String, Map<String, int>>> getRolling7DaysActivitySummary() async {
    final db = await dbHelper.database;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final List<DateTime> last7Days = List.generate(
      7,
      (i) => today.subtract(Duration(days: 6 - i)),
    );

    final List<String> dateStrings =
        last7Days.map((d) => DateFormat('yyyy-MM-dd').format(d)).toList();

    final result = await db.query(
      'daily_summary',
      where: 'date IN (${List.filled(dateStrings.length, '?').join(',')})',
      whereArgs: dateStrings,
    );

    final activities = [
      'WALKING',
      'WALKING_UPSTAIRS',
      'WALKING_DOWNSTAIRS',
      'SITTING',
      'STANDING',
      'LAYING',
    ];

    final Map<String, Map<String, int>> summary = {};

    for (int i = 0; i < last7Days.length; i++) {
      final date = dateStrings[i];
      final weekday = DateFormat('EEE').format(last7Days[i]);

      summary[weekday] = {for (var a in activities) a: 0};

      final dayEntries = result.where((row) => row['date'] == date);

      for (final row in dayEntries) {
        final activity = row['activity']?.toString();
        final duration = row['duration'] is int
            ? row['duration'] as int
            : int.tryParse(row['duration'].toString()) ?? 0;

        if (activity != null && summary[weekday]!.containsKey(activity)) {
          summary[weekday]![activity] = duration;
        }
      }
    }

    return summary;
  }

  Future<Map<String, Map<String, int>>> getLast4WeeksActivitySummary() async {
    final db = await dbHelper.database;
    final List<Map<String, dynamic>> result = await db.query(
      'weekly_summary',
      orderBy: 'week_id ASC',
    );

    final Map<String, Map<String, int>> summary = {};

    const allActivities = [
      'walking',
      'walking_upstairs',
      'walking_downstairs',
      'sitting',
      'standing',
      'laying',
    ];

    for (final row in result) {
      final weekId = row['week_id'] as String;
      final activity = row['activity']?.toString().toLowerCase() ?? 'unknown';
      final duration = row['duration'] as int;

      summary.putIfAbsent(
          weekId, () => {for (var act in allActivities) act: 0});

      if (summary[weekId]!.containsKey(activity)) {
        summary[weekId]![activity] = duration;
      }
    }

    return summary;
  }
}
