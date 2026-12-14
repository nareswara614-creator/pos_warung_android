import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

  static Future<void> restoreBackup(AppDatabase db, File backupFile) async {
    if (!await backupFile.exists() || await backupFile.length() < 16) {
      throw StateError('File backup tidak valid atau kosong.');
    }

    final handle = await backupFile.open();
    final header = await handle.read(16);
    await handle.close();
    if (utf8.decode(header, allowMalformed: true) != 'SQLite format 3\\u0000') {
      throw StateError('File yang dipilih bukan database SQLite POS Warung.');
    }

    final documents = await getApplicationDocumentsDirectory();
    final databaseFile = File(p.join(documents.path, _databaseName));
    final temporaryFile = File('${databaseFile.path}.restore');
    final previousFile = File('${databaseFile.path}.pre-restore');

    // Stage the selected backup before rotating local backups. This also keeps
    // the source safe when the user selected one of the oldest local backups.
    if (await temporaryFile.exists()) await temporaryFile.delete();
    await backupFile.copy(temporaryFile.path);
    if (await temporaryFile.length() != await backupFile.length()) {
      await temporaryFile.delete();
      throw StateError('Salinan backup tidak lengkap. Database aktif tidak diubah.');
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
      if (await previousFile.exists()) await previousFile.delete();
    } catch (error) {
      // Roll back the file replacement if installing the staged backup fails.
      if (!await databaseFile.exists() && await previousFile.exists()) {
        await previousFile.rename(databaseFile.path);
      }
      // The database connection has been closed; restart so a fresh connection
      // is created against whichever database file was preserved.
      SystemNavigator.pop();
      exit(0);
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
