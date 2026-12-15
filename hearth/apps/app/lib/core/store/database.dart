// The local database: drift over SQLCipher (package:sqlite3 is built with SQLCipher by the `hooks: user_defines:
// sqlite3: source: sqlcipher` entry in pubspec.yaml). The key comes from the SecureStore; the schema holds the MVP
// data /bootstrap and the live events fill (sync/), with message plaintext only after the Rust core opened it.
//
// Schema v2 (M4 spec §8.3) holds every table the M4 packages need, so no package edits this file; the "writer" note
// on each table says which package's reducer or service writes it. Group keys are no longer stored (v1's GroupKeys
// table is dropped): they stay in memory, as secure.js keeps them, and messages are stored opened.
//
// Regenerate database.g.dart after changing a table: dart run build_runner build (in apps/app).
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/common.dart' as sqlite;

part 'database.g.dart';

/// Small values: this account's id, the server clock offset, the last sync time; `keys.state` (TRUST), `nav.last`
/// (SHELL), `terms.accepted` (TRUST).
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

  /// v2 (LISTS): avatar hash/url, status (online/idle/dnd/invisible), custom status text, bot account.
  TextColumn get avatar => text().nullable()();
  TextColumn get status => text().nullable()();
  TextColumn get customStatus => text().nullable()();
  BoolColumn get bot => boolean().withDefault(const Constant(false))();

  /// The whole row as the server sent it (fields the MVP doesn't model yet).
  TextColumn get json => text().withDefault(const Constant('{}'))();
  @override
  Set<Column> get primaryKey => {id};
}

/// Pinned keys (TrustPolicy's memory across restarts). Kept in v2 for the migration only: TRUST moves pins into
/// KeyStore's stored state (Meta `keys.state`).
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

  /// v2 (LISTS): 'server' or 'group'; icon; rail position.
  TextColumn get kind => text().withDefault(const Constant('server'))();
  TextColumn get icon => text().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  @override
  Set<Column> get primaryKey => {id};
}

class Channels extends Table {
  TextColumn get id => text()();
  TextColumn get serverId => text()();
  TextColumn get name => text()();
  TextColumn get type => text().withDefault(const Constant('text'))();
  IntColumn get position => integer().withDefault(const Constant(0))();

  /// v2 (LISTS): its category, topic, and the rest (permissions, slow mode, timer) as the server sent it.
  TextColumn get categoryId => text().nullable()();
  TextColumn get topic => text().nullable()();
  TextColumn get json => text().withDefault(const Constant('{}'))();
  @override
  Set<Column> get primaryKey => {id};
}

/// v2 (LISTS): channel categories.
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get serverId => text()();
  TextColumn get name => text()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  @override
  Set<Column> get primaryKey => {id};
}

class Members extends Table {
  TextColumn get serverId => text()();
  TextColumn get userId => text()();
  TextColumn get nick => text().nullable()();

  /// v2 (LISTS): role ids (JSON array) and when they joined.
  TextColumn get roles => text().withDefault(const Constant('[]'))();
  IntColumn get joinedAt => integer().nullable()();
  @override
  Set<Column> get primaryKey => {serverId, userId};
}

class Dms extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();

  /// The DM has seen a d3 (post-quantum) message: never write an older format to it again.
  BoolColumn get seenPq => boolean().withDefault(const Constant(false))();
  IntColumn get lastAt => integer().nullable()();

  /// v2 (LISTS): closed locally (the web hides it until a new message); the group's server id (null for 1:1).
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();
  TextColumn get groupId => text().nullable()();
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

  /// v2 (MESSAGES): the cleaned payload (clean_payload JSON), reactions (JSON), the disappearing deadline (server
  /// clock ms), pending (an outgoing message not yet echoed: id `pending-<nonce>`), its nonce, the open state
  /// (ok / failed / unknownFormat, spec §2.4), TRUST's binding flag, and the scheduled flag (`sch`).
  TextColumn get payload => text().nullable()();
  TextColumn get reactions => text().withDefault(const Constant('[]'))();
  IntColumn get expiresAt => integer().nullable()();
  BoolColumn get pending => boolean().withDefault(const Constant(false))();
  TextColumn get nonce => text().nullable()();
  TextColumn get state => text().withDefault(const Constant('ok'))();
  TextColumn get bindingFlag => text().nullable()();
  BoolColumn get sch => boolean().withDefault(const Constant(false))();
  @override
  Set<Column> get primaryKey => {id};
}

