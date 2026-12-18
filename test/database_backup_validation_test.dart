import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:pos_warung_android/db/database_restore_recovery.dart';
import 'package:pos_warung_android/features/settings/database_backup_service.dart';

void main() {
  late Directory tempDirectory;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('pos-backup-validation-');
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  Future<File> createDatabase(
    String name, {
    int version = 9,
    bool includePosTables = true,
  }) async {
    final file = File('${tempDirectory.path}/$name');
    final database = sqlite.sqlite3.open(file.path);
    try {
      database.execute('PRAGMA user_version = $version');
      if (includePosTables) {
        database.execute('CREATE TABLE products (id INTEGER PRIMARY KEY, name TEXT NOT NULL)');
        database.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY, invoice_code TEXT NOT NULL)');
        database.execute('CREATE TABLE transaction_items (id INTEGER PRIMARY KEY, transaction_id INTEGER NOT NULL, product_id INTEGER NOT NULL)');
      } else {
        database.execute('CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT)');
      }
    } finally {
      database.dispose();
    }
    return file;
  }

  group('DatabaseBackupService.validateBackupDatabase', () {
    test('accepts an intact POS database with supported schema', () async {
      final file = await createDatabase('valid.sqlite');

      expect(
        () => DatabaseBackupService.validateBackupDatabase(file),
        returnsNormally,
      );
    });

    test('rejects a corrupt or truncated database file', () async {
      final file = File('${tempDirectory.path}/corrupt.sqlite');
      await file.writeAsString('SQLite format 3\u0000broken');

      expect(
        () => DatabaseBackupService.validateBackupDatabase(file),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects a SQLite database without the POS core tables', () async {
      final file = await createDatabase('not-pos.sqlite', includePosTables: false);

      expect(
        () => DatabaseBackupService.validateBackupDatabase(file),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects a database schema version newer than the app supports', () async {
      final file = await createDatabase('future-version.sqlite', version: 10);

      expect(
        () => DatabaseBackupService.validateBackupDatabase(file),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects a database with an unset schema version', () async {
      final file = await createDatabase('unset-version.sqlite', version: 0);

      expect(
        () => DatabaseBackupService.validateBackupDatabase(file),
        throwsA(isA<StateError>()),
      );
    });
  });
  group('DatabaseRestoreRecovery', () {
    test('restores the previous database after an interrupted replacement', () async {
      final previous = await createDatabase('active.sqlite.pre-restore');
      final active = File('${tempDirectory.path}/active.sqlite');
      final staged = File('${tempDirectory.path}/active.sqlite.restore');

      await DatabaseRestoreRecovery.recover(
        databaseFile: active,
        temporaryFile: staged,
        previousFile: previous,
      );

      expect(await active.exists(), isTrue);
      expect(await previous.exists(), isFalse);
      expect(
        () => DatabaseBackupService.validateBackupDatabase(active),
        returnsNormally,
      );
    });

    test('installs a valid staged backup when no previous database exists', () async {
      final staged = await createDatabase('active.sqlite.restore');
      final active = File('${tempDirectory.path}/active.sqlite');
      final previous = File('${tempDirectory.path}/active.sqlite.pre-restore');
      final wal = File('${active.path}-wal');
      final shm = File('${active.path}-shm');
      await wal.writeAsString('orphaned wal');
      await shm.writeAsString('orphaned shm');

      await DatabaseRestoreRecovery.recover(
        databaseFile: active,
        temporaryFile: staged,
        previousFile: previous,
      );

      expect(await active.exists(), isTrue);
      expect(await staged.exists(), isFalse);
      expect(await wal.exists(), isFalse);
      expect(await shm.exists(), isFalse);
      expect(
        () => DatabaseBackupService.validateBackupDatabase(active),
        returnsNormally,
      );
    });

    test('prefers the previous database over a staged replacement', () async {
      final previous = await createDatabase('active.sqlite.pre-restore');
      final staged = await createDatabase('active.sqlite.restore');
      final active = File('${tempDirectory.path}/active.sqlite');

      await DatabaseRestoreRecovery.recover(
        databaseFile: active,
        temporaryFile: staged,
        previousFile: previous,
      );

      expect(await active.exists(), isTrue);
      expect(await staged.exists(), isTrue);
      expect(await previous.exists(), isFalse);
    });

    test('does not install an invalid staged database', () async {
      final staged = File('${tempDirectory.path}/active.sqlite.restore');
      await staged.writeAsString('not a database');
      final active = File('${tempDirectory.path}/active.sqlite');
      final previous = File('${tempDirectory.path}/active.sqlite.pre-restore');

      await expectLater(
        DatabaseRestoreRecovery.recover(
          databaseFile: active,
          temporaryFile: staged,
          previousFile: previous,
        ),
        throwsA(isA<StateError>()),
      );
      expect(await active.exists(), isFalse);
    });
  });

}
