import 'dart:io';

import 'package:sqlite3/sqlite3.dart' as sqlite;

/// Recovers a database replacement interrupted by process termination.
class DatabaseRestoreRecovery {
  static Future<void> recover({
    required File databaseFile,
    required File temporaryFile,
    required File previousFile,
  }) async {
    if (await databaseFile.exists()) return;

    if (await previousFile.exists()) {
      _validate(previousFile);
      await previousFile.rename(databaseFile.path);
      return;
    }

    if (await temporaryFile.exists()) {
      _validate(temporaryFile);

      // A staged database may be installed only when there is no previous
      // database to recover. Remove orphaned sidecar files so SQLite cannot
      // associate a stale WAL/SHM pair with the staged database.
      final walFile = File('${databaseFile.path}-wal');
      final shmFile = File('${databaseFile.path}-shm');
      if (await walFile.exists()) await walFile.delete();
      if (await shmFile.exists()) await shmFile.delete();

      await temporaryFile.rename(databaseFile.path);
    }
  }

  static void _validate(File file) {
    sqlite.Database? database;
    try {
      database = sqlite.sqlite3.open(file.path, mode: sqlite.OpenMode.readOnly);
      final integrity = database.select('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.first[0] != 'ok') {
        throw StateError('Database pemulihan tidak lolos pemeriksaan integritas.');
      }
      final versionRows = database.select('PRAGMA user_version');
      final version = versionRows.isEmpty ? 0 : versionRows.first[0] as int;
      if (version < 1 || version > 9) {
        throw StateError('Versi database pemulihan tidak didukung.');
      }
      final tables = database
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((row) => row['name'] as String)
          .toSet();
      const required = <String, Set<String>>{
        'products': {'id', 'name'},
        'transactions': {'id', 'invoice_code'},
        'transaction_items': {'id', 'transaction_id', 'product_id'},
      };
      for (final entry in required.entries) {
        if (!tables.contains(entry.key)) {
          throw StateError('Database pemulihan tidak memiliki tabel POS inti.');
        }
        final columns = database
            .select('PRAGMA table_info("${entry.key}")')
            .map((row) => row['name'] as String)
            .toSet();
        if (!columns.containsAll(entry.value)) {
          throw StateError('Struktur database pemulihan tidak sesuai.');
        }
      }
    } catch (_) {
      throw StateError('Database cadangan pemulihan rusak atau tidak valid.');
    } finally {
      database?.dispose();
    }
  }
}
