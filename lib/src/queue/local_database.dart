import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class LocalDatabase {
  LocalDatabase({this.filename = 'telegram_backup.db'});

  final String filename;
  Database? _database;

  Future<Database> get instance async {
    if (_database != null) {
      return _database!;
    }

    final directory = await getApplicationDocumentsDirectory();
    final dbPath = path.join(directory.path, filename);

    _database = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (Database db, int version) async {
        await db.execute('''
          CREATE TABLE upload_jobs (
            id TEXT PRIMARY KEY,
            local_id TEXT NOT NULL,
            uri TEXT NOT NULL,
            media_type TEXT NOT NULL,
            size_bytes INTEGER NOT NULL,
            created_at_ms INTEGER NOT NULL,
            sha256 TEXT NOT NULL,
            status TEXT NOT NULL,
            retries INTEGER NOT NULL DEFAULT 0,
            remote_chat_id INTEGER,
            remote_message_id INTEGER,
            error_code TEXT,
            next_attempt_at_ms INTEGER,
            updated_at_ms INTEGER NOT NULL
          );
        ''');

        await db.execute('''
          CREATE UNIQUE INDEX idx_upload_jobs_local_id
          ON upload_jobs(local_id);
        ''');

        await db.execute('''
          CREATE INDEX idx_upload_jobs_dedupe
          ON upload_jobs(sha256, size_bytes, created_at_ms);
        ''');

        await db.execute('''
          CREATE INDEX idx_upload_jobs_status_retry
          ON upload_jobs(status, next_attempt_at_ms, updated_at_ms);
        ''');
      },
    );

    return _database!;
  }

  Future<void> close() async {
    final Database? db = _database;
    if (db == null) {
      return;
    }
    await db.close();
    _database = null;
  }
}
