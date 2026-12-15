// The local database: drift over SQLCipher (package:sqlite3 is built with SQLCipher by the `hooks: user_defines:
// sqlite3: source: sqlcipher` entry in pubspec.yaml). The key comes from the SecureStore; the schema holds the MVP
// data /bootstrap and the live events fill (sync/), with message plaintext only after the Rust core opened it.
//
// Regenerate database.g.dart after changing a table: dart run build_runner build (in apps/app).
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/common.dart' as sqlite;

part 'database.g.dart';

/// Small values: this account's id, the server clock offset, the last sync time.
class Meta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column> get primaryKey => {key};
}

class Users extends Table {
  TextColumn get id => text()();
  TextColumn get username => text().withDefault(const Constant(''))();
  TextColumn get displayName => text().nullable()();
  TextColumn get publicKey => text().nullable()();
  TextColumn get signPublicKey => text().nullable()();

  /// The post-quantum key's fingerprint the server lists (`pq`).
  TextColumn get pq => text().nullable()();
  TextColumn get presence => text().nullable()();

  /// The whole row as the server sent it (fields the MVP doesn't model yet).
  TextColumn get json => text().withDefault(const Constant('{}'))();
  @override
  Set<Column> get primaryKey => {id};
}

/// Pinned keys (TrustPolicy's memory across restarts).
class Pins extends Table {
  TextColumn get userId => text()();
  TextColumn get publicKey => text()();
  TextColumn get signPublicKey => text().nullable()();
  @override
  Set<Column> get primaryKey => {userId};
}

class Servers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get ownerId => text().nullable()();
  IntColumn get keyEpoch => integer().withDefault(const Constant(0))();
  TextColumn get json => text().withDefault(const Constant('{}'))();
  @override
  Set<Column> get primaryKey => {id};
}

class Channels extends Table {
  TextColumn get id => text()();
  TextColumn get serverId => text()();
  TextColumn get name => text()();
  TextColumn get type => text().withDefault(const Constant('text'))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  @override
  Set<Column> get primaryKey => {id};
}

class Members extends Table {
  TextColumn get serverId => text()();
  TextColumn get userId => text()();
  TextColumn get nick => text().nullable()();
  @override
  Set<Column> get primaryKey => {serverId, userId};
}

class Dms extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();

  /// The DM has seen a d3 (post-quantum) message: never write an older format to it again.
  BoolColumn get seenPq => boolean().withDefault(const Constant(false))();
  IntColumn get lastAt => integer().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Channel and DM messages. [conversationId] is the channel's or the DM's id.
class Messages extends Table {
  TextColumn get id => text()();
  TextColumn get conversationId => text()();

  /// 'c' (channel) or 'd' (DM).
  TextColumn get kind => text()();
  TextColumn get serverId => text().nullable()();
  TextColumn get authorId => text()();
  TextColumn get ciphertext => text()();
  IntColumn get epoch => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get editedAt => integer().nullable()();
  TextColumn get replyTo => text().nullable()();
  TextColumn get threadId => text().nullable()();

  /// The opened payload's text, once decrypted.
  TextColumn get body => text().nullable()();

  /// The format it was opened as (c2, d3, d2, ...), and whether its signature and binding checked out.
  TextColumn get format => text().nullable()();
  BoolColumn get verified => boolean().withDefault(const Constant(false))();
  @override
  Set<Column> get primaryKey => {id};
}

/// Server (group) keys this account could open, per epoch. The database itself is encrypted; the identity keys that
/// open new ones stay in the SecureStore.
class GroupKeys extends Table {
  TextColumn get serverId => text()();
  IntColumn get epoch => integer()();
  BlobColumn get raw => blob()();
  TextColumn get wrapperId => text()();
  @override
  Set<Column> get primaryKey => {serverId, epoch};
}

class Relationships extends Table {
  TextColumn get userId => text()();
  TextColumn get type => text()();
  @override
  Set<Column> get primaryKey => {userId};
}

/// Read state per conversation (read:update).
class ReadStates extends Table {
  TextColumn get conversationId => text()();
  TextColumn get lastReadId => text().nullable()();
  IntColumn get unread => integer().withDefault(const Constant(0))();
  IntColumn get mentions => integer().withDefault(const Constant(0))();
  @override
  Set<Column> get primaryKey => {conversationId};
}

@DriftDatabase(
  tables: [Meta, Users, Pins, Servers, Channels, Members, Dms, Messages, GroupKeys, Relationships, ReadStates],
)
class CindrlyDatabase extends _$CindrlyDatabase {
  CindrlyDatabase(super.e);

  /// An encrypted database file, keyed with [key] (32 bytes from the SecureStore).
  factory CindrlyDatabase.open(File file, Uint8List key) =>
      CindrlyDatabase(NativeDatabase(file, setup: (db) => keyDatabase(db, key)));

  /// An in-memory database (tests); with [key], keyed like a file one so the SQLCipher path is exercised.
  factory CindrlyDatabase.memory([Uint8List? key]) =>
      CindrlyDatabase(NativeDatabase.memory(setup: key == null ? null : (db) => keyDatabase(db, key)));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(onCreate: (m) => m.createAll());

  Future<String?> getMeta(String key) async =>
      (await (select(meta)..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setMeta(String key, String value) => into(meta).insertOnConflictUpdate(MetaData(key: key, value: value));

  /// Signing out: every row goes (decrypted messages, group keys, pins, users). Closing the database and deleting
  /// its file is the opener's part (Account.onSignedOut).
  Future<void> wipe() => transaction(() async {
    for (final t in allTables) {
      await delete(t).go();
    }
  });
}

/// SQLCipher's raw-key form: no passphrase stretching (the key is already 32 random bytes), then a check that it
/// took (plain SQLite would ignore the pragma; cipher_version is empty there).
void keyDatabase(sqlite.CommonDatabase db, Uint8List key) {
  final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  db.execute("PRAGMA key = \"x'$hex'\";");
  final v = db.select('PRAGMA cipher_version;');
  if (v.isEmpty) throw StateError('the database library is not SQLCipher');
}
