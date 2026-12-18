import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../db/app_database.dart';

class DatabaseBackupService {
  static const _databaseName = 'pos_warung_lite.sqlite';
  static const _storageChannel = MethodChannel('pos_warung/device_storage');

  static Future<File> createBackup(AppDatabase db) async {
    final documents = await getApplicationDocumentsDirectory();
    final source = File(p.join(documents.path, _databaseName));
    if (!await source.exists()) {
      throw StateError('Database POS Warung tidak ditemukan.');
    }

    final backupDirectory = Directory(p.join(documents.path, 'backups'));
    await backupDirectory.create(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final destination = File(
      p.join(backupDirectory.path, 'pos-warung-backup-$stamp.sqlite'),
    );
    final escapedPath = destination.path.replaceAll("'", "''");

    // VACUUM INTO membuat salinan SQLite yang konsisten tanpa menyalin file WAL terpisah.
    await db.customStatement("VACUUM INTO '$escapedPath'");
    await _keepLatestBackups(backupDirectory, keep: 3);
    return destination;
  }

  static void validateBackupDatabase(File file) {
    sqlite.Database? database;
    try {
      database = sqlite.sqlite3.open(file.path, mode: sqlite.OpenMode.readOnly);
      final integrity = database.select('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.first[0] != 'ok') {
        throw StateError('Integritas database backup tidak lolos pemeriksaan.');
      }

      final versionRows = database.select('PRAGMA user_version');
      final version = versionRows.isEmpty ? 0 : versionRows.first[0] as int;
      if (version < 1 || version > 9) {
        throw StateError('Versi database backup tidak didukung.');
      }

      final tables = database
          .select("SELECT name FROM sqlite_master WHERE type = 'table'")
          .map((row) => row['name'] as String)
          .toSet();
      const requiredColumns = <String, Set<String>>{
        'products': {'id', 'name'},
        'transactions': {'id', 'invoice_code'},
        'transaction_items': {'id', 'transaction_id', 'product_id'},
      };
      for (final entry in requiredColumns.entries) {
        if (!tables.contains(entry.key)) {
          throw StateError('Backup bukan database POS Warung: tabel inti tidak ditemukan.');
        }
        final columns = database
            .select('PRAGMA table_info("${entry.key}")')
            .map((row) => row['name'] as String)
            .toSet();
        if (!columns.containsAll(entry.value)) {
          throw StateError('Struktur tabel inti backup tidak sesuai.');
        }
      }
    } on StateError {
      rethrow;
    } catch (_) {
      throw StateError('Database backup rusak atau tidak dapat dibaca.');
    } finally {
      database?.dispose();
    }
  }

  static Future<void> restoreBackup(AppDatabase db, File backupFile) async {
    if (!await backupFile.exists() || await backupFile.length() < 16) {
      throw StateError('File backup tidak valid atau kosong.');
    }

    final handle = await backupFile.open();
    final header = await handle.read(16);
    await handle.close();
    if (utf8.decode(header, allowMalformed: true) != 'SQLite format 3\u0000') {
      throw StateError('File yang dipilih bukan database SQLite POS Warung.');
    }

    final documents = await getApplicationDocumentsDirectory();
    final databaseFile = File(p.join(documents.path, _databaseName));
    final temporaryFile = File('${databaseFile.path}.restore');
    final previousFile = File('${databaseFile.path}.pre-restore');

    validateBackupDatabase(backupFile);

    // Stage the selected backup before rotating local backups. This also keeps
    // the source safe when the user selected one of the oldest local backups.
    if (await temporaryFile.exists()) await temporaryFile.delete();
    await backupFile.copy(temporaryFile.path);
    if (await temporaryFile.length() != await backupFile.length()) {
      await temporaryFile.delete();
      throw StateError('Salinan backup tidak lengkap. Database aktif tidak diubah.');
    }
    try {
      validateBackupDatabase(temporaryFile);
    } catch (_) {
      await temporaryFile.delete();
      rethrow;
    }

    // Keep a fresh snapshot of the active database before closing its connection.
    await createBackup(db);
    await db.close();

    try {
      if (await previousFile.exists()) await previousFile.delete();
      if (await databaseFile.exists()) {
        await databaseFile.rename(previousFile.path);
      }

      final walFile = File('${databaseFile.path}-wal');
      final shmFile = File('${databaseFile.path}-shm');
      if (await walFile.exists()) await walFile.delete();
      if (await shmFile.exists()) await shmFile.delete();

      await temporaryFile.rename(databaseFile.path);
    } catch (_) {
      // Roll back the file replacement if installing the staged backup fails.
      if (!await databaseFile.exists() && await previousFile.exists()) {
        await previousFile.rename(databaseFile.path);
      }
      // The database connection has been closed; restart so a fresh connection
      // is created against whichever database file was preserved.
      SystemNavigator.pop();
      exit(0);
    }

    // Cleanup must not turn a successful restore into a reported replacement
    // failure: the new database is already active at this point.
    try {
      if (await previousFile.exists()) await previousFile.delete();
    } catch (_) {
      // Keep the previous snapshot if storage cleanup is temporarily blocked.
    }

    SystemNavigator.pop();
    exit(0);
  }

  static Future<int> directorySize(Directory directory) async {
    if (!await directory.exists()) return 0;
    var total = 0;
    await for (final entity in directory.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {
          // Abaikan file yang sedang tidak dapat dibaca.
        }
      }
    }
    return total;
  }

  static Future<int> availableBytes() async {
    try {
      return await _storageChannel.invokeMethod<int>('getAvailableBytes') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> _keepLatestBackups(
    Directory directory, {
    required int keep,
  }) async {
    final files = <File>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith('.sqlite')) {
        files.add(entity);
      }
    }
    files.sort((a, b) => b.path.compareTo(a.path));
    for (final oldFile in files.skip(keep)) {
      await oldFile.delete();
    }
  }
}