/// v2 (MESSAGES): what is waiting to be sent.
class Outbox extends Table {
  TextColumn get nonce => text()();
  TextColumn get conversationId => text()();

  /// 'c' (channel), 'd' (DM), 'edit', 'delete', 'react'.
  TextColumn get kind => text()();
  TextColumn get payload => text()();

  /// queued / sending / failed.
  TextColumn get state => text().withDefault(const Constant('queued'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get error => text().nullable()();
  IntColumn get createdAt => integer()();
  @override
  Set<Column> get primaryKey => {nonce};
}

/// v2 (MESSAGES): resumable uploads (survive a restart).
class Uploads extends Table {
  TextColumn get id => text()();
  TextColumn get localPath => text()();
  IntColumn get size => integer()();
  IntColumn get offset => integer().withDefault(const Constant(0))();
  TextColumn get sha256 => text().nullable()();
  TextColumn get serverId => text().nullable()();

  /// The file's key (base64), as it will go in the message; the database is encrypted.
  TextColumn get key => text().nullable()();
  TextColumn get state => text().withDefault(const Constant('queued'))();
  @override
  Set<Column> get primaryKey => {id};
}

/// v2 (MESSAGES): unsent composer text per conversation.
class Drafts extends Table {
  TextColumn get conversationId => text()();
  TextColumn get draft => text().named('text')();
  TextColumn get replyTo => text().nullable()();
  @override
  Set<Column> get primaryKey => {conversationId};
}

/// v2 (MESSAGES): decrypted attachment copies on disk, within a byte budget.
class FileCache extends Table {
  TextColumn get url => text()();
  TextColumn get path => text()();
  IntColumn get bytes => integer()();
  IntColumn get lastUsed => integer()();
  @override
  Set<Column> get primaryKey => {url};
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

/// v2 (LISTS): notification level per server, channel, DM or group (all / mentions / nothing).
class NotifyPrefs extends Table {
  TextColumn get target => text()();
  TextColumn get level => text()();
  @override
  Set<Column> get primaryKey => {target};
}

/// v2 (TRUST): word-filter lists: the own one (scope 'me', sealed with the vault key) and servers' suggested ones.
class WordFilters extends Table {
  TextColumn get scope => text()();
  TextColumn get sealed => text().nullable()();
  TextColumn get json => text().withDefault(const Constant('[]'))();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();

  /// hide / blur.
  TextColumn get action => text().withDefault(const Constant('hide'))();
  @override
  Set<Column> get primaryKey => {scope};
}

@DriftDatabase(
  tables: [
    Meta,
    Users,
    Pins,
    Servers,
    Channels,
    Categories,
    Members,
    Dms,
    Messages,
    Outbox,
    Uploads,
    Drafts,
    FileCache,
    Relationships,
    ReadStates,
    NotifyPrefs,
    WordFilters,
  ],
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
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) await migrateToV2(m);
    },
  );

  /// v1 -> v2: new columns with their defaults, new tables, and v1's stored group keys dropped (keys are kept in
  /// memory from v2 on; a restart fetches and opens them again from /bootstrap's key states).
  Future<void> migrateToV2(Migrator m) async {
    for (final c in [users.avatar, users.status, users.customStatus, users.bot]) {
      await m.addColumn(users, c);
    }
    for (final c in [servers.kind, servers.icon, servers.position]) {
      await m.addColumn(servers, c);
    }
    for (final c in [channels.categoryId, channels.topic, channels.json]) {
      await m.addColumn(channels, c);
    }
    for (final c in [members.roles, members.joinedAt]) {
      await m.addColumn(members, c);
    }
    for (final c in [dms.hidden, dms.groupId]) {
      await m.addColumn(dms, c);
    }
    for (final c in [
      messages.payload,
      messages.reactions,
      messages.expiresAt,
      messages.pending,
      messages.nonce,
      messages.state,
      messages.bindingFlag,
      messages.sch,
    ]) {
      await m.addColumn(messages, c);
    }
    for (final TableInfo t in [categories, outbox, uploads, drafts, fileCache, notifyPrefs, wordFilters]) {
      await m.createTable(t);
    }
    await customStatement('DROP TABLE IF EXISTS group_keys');
  }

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
