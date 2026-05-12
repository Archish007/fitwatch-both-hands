import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('sensor_data.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 4,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );
  }

  // Handle migration logic
  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      // Logic for older versions (Transition to split tables)
      await db.execute("DROP TABLE IF EXISTS raw_logs");
      await db.execute("DROP TABLE IF EXISTS device1_logs");
      await db.execute("DROP TABLE IF EXISTS device2_logs");
      await _createDeviceTables(db);
    }

    if (oldVersion == 3) {
      // Add the new column to existing tables without deleting data
      try {
        await db.execute(
            "ALTER TABLE device1_logs ADD COLUMN predicted_activity INTEGER DEFAULT 0");
        await db.execute(
            "ALTER TABLE device2_logs ADD COLUMN predicted_activity INTEGER DEFAULT 0");
      } catch (e) {
        print("Migration Error (Column might already exist): $e");
      }
    }

    // Ensure summary tables exist
    await _createSummaryTables(db);
  }

  Future _createDB(Database db, int version) async {
    await _createDeviceTables(db);
    await _createSummaryTables(db);
  }

  // --- NEW SEPARATE TABLES SCHEMA ---

  Future _createDeviceTables(Database db) async {
    // UPDATED SCHEMA: Added predicted_activity
    const String commonColumns = '''
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      timestamp TEXT NOT NULL,
      activity TEXT,
      battery INTEGER,
      imu_ts INTEGER,
      label INTEGER,
      predicted_activity INTEGER, 
      steps INTEGER,
      dist REAL,
      speed REAL,
      mag REAL,
      ax REAL,
      ay REAL,
      az REAL,
      gx REAL,
      gy REAL,
      gz REAL
    ''';

    // Create Device 1 Table
    await db.execute('''
      CREATE TABLE device1_logs (
        $commonColumns
      )
    ''');

    // Create Device 2 Table
    await db.execute('''
      CREATE TABLE device2_logs (
        $commonColumns
      )
    ''');

    // Create Indices
    await db.execute('CREATE INDEX idx_d1_ts ON device1_logs(timestamp)');
    await db.execute('CREATE INDEX idx_d2_ts ON device2_logs(timestamp)');
  }

  // --- SUMMARIES (Unchanged) ---
  Future _createSummaryTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_summary (
        date TEXT NOT NULL,
        activity TEXT NOT NULL,
        duration INTEGER NOT NULL,
        PRIMARY KEY (date, activity)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS weekly_summary (
        week_id TEXT NOT NULL,
        activity TEXT NOT NULL,
        duration INTEGER NOT NULL,
        PRIMARY KEY (week_id, activity)
      )
    ''');
  }

  Future close() async {
    final db = await instance.database;
    db.close();
  }
}
