// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $MetaTable extends Meta with TableInfo<$MetaTable, MetaData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MetaTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'meta';
  @override
  VerificationContext validateIntegrity(Insertable<MetaData> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(_keyMeta, key.isAcceptableOrUnknown(data['key']!, _keyMeta));
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(_valueMeta, value.isAcceptableOrUnknown(data['value']!, _valueMeta));
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  MetaData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MetaData(
      key: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}key'])!,
      value: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}value'])!,
    );
  }

  @override
  $MetaTable createAlias(String alias) {
    return $MetaTable(attachedDatabase, alias);
  }
}

class MetaData extends DataClass implements Insertable<MetaData> {
  final String key;
  final String value;
  const MetaData({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  MetaCompanion toCompanion(bool nullToAbsent) {
    return MetaCompanion(key: Value(key), value: Value(value));
  }

  factory MetaData.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MetaData(key: serializer.fromJson<String>(json['key']), value: serializer.fromJson<String>(json['value']));
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'key': serializer.toJson<String>(key), 'value': serializer.toJson<String>(value)};
  }

  MetaData copyWith({String? key, String? value}) => MetaData(key: key ?? this.key, value: value ?? this.value);
  MetaData copyWithCompanion(MetaCompanion data) {
    return MetaData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MetaData(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is MetaData && other.key == this.key && other.value == this.value);
}

class MetaCompanion extends UpdateCompanion<MetaData> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const MetaCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MetaCompanion.insert({required String key, required String value, this.rowid = const Value.absent()})
    : key = Value(key),
      value = Value(value);
  static Insertable<MetaData> custom({Expression<String>? key, Expression<String>? value, Expression<int>? rowid}) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MetaCompanion copyWith({Value<String>? key, Value<String>? value, Value<int>? rowid}) {
    return MetaCompanion(key: key ?? this.key, value: value ?? this.value, rowid: rowid ?? this.rowid);
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MetaCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $UsersTable extends Users with TableInfo<$UsersTable, User> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UsersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _usernameMeta = const VerificationMeta('username');
  @override
  late final GeneratedColumn<String> username = GeneratedColumn<String>(
    'username',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta('displayName');
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _publicKeyMeta = const VerificationMeta('publicKey');
  @override
  late final GeneratedColumn<String> publicKey = GeneratedColumn<String>(
    'public_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _signPublicKeyMeta = const VerificationMeta('signPublicKey');
  @override
  late final GeneratedColumn<String> signPublicKey = GeneratedColumn<String>(
    'sign_public_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pqMeta = const VerificationMeta('pq');
  @override
  late final GeneratedColumn<String> pq = GeneratedColumn<String>(
    'pq',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _presenceMeta = const VerificationMeta('presence');
  @override
  late final GeneratedColumn<String> presence = GeneratedColumn<String>(
    'presence',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  @override
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  @override
  List<GeneratedColumn> get $columns => [id, username, displayName, publicKey, signPublicKey, pq, presence, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'users';
  @override
  VerificationContext validateIntegrity(Insertable<User> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('username')) {
      context.handle(_usernameMeta, username.isAcceptableOrUnknown(data['username']!, _usernameMeta));
    }
    if (data.containsKey('display_name')) {
      context.handle(_displayNameMeta, displayName.isAcceptableOrUnknown(data['display_name']!, _displayNameMeta));
    }
    if (data.containsKey('public_key')) {
      context.handle(_publicKeyMeta, publicKey.isAcceptableOrUnknown(data['public_key']!, _publicKeyMeta));
    }
    if (data.containsKey('sign_public_key')) {
      context.handle(
        _signPublicKeyMeta,
        signPublicKey.isAcceptableOrUnknown(data['sign_public_key']!, _signPublicKeyMeta),
      );
    }
    if (data.containsKey('pq')) {
      context.handle(_pqMeta, pq.isAcceptableOrUnknown(data['pq']!, _pqMeta));
    }
    if (data.containsKey('presence')) {
      context.handle(_presenceMeta, presence.isAcceptableOrUnknown(data['presence']!, _presenceMeta));
    }
    if (data.containsKey('json')) {
      context.handle(_jsonMeta, json.isAcceptableOrUnknown(data['json']!, _jsonMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  User map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return User(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      username: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}username'])!,
      displayName: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}display_name']),
      publicKey: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}public_key']),
      signPublicKey: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}sign_public_key']),
      pq: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}pq']),
      presence: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}presence']),
      json: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}json'])!,
    );
  }

  @override
  $UsersTable createAlias(String alias) {
    return $UsersTable(attachedDatabase, alias);
  }
}

class User extends DataClass implements Insertable<User> {
  final String id;
  final String username;
  final String? displayName;
  final String? publicKey;
  final String? signPublicKey;

  /// The post-quantum key's fingerprint the server lists (`pq`).
  final String? pq;
  final String? presence;

  /// The whole row as the server sent it (fields the MVP doesn't model yet).
  final String json;
  const User({
    required this.id,
    required this.username,
    this.displayName,
    this.publicKey,
    this.signPublicKey,
    this.pq,
    this.presence,
    required this.json,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['username'] = Variable<String>(username);
    if (!nullToAbsent || displayName != null) {
      map['display_name'] = Variable<String>(displayName);
    }
    if (!nullToAbsent || publicKey != null) {
      map['public_key'] = Variable<String>(publicKey);
    }
    if (!nullToAbsent || signPublicKey != null) {
      map['sign_public_key'] = Variable<String>(signPublicKey);
    }
    if (!nullToAbsent || pq != null) {
      map['pq'] = Variable<String>(pq);
    }
    if (!nullToAbsent || presence != null) {
      map['presence'] = Variable<String>(presence);
    }
    map['json'] = Variable<String>(json);
    return map;
  }

  UsersCompanion toCompanion(bool nullToAbsent) {
    return UsersCompanion(
      id: Value(id),
      username: Value(username),
      displayName: displayName == null && nullToAbsent ? const Value.absent() : Value(displayName),
      publicKey: publicKey == null && nullToAbsent ? const Value.absent() : Value(publicKey),
      signPublicKey: signPublicKey == null && nullToAbsent ? const Value.absent() : Value(signPublicKey),
      pq: pq == null && nullToAbsent ? const Value.absent() : Value(pq),
      presence: presence == null && nullToAbsent ? const Value.absent() : Value(presence),
      json: Value(json),
    );
  }

  factory User.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return User(
      id: serializer.fromJson<String>(json['id']),
      username: serializer.fromJson<String>(json['username']),
      displayName: serializer.fromJson<String?>(json['displayName']),
      publicKey: serializer.fromJson<String?>(json['publicKey']),
      signPublicKey: serializer.fromJson<String?>(json['signPublicKey']),
      pq: serializer.fromJson<String?>(json['pq']),
      presence: serializer.fromJson<String?>(json['presence']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'username': serializer.toJson<String>(username),
      'displayName': serializer.toJson<String?>(displayName),
      'publicKey': serializer.toJson<String?>(publicKey),
      'signPublicKey': serializer.toJson<String?>(signPublicKey),
      'pq': serializer.toJson<String?>(pq),
      'presence': serializer.toJson<String?>(presence),
      'json': serializer.toJson<String>(json),
    };
  }

  User copyWith({
    String? id,
    String? username,
    Value<String?> displayName = const Value.absent(),
    Value<String?> publicKey = const Value.absent(),
    Value<String?> signPublicKey = const Value.absent(),
    Value<String?> pq = const Value.absent(),
    Value<String?> presence = const Value.absent(),
    String? json,
  }) => User(
    id: id ?? this.id,
    username: username ?? this.username,
    displayName: displayName.present ? displayName.value : this.displayName,
    publicKey: publicKey.present ? publicKey.value : this.publicKey,
    signPublicKey: signPublicKey.present ? signPublicKey.value : this.signPublicKey,
    pq: pq.present ? pq.value : this.pq,
    presence: presence.present ? presence.value : this.presence,
    json: json ?? this.json,
  );
  User copyWithCompanion(UsersCompanion data) {
    return User(
      id: data.id.present ? data.id.value : this.id,
      username: data.username.present ? data.username.value : this.username,
      displayName: data.displayName.present ? data.displayName.value : this.displayName,
      publicKey: data.publicKey.present ? data.publicKey.value : this.publicKey,
      signPublicKey: data.signPublicKey.present ? data.signPublicKey.value : this.signPublicKey,
      pq: data.pq.present ? data.pq.value : this.pq,
      presence: data.presence.present ? data.presence.value : this.presence,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('User(')
          ..write('id: $id, ')
          ..write('username: $username, ')
          ..write('displayName: $displayName, ')
          ..write('publicKey: $publicKey, ')
          ..write('signPublicKey: $signPublicKey, ')
          ..write('pq: $pq, ')
          ..write('presence: $presence, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, username, displayName, publicKey, signPublicKey, pq, presence, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is User &&
          other.id == this.id &&
          other.username == this.username &&
          other.displayName == this.displayName &&
          other.publicKey == this.publicKey &&
          other.signPublicKey == this.signPublicKey &&
          other.pq == this.pq &&
          other.presence == this.presence &&
          other.json == this.json);
}

class UsersCompanion extends UpdateCompanion<User> {
  final Value<String> id;
  final Value<String> username;
  final Value<String?> displayName;
  final Value<String?> publicKey;
  final Value<String?> signPublicKey;
  final Value<String?> pq;
  final Value<String?> presence;
  final Value<String> json;
  final Value<int> rowid;
  const UsersCompanion({
    this.id = const Value.absent(),
    this.username = const Value.absent(),
    this.displayName = const Value.absent(),
    this.publicKey = const Value.absent(),
    this.signPublicKey = const Value.absent(),
    this.pq = const Value.absent(),
    this.presence = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UsersCompanion.insert({
    required String id,
    this.username = const Value.absent(),
    this.displayName = const Value.absent(),
    this.publicKey = const Value.absent(),
    this.signPublicKey = const Value.absent(),
    this.pq = const Value.absent(),
    this.presence = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id);
  static Insertable<User> custom({
    Expression<String>? id,
    Expression<String>? username,
    Expression<String>? displayName,
    Expression<String>? publicKey,
    Expression<String>? signPublicKey,
    Expression<String>? pq,
    Expression<String>? presence,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (username != null) 'username': username,
      if (displayName != null) 'display_name': displayName,
      if (publicKey != null) 'public_key': publicKey,
      if (signPublicKey != null) 'sign_public_key': signPublicKey,
      if (pq != null) 'pq': pq,
      if (presence != null) 'presence': presence,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UsersCompanion copyWith({
    Value<String>? id,
    Value<String>? username,
    Value<String?>? displayName,
    Value<String?>? publicKey,
    Value<String?>? signPublicKey,
    Value<String?>? pq,
    Value<String?>? presence,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return UsersCompanion(
      id: id ?? this.id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      publicKey: publicKey ?? this.publicKey,
      signPublicKey: signPublicKey ?? this.signPublicKey,
      pq: pq ?? this.pq,
      presence: presence ?? this.presence,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (username.present) {
      map['username'] = Variable<String>(username.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (publicKey.present) {
      map['public_key'] = Variable<String>(publicKey.value);
    }
    if (signPublicKey.present) {
      map['sign_public_key'] = Variable<String>(signPublicKey.value);
    }
    if (pq.present) {
      map['pq'] = Variable<String>(pq.value);
    }
    if (presence.present) {
      map['presence'] = Variable<String>(presence.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UsersCompanion(')
          ..write('id: $id, ')
          ..write('username: $username, ')
          ..write('displayName: $displayName, ')
          ..write('publicKey: $publicKey, ')
          ..write('signPublicKey: $signPublicKey, ')
          ..write('pq: $pq, ')
          ..write('presence: $presence, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PinsTable extends Pins with TableInfo<$PinsTable, Pin> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PinsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _publicKeyMeta = const VerificationMeta('publicKey');
  @override
  late final GeneratedColumn<String> publicKey = GeneratedColumn<String>(
    'public_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _signPublicKeyMeta = const VerificationMeta('signPublicKey');
  @override
  late final GeneratedColumn<String> signPublicKey = GeneratedColumn<String>(
    'sign_public_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [userId, publicKey, signPublicKey];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pins';
  @override
  VerificationContext validateIntegrity(Insertable<Pin> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('user_id')) {
      context.handle(_userIdMeta, userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta));
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('public_key')) {
      context.handle(_publicKeyMeta, publicKey.isAcceptableOrUnknown(data['public_key']!, _publicKeyMeta));
    } else if (isInserting) {
      context.missing(_publicKeyMeta);
    }
    if (data.containsKey('sign_public_key')) {
      context.handle(
        _signPublicKeyMeta,
        signPublicKey.isAcceptableOrUnknown(data['sign_public_key']!, _signPublicKeyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {userId};
  @override
  Pin map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Pin(
      userId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}user_id'])!,
      publicKey: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}public_key'])!,
      signPublicKey: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}sign_public_key']),
    );
  }

  @override
  $PinsTable createAlias(String alias) {
    return $PinsTable(attachedDatabase, alias);
  }
}

class Pin extends DataClass implements Insertable<Pin> {
  final String userId;
  final String publicKey;
  final String? signPublicKey;
  const Pin({required this.userId, required this.publicKey, this.signPublicKey});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['user_id'] = Variable<String>(userId);
    map['public_key'] = Variable<String>(publicKey);
    if (!nullToAbsent || signPublicKey != null) {
      map['sign_public_key'] = Variable<String>(signPublicKey);
    }
    return map;
  }

  PinsCompanion toCompanion(bool nullToAbsent) {
    return PinsCompanion(
      userId: Value(userId),
      publicKey: Value(publicKey),
      signPublicKey: signPublicKey == null && nullToAbsent ? const Value.absent() : Value(signPublicKey),
    );
  }

  factory Pin.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Pin(
      userId: serializer.fromJson<String>(json['userId']),
      publicKey: serializer.fromJson<String>(json['publicKey']),
      signPublicKey: serializer.fromJson<String?>(json['signPublicKey']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'userId': serializer.toJson<String>(userId),
      'publicKey': serializer.toJson<String>(publicKey),
      'signPublicKey': serializer.toJson<String?>(signPublicKey),
    };
  }

  Pin copyWith({String? userId, String? publicKey, Value<String?> signPublicKey = const Value.absent()}) => Pin(
    userId: userId ?? this.userId,
    publicKey: publicKey ?? this.publicKey,
    signPublicKey: signPublicKey.present ? signPublicKey.value : this.signPublicKey,
  );
  Pin copyWithCompanion(PinsCompanion data) {
    return Pin(
      userId: data.userId.present ? data.userId.value : this.userId,
      publicKey: data.publicKey.present ? data.publicKey.value : this.publicKey,
      signPublicKey: data.signPublicKey.present ? data.signPublicKey.value : this.signPublicKey,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Pin(')
          ..write('userId: $userId, ')
          ..write('publicKey: $publicKey, ')
          ..write('signPublicKey: $signPublicKey')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(userId, publicKey, signPublicKey);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Pin &&
          other.userId == this.userId &&
          other.publicKey == this.publicKey &&
          other.signPublicKey == this.signPublicKey);
}

class PinsCompanion extends UpdateCompanion<Pin> {
  final Value<String> userId;
  final Value<String> publicKey;
  final Value<String?> signPublicKey;
  final Value<int> rowid;
  const PinsCompanion({
    this.userId = const Value.absent(),
    this.publicKey = const Value.absent(),
    this.signPublicKey = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PinsCompanion.insert({
    required String userId,
    required String publicKey,
    this.signPublicKey = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : userId = Value(userId),
       publicKey = Value(publicKey);
  static Insertable<Pin> custom({
    Expression<String>? userId,
    Expression<String>? publicKey,
    Expression<String>? signPublicKey,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (userId != null) 'user_id': userId,
      if (publicKey != null) 'public_key': publicKey,
      if (signPublicKey != null) 'sign_public_key': signPublicKey,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PinsCompanion copyWith({
    Value<String>? userId,
    Value<String>? publicKey,
    Value<String?>? signPublicKey,
    Value<int>? rowid,
  }) {
    return PinsCompanion(
      userId: userId ?? this.userId,
      publicKey: publicKey ?? this.publicKey,
      signPublicKey: signPublicKey ?? this.signPublicKey,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (publicKey.present) {
      map['public_key'] = Variable<String>(publicKey.value);
    }
    if (signPublicKey.present) {
      map['sign_public_key'] = Variable<String>(signPublicKey.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PinsCompanion(')
          ..write('userId: $userId, ')
          ..write('publicKey: $publicKey, ')
          ..write('signPublicKey: $signPublicKey, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ServersTable extends Servers with TableInfo<$ServersTable, Server> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ServersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerIdMeta = const VerificationMeta('ownerId');
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _keyEpochMeta = const VerificationMeta('keyEpoch');
  @override
  late final GeneratedColumn<int> keyEpoch = GeneratedColumn<int>(
    'key_epoch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  @override
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, ownerId, keyEpoch, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'servers';
  @override
  VerificationContext validateIntegrity(Insertable<Server> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(_nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(_ownerIdMeta, ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta));
    }
    if (data.containsKey('key_epoch')) {
      context.handle(_keyEpochMeta, keyEpoch.isAcceptableOrUnknown(data['key_epoch']!, _keyEpochMeta));
    }
    if (data.containsKey('json')) {
      context.handle(_jsonMeta, json.isAcceptableOrUnknown(data['json']!, _jsonMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Server map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Server(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      name: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      ownerId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}owner_id']),
      keyEpoch: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}key_epoch'])!,
      json: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}json'])!,
    );
  }

  @override
  $ServersTable createAlias(String alias) {
    return $ServersTable(attachedDatabase, alias);
  }
}

class Server extends DataClass implements Insertable<Server> {
  final String id;
  final String name;
  final String? ownerId;
  final int keyEpoch;
  final String json;
  const Server({required this.id, required this.name, this.ownerId, required this.keyEpoch, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || ownerId != null) {
      map['owner_id'] = Variable<String>(ownerId);
    }
    map['key_epoch'] = Variable<int>(keyEpoch);
    map['json'] = Variable<String>(json);
    return map;
  }

  ServersCompanion toCompanion(bool nullToAbsent) {
    return ServersCompanion(
      id: Value(id),
      name: Value(name),
      ownerId: ownerId == null && nullToAbsent ? const Value.absent() : Value(ownerId),
      keyEpoch: Value(keyEpoch),
      json: Value(json),
    );
  }

  factory Server.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Server(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      ownerId: serializer.fromJson<String?>(json['ownerId']),
      keyEpoch: serializer.fromJson<int>(json['keyEpoch']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'ownerId': serializer.toJson<String?>(ownerId),
      'keyEpoch': serializer.toJson<int>(keyEpoch),
      'json': serializer.toJson<String>(json),
    };
  }

  Server copyWith({
    String? id,
    String? name,
    Value<String?> ownerId = const Value.absent(),
    int? keyEpoch,
    String? json,
  }) => Server(
    id: id ?? this.id,
    name: name ?? this.name,
    ownerId: ownerId.present ? ownerId.value : this.ownerId,
    keyEpoch: keyEpoch ?? this.keyEpoch,
    json: json ?? this.json,
  );
  Server copyWithCompanion(ServersCompanion data) {
    return Server(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      keyEpoch: data.keyEpoch.present ? data.keyEpoch.value : this.keyEpoch,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Server(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('ownerId: $ownerId, ')
          ..write('keyEpoch: $keyEpoch, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, ownerId, keyEpoch, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Server &&
          other.id == this.id &&
          other.name == this.name &&
          other.ownerId == this.ownerId &&
          other.keyEpoch == this.keyEpoch &&
          other.json == this.json);
}

class ServersCompanion extends UpdateCompanion<Server> {
  final Value<String> id;
  final Value<String> name;
  final Value<String?> ownerId;
  final Value<int> keyEpoch;
  final Value<String> json;
  final Value<int> rowid;
  const ServersCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.keyEpoch = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ServersCompanion.insert({
    required String id,
    required String name,
    this.ownerId = const Value.absent(),
    this.keyEpoch = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name);
  static Insertable<Server> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? ownerId,
    Expression<int>? keyEpoch,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (ownerId != null) 'owner_id': ownerId,
      if (keyEpoch != null) 'key_epoch': keyEpoch,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ServersCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String?>? ownerId,
    Value<int>? keyEpoch,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return ServersCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      ownerId: ownerId ?? this.ownerId,
      keyEpoch: keyEpoch ?? this.keyEpoch,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (keyEpoch.present) {
      map['key_epoch'] = Variable<int>(keyEpoch.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ServersCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('ownerId: $ownerId, ')
          ..write('keyEpoch: $keyEpoch, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ChannelsTable extends Channels with TableInfo<$ChannelsTable, Channel> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChannelsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _serverIdMeta = const VerificationMeta('serverId');
  @override
  late final GeneratedColumn<String> serverId = GeneratedColumn<String>(
    'server_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('text'),
  );
  static const VerificationMeta _positionMeta = const VerificationMeta('position');
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [id, serverId, name, type, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'channels';
  @override
  VerificationContext validateIntegrity(Insertable<Channel> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('server_id')) {
      context.handle(_serverIdMeta, serverId.isAcceptableOrUnknown(data['server_id']!, _serverIdMeta));
    } else if (isInserting) {
      context.missing(_serverIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(_nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('type')) {
      context.handle(_typeMeta, type.isAcceptableOrUnknown(data['type']!, _typeMeta));
    }
    if (data.containsKey('position')) {
      context.handle(_positionMeta, position.isAcceptableOrUnknown(data['position']!, _positionMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Channel map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Channel(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      serverId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}server_id'])!,
      name: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      type: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}type'])!,
      position: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}position'])!,
    );
  }

  @override
  $ChannelsTable createAlias(String alias) {
    return $ChannelsTable(attachedDatabase, alias);
  }
}

class Channel extends DataClass implements Insertable<Channel> {
  final String id;
  final String serverId;
  final String name;
  final String type;
  final int position;
  const Channel({
    required this.id,
    required this.serverId,
    required this.name,
    required this.type,
    required this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['server_id'] = Variable<String>(serverId);
    map['name'] = Variable<String>(name);
    map['type'] = Variable<String>(type);
    map['position'] = Variable<int>(position);
    return map;
  }

  ChannelsCompanion toCompanion(bool nullToAbsent) {
    return ChannelsCompanion(
      id: Value(id),
      serverId: Value(serverId),
      name: Value(name),
      type: Value(type),
      position: Value(position),
    );
  }

  factory Channel.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Channel(
      id: serializer.fromJson<String>(json['id']),
      serverId: serializer.fromJson<String>(json['serverId']),
      name: serializer.fromJson<String>(json['name']),
      type: serializer.fromJson<String>(json['type']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'serverId': serializer.toJson<String>(serverId),
      'name': serializer.toJson<String>(name),
      'type': serializer.toJson<String>(type),
      'position': serializer.toJson<int>(position),
    };
  }

  Channel copyWith({String? id, String? serverId, String? name, String? type, int? position}) => Channel(
    id: id ?? this.id,
    serverId: serverId ?? this.serverId,
    name: name ?? this.name,
    type: type ?? this.type,
    position: position ?? this.position,
  );
  Channel copyWithCompanion(ChannelsCompanion data) {
    return Channel(
      id: data.id.present ? data.id.value : this.id,
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      name: data.name.present ? data.name.value : this.name,
      type: data.type.present ? data.type.value : this.type,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Channel(')
          ..write('id: $id, ')
          ..write('serverId: $serverId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, serverId, name, type, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Channel &&
          other.id == this.id &&
          other.serverId == this.serverId &&
          other.name == this.name &&
          other.type == this.type &&
          other.position == this.position);
}

class ChannelsCompanion extends UpdateCompanion<Channel> {
  final Value<String> id;
  final Value<String> serverId;
  final Value<String> name;
  final Value<String> type;
  final Value<int> position;
  final Value<int> rowid;
  const ChannelsCompanion({
    this.id = const Value.absent(),
    this.serverId = const Value.absent(),
    this.name = const Value.absent(),
    this.type = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChannelsCompanion.insert({
    required String id,
    required String serverId,
    required String name,
    this.type = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       serverId = Value(serverId),
       name = Value(name);
  static Insertable<Channel> custom({
    Expression<String>? id,
    Expression<String>? serverId,
    Expression<String>? name,
    Expression<String>? type,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (serverId != null) 'server_id': serverId,
      if (name != null) 'name': name,
      if (type != null) 'type': type,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChannelsCompanion copyWith({
    Value<String>? id,
    Value<String>? serverId,
    Value<String>? name,
    Value<String>? type,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return ChannelsCompanion(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      name: name ?? this.name,
      type: type ?? this.type,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (serverId.present) {
      map['server_id'] = Variable<String>(serverId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChannelsCompanion(')
          ..write('id: $id, ')
          ..write('serverId: $serverId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MembersTable extends Members with TableInfo<$MembersTable, Member> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MembersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _serverIdMeta = const VerificationMeta('serverId');
  @override
  late final GeneratedColumn<String> serverId = GeneratedColumn<String>(
    'server_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nickMeta = const VerificationMeta('nick');
  @override
  late final GeneratedColumn<String> nick = GeneratedColumn<String>(
    'nick',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [serverId, userId, nick];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'members';
  @override
  VerificationContext validateIntegrity(Insertable<Member> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('server_id')) {
      context.handle(_serverIdMeta, serverId.isAcceptableOrUnknown(data['server_id']!, _serverIdMeta));
    } else if (isInserting) {
      context.missing(_serverIdMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(_userIdMeta, userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta));
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('nick')) {
      context.handle(_nickMeta, nick.isAcceptableOrUnknown(data['nick']!, _nickMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {serverId, userId};
  @override
  Member map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Member(
      serverId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}server_id'])!,
      userId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}user_id'])!,
      nick: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}nick']),
    );
  }

  @override
  $MembersTable createAlias(String alias) {
    return $MembersTable(attachedDatabase, alias);
  }
}

class Member extends DataClass implements Insertable<Member> {
  final String serverId;
  final String userId;
  final String? nick;
  const Member({required this.serverId, required this.userId, this.nick});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['server_id'] = Variable<String>(serverId);
    map['user_id'] = Variable<String>(userId);
    if (!nullToAbsent || nick != null) {
      map['nick'] = Variable<String>(nick);
    }
    return map;
  }

  MembersCompanion toCompanion(bool nullToAbsent) {
    return MembersCompanion(
      serverId: Value(serverId),
      userId: Value(userId),
      nick: nick == null && nullToAbsent ? const Value.absent() : Value(nick),
    );
  }

  factory Member.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Member(
      serverId: serializer.fromJson<String>(json['serverId']),
      userId: serializer.fromJson<String>(json['userId']),
      nick: serializer.fromJson<String?>(json['nick']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'serverId': serializer.toJson<String>(serverId),
      'userId': serializer.toJson<String>(userId),
      'nick': serializer.toJson<String?>(nick),
    };
  }

  Member copyWith({String? serverId, String? userId, Value<String?> nick = const Value.absent()}) => Member(
    serverId: serverId ?? this.serverId,
    userId: userId ?? this.userId,
    nick: nick.present ? nick.value : this.nick,
  );
  Member copyWithCompanion(MembersCompanion data) {
    return Member(
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      userId: data.userId.present ? data.userId.value : this.userId,
      nick: data.nick.present ? data.nick.value : this.nick,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Member(')
          ..write('serverId: $serverId, ')
          ..write('userId: $userId, ')
          ..write('nick: $nick')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(serverId, userId, nick);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Member && other.serverId == this.serverId && other.userId == this.userId && other.nick == this.nick);
}

class MembersCompanion extends UpdateCompanion<Member> {
  final Value<String> serverId;
  final Value<String> userId;
  final Value<String?> nick;
  final Value<int> rowid;
  const MembersCompanion({
    this.serverId = const Value.absent(),
    this.userId = const Value.absent(),
    this.nick = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MembersCompanion.insert({
    required String serverId,
    required String userId,
    this.nick = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : serverId = Value(serverId),
       userId = Value(userId);
  static Insertable<Member> custom({
    Expression<String>? serverId,
    Expression<String>? userId,
    Expression<String>? nick,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (serverId != null) 'server_id': serverId,
      if (userId != null) 'user_id': userId,
      if (nick != null) 'nick': nick,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MembersCompanion copyWith({Value<String>? serverId, Value<String>? userId, Value<String?>? nick, Value<int>? rowid}) {
    return MembersCompanion(
      serverId: serverId ?? this.serverId,
      userId: userId ?? this.userId,
      nick: nick ?? this.nick,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (serverId.present) {
      map['server_id'] = Variable<String>(serverId.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (nick.present) {
      map['nick'] = Variable<String>(nick.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MembersCompanion(')
          ..write('serverId: $serverId, ')
          ..write('userId: $userId, ')
          ..write('nick: $nick, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DmsTable extends Dms with TableInfo<$DmsTable, Dm> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DmsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seenPqMeta = const VerificationMeta('seenPq');
  @override
  late final GeneratedColumn<bool> seenPq = GeneratedColumn<bool>(
    'seen_pq',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('CHECK ("seen_pq" IN (0, 1))'),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lastAtMeta = const VerificationMeta('lastAt');
  @override
  late final GeneratedColumn<int> lastAt = GeneratedColumn<int>(
    'last_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, userId, seenPq, lastAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dms';
  @override
  VerificationContext validateIntegrity(Insertable<Dm> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(_userIdMeta, userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta));
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('seen_pq')) {
      context.handle(_seenPqMeta, seenPq.isAcceptableOrUnknown(data['seen_pq']!, _seenPqMeta));
    }
    if (data.containsKey('last_at')) {
      context.handle(_lastAtMeta, lastAt.isAcceptableOrUnknown(data['last_at']!, _lastAtMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Dm map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Dm(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      userId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}user_id'])!,
      seenPq: attachedDatabase.typeMapping.read(DriftSqlType.bool, data['${effectivePrefix}seen_pq'])!,
      lastAt: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}last_at']),
    );
  }

  @override
  $DmsTable createAlias(String alias) {
    return $DmsTable(attachedDatabase, alias);
  }
}

class Dm extends DataClass implements Insertable<Dm> {
  final String id;
  final String userId;

  /// The DM has seen a d3 (post-quantum) message: never write an older format to it again.
  final bool seenPq;
  final int? lastAt;
  const Dm({required this.id, required this.userId, required this.seenPq, this.lastAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['user_id'] = Variable<String>(userId);
    map['seen_pq'] = Variable<bool>(seenPq);
    if (!nullToAbsent || lastAt != null) {
      map['last_at'] = Variable<int>(lastAt);
    }
    return map;
  }

  DmsCompanion toCompanion(bool nullToAbsent) {
    return DmsCompanion(
      id: Value(id),
      userId: Value(userId),
      seenPq: Value(seenPq),
      lastAt: lastAt == null && nullToAbsent ? const Value.absent() : Value(lastAt),
    );
  }

  factory Dm.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Dm(
      id: serializer.fromJson<String>(json['id']),
      userId: serializer.fromJson<String>(json['userId']),
      seenPq: serializer.fromJson<bool>(json['seenPq']),
      lastAt: serializer.fromJson<int?>(json['lastAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'userId': serializer.toJson<String>(userId),
      'seenPq': serializer.toJson<bool>(seenPq),
      'lastAt': serializer.toJson<int?>(lastAt),
    };
  }

  Dm copyWith({String? id, String? userId, bool? seenPq, Value<int?> lastAt = const Value.absent()}) => Dm(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    seenPq: seenPq ?? this.seenPq,
    lastAt: lastAt.present ? lastAt.value : this.lastAt,
  );
  Dm copyWithCompanion(DmsCompanion data) {
    return Dm(
      id: data.id.present ? data.id.value : this.id,
      userId: data.userId.present ? data.userId.value : this.userId,
      seenPq: data.seenPq.present ? data.seenPq.value : this.seenPq,
      lastAt: data.lastAt.present ? data.lastAt.value : this.lastAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Dm(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('seenPq: $seenPq, ')
          ..write('lastAt: $lastAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, userId, seenPq, lastAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Dm &&
          other.id == this.id &&
          other.userId == this.userId &&
          other.seenPq == this.seenPq &&
          other.lastAt == this.lastAt);
}

class DmsCompanion extends UpdateCompanion<Dm> {
  final Value<String> id;
  final Value<String> userId;
  final Value<bool> seenPq;
  final Value<int?> lastAt;
  final Value<int> rowid;
  const DmsCompanion({
    this.id = const Value.absent(),
    this.userId = const Value.absent(),
    this.seenPq = const Value.absent(),
    this.lastAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DmsCompanion.insert({
    required String id,
    required String userId,
    this.seenPq = const Value.absent(),
    this.lastAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       userId = Value(userId);
  static Insertable<Dm> custom({
    Expression<String>? id,
    Expression<String>? userId,
    Expression<bool>? seenPq,
    Expression<int>? lastAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (userId != null) 'user_id': userId,
      if (seenPq != null) 'seen_pq': seenPq,
      if (lastAt != null) 'last_at': lastAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DmsCompanion copyWith({
    Value<String>? id,
    Value<String>? userId,
    Value<bool>? seenPq,
    Value<int?>? lastAt,
    Value<int>? rowid,
  }) {
    return DmsCompanion(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      seenPq: seenPq ?? this.seenPq,
      lastAt: lastAt ?? this.lastAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (seenPq.present) {
      map['seen_pq'] = Variable<bool>(seenPq.value);
    }
    if (lastAt.present) {
      map['last_at'] = Variable<int>(lastAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DmsCompanion(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('seenPq: $seenPq, ')
          ..write('lastAt: $lastAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MessagesTable extends Messages with TableInfo<$MessagesTable, Message> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta('conversationId');
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _serverIdMeta = const VerificationMeta('serverId');
  @override
  late final GeneratedColumn<String> serverId = GeneratedColumn<String>(
    'server_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _authorIdMeta = const VerificationMeta('authorId');
  @override
  late final GeneratedColumn<String> authorId = GeneratedColumn<String>(
    'author_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ciphertextMeta = const VerificationMeta('ciphertext');
  @override
  late final GeneratedColumn<String> ciphertext = GeneratedColumn<String>(
    'ciphertext',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _epochMeta = const VerificationMeta('epoch');
  @override
  late final GeneratedColumn<int> epoch = GeneratedColumn<int>(
    'epoch',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _editedAtMeta = const VerificationMeta('editedAt');
  @override
  late final GeneratedColumn<int> editedAt = GeneratedColumn<int>(
    'edited_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _replyToMeta = const VerificationMeta('replyTo');
  @override
  late final GeneratedColumn<String> replyTo = GeneratedColumn<String>(
    'reply_to',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta('threadId');
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _formatMeta = const VerificationMeta('format');
  @override
  late final GeneratedColumn<String> format = GeneratedColumn<String>(
    'format',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _verifiedMeta = const VerificationMeta('verified');
  @override
  late final GeneratedColumn<bool> verified = GeneratedColumn<bool>(
    'verified',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('CHECK ("verified" IN (0, 1))'),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    conversationId,
    kind,
    serverId,
    authorId,
    ciphertext,
    epoch,
    createdAt,
    editedAt,
    replyTo,
    threadId,
    body,
    format,
    verified,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(Insertable<Message> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(data['conversation_id']!, _conversationIdMeta),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(_kindMeta, kind.isAcceptableOrUnknown(data['kind']!, _kindMeta));
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('server_id')) {
      context.handle(_serverIdMeta, serverId.isAcceptableOrUnknown(data['server_id']!, _serverIdMeta));
    }
    if (data.containsKey('author_id')) {
      context.handle(_authorIdMeta, authorId.isAcceptableOrUnknown(data['author_id']!, _authorIdMeta));
    } else if (isInserting) {
      context.missing(_authorIdMeta);
    }
    if (data.containsKey('ciphertext')) {
      context.handle(_ciphertextMeta, ciphertext.isAcceptableOrUnknown(data['ciphertext']!, _ciphertextMeta));
    } else if (isInserting) {
      context.missing(_ciphertextMeta);
    }
    if (data.containsKey('epoch')) {
      context.handle(_epochMeta, epoch.isAcceptableOrUnknown(data['epoch']!, _epochMeta));
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta, createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('edited_at')) {
      context.handle(_editedAtMeta, editedAt.isAcceptableOrUnknown(data['edited_at']!, _editedAtMeta));
    }
    if (data.containsKey('reply_to')) {
      context.handle(_replyToMeta, replyTo.isAcceptableOrUnknown(data['reply_to']!, _replyToMeta));
    }
    if (data.containsKey('thread_id')) {
      context.handle(_threadIdMeta, threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta));
    }
    if (data.containsKey('body')) {
      context.handle(_bodyMeta, body.isAcceptableOrUnknown(data['body']!, _bodyMeta));
    }
    if (data.containsKey('format')) {
      context.handle(_formatMeta, format.isAcceptableOrUnknown(data['format']!, _formatMeta));
    }
    if (data.containsKey('verified')) {
      context.handle(_verifiedMeta, verified.isAcceptableOrUnknown(data['verified']!, _verifiedMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Message map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Message(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}kind'])!,
      serverId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}server_id']),
      authorId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}author_id'])!,
      ciphertext: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}ciphertext'])!,
      epoch: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}epoch']),
      createdAt: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
      editedAt: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}edited_at']),
      replyTo: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}reply_to']),
      threadId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}thread_id']),
      body: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}body']),
      format: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}format']),
      verified: attachedDatabase.typeMapping.read(DriftSqlType.bool, data['${effectivePrefix}verified'])!,
    );
  }

  @override
  $MessagesTable createAlias(String alias) {
    return $MessagesTable(attachedDatabase, alias);
  }
}

class Message extends DataClass implements Insertable<Message> {
  final String id;
  final String conversationId;

  /// 'c' (channel) or 'd' (DM).
  final String kind;
  final String? serverId;
  final String authorId;
  final String ciphertext;
  final int? epoch;
  final int createdAt;
  final int? editedAt;
  final String? replyTo;
  final String? threadId;

  /// The opened payload's text, once decrypted.
  final String? body;

  /// The format it was opened as (c2, d3, d2, ...), and whether its signature and binding checked out.
  final String? format;
  final bool verified;
  const Message({
    required this.id,
    required this.conversationId,
    required this.kind,
    this.serverId,
    required this.authorId,
    required this.ciphertext,
    this.epoch,
    required this.createdAt,
    this.editedAt,
    this.replyTo,
    this.threadId,
    this.body,
    this.format,
    required this.verified,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['conversation_id'] = Variable<String>(conversationId);
    map['kind'] = Variable<String>(kind);
    if (!nullToAbsent || serverId != null) {
      map['server_id'] = Variable<String>(serverId);
    }
    map['author_id'] = Variable<String>(authorId);
    map['ciphertext'] = Variable<String>(ciphertext);
    if (!nullToAbsent || epoch != null) {
      map['epoch'] = Variable<int>(epoch);
    }
    map['created_at'] = Variable<int>(createdAt);
    if (!nullToAbsent || editedAt != null) {
      map['edited_at'] = Variable<int>(editedAt);
    }
    if (!nullToAbsent || replyTo != null) {
      map['reply_to'] = Variable<String>(replyTo);
    }
    if (!nullToAbsent || threadId != null) {
      map['thread_id'] = Variable<String>(threadId);
    }
    if (!nullToAbsent || body != null) {
      map['body'] = Variable<String>(body);
    }
    if (!nullToAbsent || format != null) {
      map['format'] = Variable<String>(format);
    }
    map['verified'] = Variable<bool>(verified);
    return map;
  }

  MessagesCompanion toCompanion(bool nullToAbsent) {
    return MessagesCompanion(
      id: Value(id),
      conversationId: Value(conversationId),
      kind: Value(kind),
      serverId: serverId == null && nullToAbsent ? const Value.absent() : Value(serverId),
      authorId: Value(authorId),
      ciphertext: Value(ciphertext),
      epoch: epoch == null && nullToAbsent ? const Value.absent() : Value(epoch),
      createdAt: Value(createdAt),
      editedAt: editedAt == null && nullToAbsent ? const Value.absent() : Value(editedAt),
      replyTo: replyTo == null && nullToAbsent ? const Value.absent() : Value(replyTo),
      threadId: threadId == null && nullToAbsent ? const Value.absent() : Value(threadId),
      body: body == null && nullToAbsent ? const Value.absent() : Value(body),
      format: format == null && nullToAbsent ? const Value.absent() : Value(format),
      verified: Value(verified),
    );
  }

  factory Message.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Message(
      id: serializer.fromJson<String>(json['id']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      kind: serializer.fromJson<String>(json['kind']),
      serverId: serializer.fromJson<String?>(json['serverId']),
      authorId: serializer.fromJson<String>(json['authorId']),
      ciphertext: serializer.fromJson<String>(json['ciphertext']),
      epoch: serializer.fromJson<int?>(json['epoch']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      editedAt: serializer.fromJson<int?>(json['editedAt']),
      replyTo: serializer.fromJson<String?>(json['replyTo']),
      threadId: serializer.fromJson<String?>(json['threadId']),
      body: serializer.fromJson<String?>(json['body']),
      format: serializer.fromJson<String?>(json['format']),
      verified: serializer.fromJson<bool>(json['verified']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'conversationId': serializer.toJson<String>(conversationId),
      'kind': serializer.toJson<String>(kind),
      'serverId': serializer.toJson<String?>(serverId),
      'authorId': serializer.toJson<String>(authorId),
      'ciphertext': serializer.toJson<String>(ciphertext),
      'epoch': serializer.toJson<int?>(epoch),
      'createdAt': serializer.toJson<int>(createdAt),
      'editedAt': serializer.toJson<int?>(editedAt),
      'replyTo': serializer.toJson<String?>(replyTo),
      'threadId': serializer.toJson<String?>(threadId),
      'body': serializer.toJson<String?>(body),
      'format': serializer.toJson<String?>(format),
      'verified': serializer.toJson<bool>(verified),
    };
  }

  Message copyWith({
    String? id,
    String? conversationId,
    String? kind,
    Value<String?> serverId = const Value.absent(),
    String? authorId,
    String? ciphertext,
    Value<int?> epoch = const Value.absent(),
    int? createdAt,
    Value<int?> editedAt = const Value.absent(),
    Value<String?> replyTo = const Value.absent(),
    Value<String?> threadId = const Value.absent(),
    Value<String?> body = const Value.absent(),
    Value<String?> format = const Value.absent(),
    bool? verified,
  }) => Message(
    id: id ?? this.id,
    conversationId: conversationId ?? this.conversationId,
    kind: kind ?? this.kind,
    serverId: serverId.present ? serverId.value : this.serverId,
    authorId: authorId ?? this.authorId,
    ciphertext: ciphertext ?? this.ciphertext,
    epoch: epoch.present ? epoch.value : this.epoch,
    createdAt: createdAt ?? this.createdAt,
    editedAt: editedAt.present ? editedAt.value : this.editedAt,
    replyTo: replyTo.present ? replyTo.value : this.replyTo,
    threadId: threadId.present ? threadId.value : this.threadId,
    body: body.present ? body.value : this.body,
    format: format.present ? format.value : this.format,
    verified: verified ?? this.verified,
  );
  Message copyWithCompanion(MessagesCompanion data) {
    return Message(
      id: data.id.present ? data.id.value : this.id,
      conversationId: data.conversationId.present ? data.conversationId.value : this.conversationId,
      kind: data.kind.present ? data.kind.value : this.kind,
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      authorId: data.authorId.present ? data.authorId.value : this.authorId,
      ciphertext: data.ciphertext.present ? data.ciphertext.value : this.ciphertext,
      epoch: data.epoch.present ? data.epoch.value : this.epoch,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      editedAt: data.editedAt.present ? data.editedAt.value : this.editedAt,
      replyTo: data.replyTo.present ? data.replyTo.value : this.replyTo,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      body: data.body.present ? data.body.value : this.body,
      format: data.format.present ? data.format.value : this.format,
      verified: data.verified.present ? data.verified.value : this.verified,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Message(')
          ..write('id: $id, ')
          ..write('conversationId: $conversationId, ')
          ..write('kind: $kind, ')
          ..write('serverId: $serverId, ')
          ..write('authorId: $authorId, ')
          ..write('ciphertext: $ciphertext, ')
          ..write('epoch: $epoch, ')
          ..write('createdAt: $createdAt, ')
          ..write('editedAt: $editedAt, ')
          ..write('replyTo: $replyTo, ')
          ..write('threadId: $threadId, ')
          ..write('body: $body, ')
          ..write('format: $format, ')
          ..write('verified: $verified')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    conversationId,
    kind,
    serverId,
    authorId,
    ciphertext,
    epoch,
    createdAt,
    editedAt,
    replyTo,
    threadId,
    body,
    format,
    verified,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Message &&
          other.id == this.id &&
          other.conversationId == this.conversationId &&
          other.kind == this.kind &&
          other.serverId == this.serverId &&
          other.authorId == this.authorId &&
          other.ciphertext == this.ciphertext &&
          other.epoch == this.epoch &&
          other.createdAt == this.createdAt &&
          other.editedAt == this.editedAt &&
          other.replyTo == this.replyTo &&
          other.threadId == this.threadId &&
          other.body == this.body &&
          other.format == this.format &&
          other.verified == this.verified);
}

class MessagesCompanion extends UpdateCompanion<Message> {
  final Value<String> id;
  final Value<String> conversationId;
  final Value<String> kind;
  final Value<String?> serverId;
  final Value<String> authorId;
  final Value<String> ciphertext;
  final Value<int?> epoch;
  final Value<int> createdAt;
  final Value<int?> editedAt;
  final Value<String?> replyTo;
  final Value<String?> threadId;
  final Value<String?> body;
  final Value<String?> format;
  final Value<bool> verified;
  final Value<int> rowid;
  const MessagesCompanion({
    this.id = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.kind = const Value.absent(),
    this.serverId = const Value.absent(),
    this.authorId = const Value.absent(),
    this.ciphertext = const Value.absent(),
    this.epoch = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.editedAt = const Value.absent(),
    this.replyTo = const Value.absent(),
    this.threadId = const Value.absent(),
    this.body = const Value.absent(),
    this.format = const Value.absent(),
    this.verified = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MessagesCompanion.insert({
    required String id,
    required String conversationId,
    required String kind,
    this.serverId = const Value.absent(),
    required String authorId,
    required String ciphertext,
    this.epoch = const Value.absent(),
    required int createdAt,
    this.editedAt = const Value.absent(),
    this.replyTo = const Value.absent(),
    this.threadId = const Value.absent(),
    this.body = const Value.absent(),
    this.format = const Value.absent(),
    this.verified = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       conversationId = Value(conversationId),
       kind = Value(kind),
       authorId = Value(authorId),
       ciphertext = Value(ciphertext),
       createdAt = Value(createdAt);
  static Insertable<Message> custom({
    Expression<String>? id,
    Expression<String>? conversationId,
    Expression<String>? kind,
    Expression<String>? serverId,
    Expression<String>? authorId,
    Expression<String>? ciphertext,
    Expression<int>? epoch,
    Expression<int>? createdAt,
    Expression<int>? editedAt,
    Expression<String>? replyTo,
    Expression<String>? threadId,
    Expression<String>? body,
    Expression<String>? format,
    Expression<bool>? verified,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (conversationId != null) 'conversation_id': conversationId,
      if (kind != null) 'kind': kind,
      if (serverId != null) 'server_id': serverId,
      if (authorId != null) 'author_id': authorId,
      if (ciphertext != null) 'ciphertext': ciphertext,
      if (epoch != null) 'epoch': epoch,
      if (createdAt != null) 'created_at': createdAt,
      if (editedAt != null) 'edited_at': editedAt,
      if (replyTo != null) 'reply_to': replyTo,
      if (threadId != null) 'thread_id': threadId,
      if (body != null) 'body': body,
      if (format != null) 'format': format,
      if (verified != null) 'verified': verified,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MessagesCompanion copyWith({
    Value<String>? id,
    Value<String>? conversationId,
    Value<String>? kind,
    Value<String?>? serverId,
    Value<String>? authorId,
    Value<String>? ciphertext,
    Value<int?>? epoch,
    Value<int>? createdAt,
    Value<int?>? editedAt,
    Value<String?>? replyTo,
    Value<String?>? threadId,
    Value<String?>? body,
    Value<String?>? format,
    Value<bool>? verified,
    Value<int>? rowid,
  }) {
    return MessagesCompanion(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      kind: kind ?? this.kind,
      serverId: serverId ?? this.serverId,
      authorId: authorId ?? this.authorId,
      ciphertext: ciphertext ?? this.ciphertext,
      epoch: epoch ?? this.epoch,
      createdAt: createdAt ?? this.createdAt,
      editedAt: editedAt ?? this.editedAt,
      replyTo: replyTo ?? this.replyTo,
      threadId: threadId ?? this.threadId,
      body: body ?? this.body,
      format: format ?? this.format,
      verified: verified ?? this.verified,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (serverId.present) {
      map['server_id'] = Variable<String>(serverId.value);
    }
    if (authorId.present) {
      map['author_id'] = Variable<String>(authorId.value);
    }
    if (ciphertext.present) {
      map['ciphertext'] = Variable<String>(ciphertext.value);
    }
    if (epoch.present) {
      map['epoch'] = Variable<int>(epoch.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (editedAt.present) {
      map['edited_at'] = Variable<int>(editedAt.value);
    }
    if (replyTo.present) {
      map['reply_to'] = Variable<String>(replyTo.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (format.present) {
      map['format'] = Variable<String>(format.value);
    }
    if (verified.present) {
      map['verified'] = Variable<bool>(verified.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesCompanion(')
          ..write('id: $id, ')
          ..write('conversationId: $conversationId, ')
          ..write('kind: $kind, ')
          ..write('serverId: $serverId, ')
          ..write('authorId: $authorId, ')
          ..write('ciphertext: $ciphertext, ')
          ..write('epoch: $epoch, ')
          ..write('createdAt: $createdAt, ')
          ..write('editedAt: $editedAt, ')
          ..write('replyTo: $replyTo, ')
          ..write('threadId: $threadId, ')
          ..write('body: $body, ')
          ..write('format: $format, ')
          ..write('verified: $verified, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $GroupKeysTable extends GroupKeys with TableInfo<$GroupKeysTable, GroupKey> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GroupKeysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _serverIdMeta = const VerificationMeta('serverId');
  @override
  late final GeneratedColumn<String> serverId = GeneratedColumn<String>(
    'server_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _epochMeta = const VerificationMeta('epoch');
  @override
  late final GeneratedColumn<int> epoch = GeneratedColumn<int>(
    'epoch',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _rawMeta = const VerificationMeta('raw');
  @override
  late final GeneratedColumn<Uint8List> raw = GeneratedColumn<Uint8List>(
    'raw',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _wrapperIdMeta = const VerificationMeta('wrapperId');
  @override
  late final GeneratedColumn<String> wrapperId = GeneratedColumn<String>(
    'wrapper_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [serverId, epoch, raw, wrapperId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'group_keys';
  @override
  VerificationContext validateIntegrity(Insertable<GroupKey> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('server_id')) {
      context.handle(_serverIdMeta, serverId.isAcceptableOrUnknown(data['server_id']!, _serverIdMeta));
    } else if (isInserting) {
      context.missing(_serverIdMeta);
    }
    if (data.containsKey('epoch')) {
      context.handle(_epochMeta, epoch.isAcceptableOrUnknown(data['epoch']!, _epochMeta));
    } else if (isInserting) {
      context.missing(_epochMeta);
    }
    if (data.containsKey('raw')) {
      context.handle(_rawMeta, raw.isAcceptableOrUnknown(data['raw']!, _rawMeta));
    } else if (isInserting) {
      context.missing(_rawMeta);
    }
    if (data.containsKey('wrapper_id')) {
      context.handle(_wrapperIdMeta, wrapperId.isAcceptableOrUnknown(data['wrapper_id']!, _wrapperIdMeta));
    } else if (isInserting) {
      context.missing(_wrapperIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {serverId, epoch};
  @override
  GroupKey map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GroupKey(
      serverId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}server_id'])!,
      epoch: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}epoch'])!,
      raw: attachedDatabase.typeMapping.read(DriftSqlType.blob, data['${effectivePrefix}raw'])!,
      wrapperId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}wrapper_id'])!,
    );
  }

  @override
  $GroupKeysTable createAlias(String alias) {
    return $GroupKeysTable(attachedDatabase, alias);
  }
}

class GroupKey extends DataClass implements Insertable<GroupKey> {
  final String serverId;
  final int epoch;
  final Uint8List raw;
  final String wrapperId;
  const GroupKey({required this.serverId, required this.epoch, required this.raw, required this.wrapperId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['server_id'] = Variable<String>(serverId);
    map['epoch'] = Variable<int>(epoch);
    map['raw'] = Variable<Uint8List>(raw);
    map['wrapper_id'] = Variable<String>(wrapperId);
    return map;
  }

  GroupKeysCompanion toCompanion(bool nullToAbsent) {
    return GroupKeysCompanion(
      serverId: Value(serverId),
      epoch: Value(epoch),
      raw: Value(raw),
      wrapperId: Value(wrapperId),
    );
  }

  factory GroupKey.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GroupKey(
      serverId: serializer.fromJson<String>(json['serverId']),
      epoch: serializer.fromJson<int>(json['epoch']),
      raw: serializer.fromJson<Uint8List>(json['raw']),
      wrapperId: serializer.fromJson<String>(json['wrapperId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'serverId': serializer.toJson<String>(serverId),
      'epoch': serializer.toJson<int>(epoch),
      'raw': serializer.toJson<Uint8List>(raw),
      'wrapperId': serializer.toJson<String>(wrapperId),
    };
  }

  GroupKey copyWith({String? serverId, int? epoch, Uint8List? raw, String? wrapperId}) => GroupKey(
    serverId: serverId ?? this.serverId,
    epoch: epoch ?? this.epoch,
    raw: raw ?? this.raw,
    wrapperId: wrapperId ?? this.wrapperId,
  );
  GroupKey copyWithCompanion(GroupKeysCompanion data) {
    return GroupKey(
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      epoch: data.epoch.present ? data.epoch.value : this.epoch,
      raw: data.raw.present ? data.raw.value : this.raw,
      wrapperId: data.wrapperId.present ? data.wrapperId.value : this.wrapperId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GroupKey(')
          ..write('serverId: $serverId, ')
          ..write('epoch: $epoch, ')
          ..write('raw: $raw, ')
          ..write('wrapperId: $wrapperId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(serverId, epoch, $driftBlobEquality.hash(raw), wrapperId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GroupKey &&
          other.serverId == this.serverId &&
          other.epoch == this.epoch &&
          $driftBlobEquality.equals(other.raw, this.raw) &&
          other.wrapperId == this.wrapperId);
}

class GroupKeysCompanion extends UpdateCompanion<GroupKey> {
  final Value<String> serverId;
  final Value<int> epoch;
  final Value<Uint8List> raw;
  final Value<String> wrapperId;
  final Value<int> rowid;
  const GroupKeysCompanion({
    this.serverId = const Value.absent(),
    this.epoch = const Value.absent(),
    this.raw = const Value.absent(),
    this.wrapperId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GroupKeysCompanion.insert({
    required String serverId,
    required int epoch,
    required Uint8List raw,
    required String wrapperId,
    this.rowid = const Value.absent(),
  }) : serverId = Value(serverId),
       epoch = Value(epoch),
       raw = Value(raw),
       wrapperId = Value(wrapperId);
  static Insertable<GroupKey> custom({
    Expression<String>? serverId,
    Expression<int>? epoch,
    Expression<Uint8List>? raw,
    Expression<String>? wrapperId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (serverId != null) 'server_id': serverId,
      if (epoch != null) 'epoch': epoch,
      if (raw != null) 'raw': raw,
      if (wrapperId != null) 'wrapper_id': wrapperId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GroupKeysCompanion copyWith({
    Value<String>? serverId,
    Value<int>? epoch,
    Value<Uint8List>? raw,
    Value<String>? wrapperId,
    Value<int>? rowid,
  }) {
    return GroupKeysCompanion(
      serverId: serverId ?? this.serverId,
      epoch: epoch ?? this.epoch,
      raw: raw ?? this.raw,
      wrapperId: wrapperId ?? this.wrapperId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (serverId.present) {
      map['server_id'] = Variable<String>(serverId.value);
    }
    if (epoch.present) {
      map['epoch'] = Variable<int>(epoch.value);
    }
    if (raw.present) {
      map['raw'] = Variable<Uint8List>(raw.value);
    }
    if (wrapperId.present) {
      map['wrapper_id'] = Variable<String>(wrapperId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GroupKeysCompanion(')
          ..write('serverId: $serverId, ')
          ..write('epoch: $epoch, ')
          ..write('raw: $raw, ')
          ..write('wrapperId: $wrapperId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RelationshipsTable extends Relationships with TableInfo<$RelationshipsTable, Relationship> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RelationshipsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [userId, type];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'relationships';
  @override
  VerificationContext validateIntegrity(Insertable<Relationship> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('user_id')) {
      context.handle(_userIdMeta, userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta));
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('type')) {
      context.handle(_typeMeta, type.isAcceptableOrUnknown(data['type']!, _typeMeta));
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {userId};
  @override
  Relationship map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Relationship(
      userId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}user_id'])!,
      type: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}type'])!,
    );
  }

  @override
  $RelationshipsTable createAlias(String alias) {
    return $RelationshipsTable(attachedDatabase, alias);
  }
}

class Relationship extends DataClass implements Insertable<Relationship> {
  final String userId;
  final String type;
  const Relationship({required this.userId, required this.type});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['user_id'] = Variable<String>(userId);
    map['type'] = Variable<String>(type);
    return map;
  }

  RelationshipsCompanion toCompanion(bool nullToAbsent) {
    return RelationshipsCompanion(userId: Value(userId), type: Value(type));
  }

  factory Relationship.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Relationship(
      userId: serializer.fromJson<String>(json['userId']),
      type: serializer.fromJson<String>(json['type']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'userId': serializer.toJson<String>(userId), 'type': serializer.toJson<String>(type)};
  }

  Relationship copyWith({String? userId, String? type}) =>
      Relationship(userId: userId ?? this.userId, type: type ?? this.type);
  Relationship copyWithCompanion(RelationshipsCompanion data) {
    return Relationship(
      userId: data.userId.present ? data.userId.value : this.userId,
      type: data.type.present ? data.type.value : this.type,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Relationship(')
          ..write('userId: $userId, ')
          ..write('type: $type')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(userId, type);
  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Relationship && other.userId == this.userId && other.type == this.type);
}

class RelationshipsCompanion extends UpdateCompanion<Relationship> {
  final Value<String> userId;
  final Value<String> type;
  final Value<int> rowid;
  const RelationshipsCompanion({
    this.userId = const Value.absent(),
    this.type = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RelationshipsCompanion.insert({required String userId, required String type, this.rowid = const Value.absent()})
    : userId = Value(userId),
      type = Value(type);
  static Insertable<Relationship> custom({
    Expression<String>? userId,
    Expression<String>? type,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (userId != null) 'user_id': userId,
      if (type != null) 'type': type,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RelationshipsCompanion copyWith({Value<String>? userId, Value<String>? type, Value<int>? rowid}) {
    return RelationshipsCompanion(userId: userId ?? this.userId, type: type ?? this.type, rowid: rowid ?? this.rowid);
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RelationshipsCompanion(')
          ..write('userId: $userId, ')
          ..write('type: $type, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReadStatesTable extends ReadStates with TableInfo<$ReadStatesTable, ReadState> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReadStatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _conversationIdMeta = const VerificationMeta('conversationId');
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastReadIdMeta = const VerificationMeta('lastReadId');
  @override
  late final GeneratedColumn<String> lastReadId = GeneratedColumn<String>(
    'last_read_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _unreadMeta = const VerificationMeta('unread');
  @override
  late final GeneratedColumn<int> unread = GeneratedColumn<int>(
    'unread',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _mentionsMeta = const VerificationMeta('mentions');
  @override
  late final GeneratedColumn<int> mentions = GeneratedColumn<int>(
    'mentions',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [conversationId, lastReadId, unread, mentions];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'read_states';
  @override
  VerificationContext validateIntegrity(Insertable<ReadState> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(data['conversation_id']!, _conversationIdMeta),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('last_read_id')) {
      context.handle(_lastReadIdMeta, lastReadId.isAcceptableOrUnknown(data['last_read_id']!, _lastReadIdMeta));
    }
    if (data.containsKey('unread')) {
      context.handle(_unreadMeta, unread.isAcceptableOrUnknown(data['unread']!, _unreadMeta));
    }
    if (data.containsKey('mentions')) {
      context.handle(_mentionsMeta, mentions.isAcceptableOrUnknown(data['mentions']!, _mentionsMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {conversationId};
  @override
  ReadState map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReadState(
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      lastReadId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}last_read_id']),
      unread: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}unread'])!,
      mentions: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}mentions'])!,
    );
  }

  @override
  $ReadStatesTable createAlias(String alias) {
    return $ReadStatesTable(attachedDatabase, alias);
  }
}

class ReadState extends DataClass implements Insertable<ReadState> {
  final String conversationId;
  final String? lastReadId;
  final int unread;
  final int mentions;
  const ReadState({required this.conversationId, this.lastReadId, required this.unread, required this.mentions});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['conversation_id'] = Variable<String>(conversationId);
    if (!nullToAbsent || lastReadId != null) {
      map['last_read_id'] = Variable<String>(lastReadId);
    }
    map['unread'] = Variable<int>(unread);
    map['mentions'] = Variable<int>(mentions);
    return map;
  }

  ReadStatesCompanion toCompanion(bool nullToAbsent) {
    return ReadStatesCompanion(
      conversationId: Value(conversationId),
      lastReadId: lastReadId == null && nullToAbsent ? const Value.absent() : Value(lastReadId),
      unread: Value(unread),
      mentions: Value(mentions),
    );
  }

  factory ReadState.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReadState(
      conversationId: serializer.fromJson<String>(json['conversationId']),
      lastReadId: serializer.fromJson<String?>(json['lastReadId']),
      unread: serializer.fromJson<int>(json['unread']),
      mentions: serializer.fromJson<int>(json['mentions']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'conversationId': serializer.toJson<String>(conversationId),
      'lastReadId': serializer.toJson<String?>(lastReadId),
      'unread': serializer.toJson<int>(unread),
      'mentions': serializer.toJson<int>(mentions),
    };
  }

  ReadState copyWith({
    String? conversationId,
    Value<String?> lastReadId = const Value.absent(),
    int? unread,
    int? mentions,
  }) => ReadState(
    conversationId: conversationId ?? this.conversationId,
    lastReadId: lastReadId.present ? lastReadId.value : this.lastReadId,
    unread: unread ?? this.unread,
    mentions: mentions ?? this.mentions,
  );
  ReadState copyWithCompanion(ReadStatesCompanion data) {
    return ReadState(
      conversationId: data.conversationId.present ? data.conversationId.value : this.conversationId,
      lastReadId: data.lastReadId.present ? data.lastReadId.value : this.lastReadId,
      unread: data.unread.present ? data.unread.value : this.unread,
      mentions: data.mentions.present ? data.mentions.value : this.mentions,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReadState(')
          ..write('conversationId: $conversationId, ')
          ..write('lastReadId: $lastReadId, ')
          ..write('unread: $unread, ')
          ..write('mentions: $mentions')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(conversationId, lastReadId, unread, mentions);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReadState &&
          other.conversationId == this.conversationId &&
          other.lastReadId == this.lastReadId &&
          other.unread == this.unread &&
          other.mentions == this.mentions);
}

class ReadStatesCompanion extends UpdateCompanion<ReadState> {
  final Value<String> conversationId;
  final Value<String?> lastReadId;
  final Value<int> unread;
  final Value<int> mentions;
  final Value<int> rowid;
  const ReadStatesCompanion({
    this.conversationId = const Value.absent(),
    this.lastReadId = const Value.absent(),
    this.unread = const Value.absent(),
    this.mentions = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReadStatesCompanion.insert({
    required String conversationId,
    this.lastReadId = const Value.absent(),
    this.unread = const Value.absent(),
    this.mentions = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : conversationId = Value(conversationId);
  static Insertable<ReadState> custom({
    Expression<String>? conversationId,
    Expression<String>? lastReadId,
    Expression<int>? unread,
    Expression<int>? mentions,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (conversationId != null) 'conversation_id': conversationId,
      if (lastReadId != null) 'last_read_id': lastReadId,
      if (unread != null) 'unread': unread,
      if (mentions != null) 'mentions': mentions,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReadStatesCompanion copyWith({
    Value<String>? conversationId,
    Value<String?>? lastReadId,
    Value<int>? unread,
    Value<int>? mentions,
    Value<int>? rowid,
  }) {
    return ReadStatesCompanion(
      conversationId: conversationId ?? this.conversationId,
      lastReadId: lastReadId ?? this.lastReadId,
      unread: unread ?? this.unread,
      mentions: mentions ?? this.mentions,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (lastReadId.present) {
      map['last_read_id'] = Variable<String>(lastReadId.value);
    }
    if (unread.present) {
      map['unread'] = Variable<int>(unread.value);
    }
    if (mentions.present) {
      map['mentions'] = Variable<int>(mentions.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReadStatesCompanion(')
          ..write('conversationId: $conversationId, ')
          ..write('lastReadId: $lastReadId, ')
          ..write('unread: $unread, ')
          ..write('mentions: $mentions, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$CindrlyDatabase extends GeneratedDatabase {
  _$CindrlyDatabase(QueryExecutor e) : super(e);
  $CindrlyDatabaseManager get managers => $CindrlyDatabaseManager(this);
  late final $MetaTable meta = $MetaTable(this);
  late final $UsersTable users = $UsersTable(this);
  late final $PinsTable pins = $PinsTable(this);
  late final $ServersTable servers = $ServersTable(this);
  late final $ChannelsTable channels = $ChannelsTable(this);
  late final $MembersTable members = $MembersTable(this);
  late final $DmsTable dms = $DmsTable(this);
  late final $MessagesTable messages = $MessagesTable(this);
  late final $GroupKeysTable groupKeys = $GroupKeysTable(this);
  late final $RelationshipsTable relationships = $RelationshipsTable(this);
  late final $ReadStatesTable readStates = $ReadStatesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    meta,
    users,
    pins,
    servers,
    channels,
    members,
    dms,
    messages,
    groupKeys,
    relationships,
    readStates,
  ];
}

typedef $$MetaTableCreateCompanionBuilder = MetaCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$MetaTableUpdateCompanionBuilder = MetaCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$MetaTableFilterComposer extends Composer<_$CindrlyDatabase, $MetaTable> {
  $$MetaTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(column: $table.key, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => ColumnFilters(column));
}

class $$MetaTableOrderingComposer extends Composer<_$CindrlyDatabase, $MetaTable> {
  $$MetaTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => ColumnOrderings(column));
}

class $$MetaTableAnnotationComposer extends Composer<_$CindrlyDatabase, $MetaTable> {
  $$MetaTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key => $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value => $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$MetaTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $MetaTable,
          MetaData,
          $$MetaTableFilterComposer,
          $$MetaTableOrderingComposer,
          $$MetaTableAnnotationComposer,
          $$MetaTableCreateCompanionBuilder,
          $$MetaTableUpdateCompanionBuilder,
          (MetaData, BaseReferences<_$CindrlyDatabase, $MetaTable, MetaData>),
          MetaData,
          PrefetchHooks Function()
        > {
  $$MetaTableTableManager(_$CindrlyDatabase db, $MetaTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$MetaTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$MetaTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$MetaTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => MetaCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => MetaCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MetaTable, MetaData>(table),
                  BaseReferences<_$CindrlyDatabase, $MetaTable, MetaData>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MetaTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $MetaTable,
      MetaData,
      $$MetaTableFilterComposer,
      $$MetaTableOrderingComposer,
      $$MetaTableAnnotationComposer,
      $$MetaTableCreateCompanionBuilder,
      $$MetaTableUpdateCompanionBuilder,
      (MetaData, BaseReferences<_$CindrlyDatabase, $MetaTable, MetaData>),
      MetaData,
      PrefetchHooks Function()
    >;
typedef $$UsersTableCreateCompanionBuilder = UsersCompanion Function({
  required String id,
  Value<String> username,
  Value<String?> displayName,
  Value<String?> publicKey,
  Value<String?> signPublicKey,
  Value<String?> pq,
  Value<String?> presence,
  Value<String> json,
  Value<int> rowid,
});
typedef $$UsersTableUpdateCompanionBuilder = UsersCompanion Function({
  Value<String> id,
  Value<String> username,
  Value<String?> displayName,
  Value<String?> publicKey,
  Value<String?> signPublicKey,
  Value<String?> pq,
  Value<String?> presence,
  Value<String> json,
  Value<int> rowid,
});

class $$UsersTableFilterComposer extends Composer<_$CindrlyDatabase, $UsersTable> {
  $$UsersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get username =>
      $composableBuilder(column: $table.username, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get displayName =>
      $composableBuilder(column: $table.displayName, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get signPublicKey =>
      $composableBuilder(column: $table.signPublicKey, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get pq => $composableBuilder(column: $table.pq, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get presence =>
      $composableBuilder(column: $table.presence, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get json => $composableBuilder(column: $table.json, builder: (column) => ColumnFilters(column));
}

class $$UsersTableOrderingComposer extends Composer<_$CindrlyDatabase, $UsersTable> {
  $$UsersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get username =>
      $composableBuilder(column: $table.username, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get displayName =>
      $composableBuilder(column: $table.displayName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get signPublicKey =>
      $composableBuilder(column: $table.signPublicKey, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get pq => $composableBuilder(column: $table.pq, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get presence =>
      $composableBuilder(column: $table.presence, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => ColumnOrderings(column));
}

class $$UsersTableAnnotationComposer extends Composer<_$CindrlyDatabase, $UsersTable> {
  $$UsersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get username => $composableBuilder(column: $table.username, builder: (column) => column);

  GeneratedColumn<String> get displayName =>
      $composableBuilder(column: $table.displayName, builder: (column) => column);

  GeneratedColumn<String> get publicKey => $composableBuilder(column: $table.publicKey, builder: (column) => column);

  GeneratedColumn<String> get signPublicKey =>
      $composableBuilder(column: $table.signPublicKey, builder: (column) => column);

  GeneratedColumn<String> get pq => $composableBuilder(column: $table.pq, builder: (column) => column);

  GeneratedColumn<String> get presence => $composableBuilder(column: $table.presence, builder: (column) => column);

  GeneratedColumn<String> get json => $composableBuilder(column: $table.json, builder: (column) => column);
}

class $$UsersTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $UsersTable,
          User,
          $$UsersTableFilterComposer,
          $$UsersTableOrderingComposer,
          $$UsersTableAnnotationComposer,
          $$UsersTableCreateCompanionBuilder,
          $$UsersTableUpdateCompanionBuilder,
          (User, BaseReferences<_$CindrlyDatabase, $UsersTable, User>),
          User,
          PrefetchHooks Function()
        > {
  $$UsersTableTableManager(_$CindrlyDatabase db, $UsersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$UsersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$UsersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$UsersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> username = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<String?> publicKey = const Value.absent(),
                Value<String?> signPublicKey = const Value.absent(),
                Value<String?> pq = const Value.absent(),
                Value<String?> presence = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UsersCompanion(
                id: id,
                username: username,
                displayName: displayName,
                publicKey: publicKey,
                signPublicKey: signPublicKey,
                pq: pq,
                presence: presence,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String> username = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<String?> publicKey = const Value.absent(),
                Value<String?> signPublicKey = const Value.absent(),
                Value<String?> pq = const Value.absent(),
                Value<String?> presence = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UsersCompanion.insert(
                id: id,
                username: username,
                displayName: displayName,
                publicKey: publicKey,
                signPublicKey: signPublicKey,
                pq: pq,
                presence: presence,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$UsersTable, User>(table),
                  BaseReferences<_$CindrlyDatabase, $UsersTable, User>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UsersTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $UsersTable,
      User,
      $$UsersTableFilterComposer,
      $$UsersTableOrderingComposer,
      $$UsersTableAnnotationComposer,
      $$UsersTableCreateCompanionBuilder,
      $$UsersTableUpdateCompanionBuilder,
      (User, BaseReferences<_$CindrlyDatabase, $UsersTable, User>),
      User,
      PrefetchHooks Function()
    >;
typedef $$PinsTableCreateCompanionBuilder = PinsCompanion Function({
  required String userId,
  required String publicKey,
  Value<String?> signPublicKey,
  Value<int> rowid,
});
typedef $$PinsTableUpdateCompanionBuilder = PinsCompanion Function({
  Value<String> userId,
  Value<String> publicKey,
  Value<String?> signPublicKey,
  Value<int> rowid,
});

class $$PinsTableFilterComposer extends Composer<_$CindrlyDatabase, $PinsTable> {
  $$PinsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get signPublicKey =>
      $composableBuilder(column: $table.signPublicKey, builder: (column) => ColumnFilters(column));
}

class $$PinsTableOrderingComposer extends Composer<_$CindrlyDatabase, $PinsTable> {
  $$PinsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get signPublicKey =>
      $composableBuilder(column: $table.signPublicKey, builder: (column) => ColumnOrderings(column));
}

class $$PinsTableAnnotationComposer extends Composer<_$CindrlyDatabase, $PinsTable> {
  $$PinsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get userId => $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get publicKey => $composableBuilder(column: $table.publicKey, builder: (column) => column);

  GeneratedColumn<String> get signPublicKey =>
      $composableBuilder(column: $table.signPublicKey, builder: (column) => column);
}

class $$PinsTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $PinsTable,
          Pin,
          $$PinsTableFilterComposer,
          $$PinsTableOrderingComposer,
          $$PinsTableAnnotationComposer,
          $$PinsTableCreateCompanionBuilder,
          $$PinsTableUpdateCompanionBuilder,
          (Pin, BaseReferences<_$CindrlyDatabase, $PinsTable, Pin>),
          Pin,
          PrefetchHooks Function()
        > {
  $$PinsTableTableManager(_$CindrlyDatabase db, $PinsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$PinsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$PinsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$PinsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> userId = const Value.absent(),
            Value<String> publicKey = const Value.absent(),
            Value<String?> signPublicKey = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => PinsCompanion(userId: userId, publicKey: publicKey, signPublicKey: signPublicKey, rowid: rowid),
          createCompanionCallback: ({
            required String userId,
            required String publicKey,
            Value<String?> signPublicKey = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => PinsCompanion.insert(userId: userId, publicKey: publicKey, signPublicKey: signPublicKey, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PinsTable, Pin>(table),
                  BaseReferences<_$CindrlyDatabase, $PinsTable, Pin>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PinsTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $PinsTable,
      Pin,
      $$PinsTableFilterComposer,
      $$PinsTableOrderingComposer,
      $$PinsTableAnnotationComposer,
      $$PinsTableCreateCompanionBuilder,
      $$PinsTableUpdateCompanionBuilder,
      (Pin, BaseReferences<_$CindrlyDatabase, $PinsTable, Pin>),
      Pin,
      PrefetchHooks Function()
    >;
typedef $$ServersTableCreateCompanionBuilder = ServersCompanion Function({
  required String id,
  required String name,
  Value<String?> ownerId,
  Value<int> keyEpoch,
  Value<String> json,
  Value<int> rowid,
});
typedef $$ServersTableUpdateCompanionBuilder = ServersCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String?> ownerId,
  Value<int> keyEpoch,
  Value<String> json,
  Value<int> rowid,
});

class $$ServersTableFilterComposer extends Composer<_$CindrlyDatabase, $ServersTable> {
  $$ServersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get keyEpoch =>
      $composableBuilder(column: $table.keyEpoch, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get json => $composableBuilder(column: $table.json, builder: (column) => ColumnFilters(column));
}

class $$ServersTableOrderingComposer extends Composer<_$CindrlyDatabase, $ServersTable> {
  $$ServersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get keyEpoch =>
      $composableBuilder(column: $table.keyEpoch, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => ColumnOrderings(column));
}

class $$ServersTableAnnotationComposer extends Composer<_$CindrlyDatabase, $ServersTable> {
  $$ServersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name => $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get ownerId => $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<int> get keyEpoch => $composableBuilder(column: $table.keyEpoch, builder: (column) => column);

  GeneratedColumn<String> get json => $composableBuilder(column: $table.json, builder: (column) => column);
}

class $$ServersTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $ServersTable,
          Server,
          $$ServersTableFilterComposer,
          $$ServersTableOrderingComposer,
          $$ServersTableAnnotationComposer,
          $$ServersTableCreateCompanionBuilder,
          $$ServersTableUpdateCompanionBuilder,
          (Server, BaseReferences<_$CindrlyDatabase, $ServersTable, Server>),
          Server,
          PrefetchHooks Function()
        > {
  $$ServersTableTableManager(_$CindrlyDatabase db, $ServersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$ServersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$ServersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$ServersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<String?> ownerId = const Value.absent(),
            Value<int> keyEpoch = const Value.absent(),
            Value<String> json = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => ServersCompanion(id: id, name: name, ownerId: ownerId, keyEpoch: keyEpoch, json: json, rowid: rowid),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String?> ownerId = const Value.absent(),
                Value<int> keyEpoch = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ServersCompanion.insert(
                id: id,
                name: name,
                ownerId: ownerId,
                keyEpoch: keyEpoch,
                json: json,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ServersTable, Server>(table),
                  BaseReferences<_$CindrlyDatabase, $ServersTable, Server>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ServersTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $ServersTable,
      Server,
      $$ServersTableFilterComposer,
      $$ServersTableOrderingComposer,
      $$ServersTableAnnotationComposer,
      $$ServersTableCreateCompanionBuilder,
      $$ServersTableUpdateCompanionBuilder,
      (Server, BaseReferences<_$CindrlyDatabase, $ServersTable, Server>),
      Server,
      PrefetchHooks Function()
    >;
typedef $$ChannelsTableCreateCompanionBuilder = ChannelsCompanion Function({
  required String id,
  required String serverId,
  required String name,
  Value<String> type,
  Value<int> position,
  Value<int> rowid,
});
typedef $$ChannelsTableUpdateCompanionBuilder = ChannelsCompanion Function({
  Value<String> id,
  Value<String> serverId,
  Value<String> name,
  Value<String> type,
  Value<int> position,
  Value<int> rowid,
});

class $$ChannelsTableFilterComposer extends Composer<_$CindrlyDatabase, $ChannelsTable> {
  $$ChannelsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get type => $composableBuilder(column: $table.type, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => ColumnFilters(column));
}

class $$ChannelsTableOrderingComposer extends Composer<_$CindrlyDatabase, $ChannelsTable> {
  $$ChannelsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => ColumnOrderings(column));
}

class $$ChannelsTableAnnotationComposer extends Composer<_$CindrlyDatabase, $ChannelsTable> {
  $$ChannelsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get serverId => $composableBuilder(column: $table.serverId, builder: (column) => column);

  GeneratedColumn<String> get name => $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get type => $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<int> get position => $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$ChannelsTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $ChannelsTable,
          Channel,
          $$ChannelsTableFilterComposer,
          $$ChannelsTableOrderingComposer,
          $$ChannelsTableAnnotationComposer,
          $$ChannelsTableCreateCompanionBuilder,
          $$ChannelsTableUpdateCompanionBuilder,
          (Channel, BaseReferences<_$CindrlyDatabase, $ChannelsTable, Channel>),
          Channel,
          PrefetchHooks Function()
        > {
  $$ChannelsTableTableManager(_$CindrlyDatabase db, $ChannelsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$ChannelsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$ChannelsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$ChannelsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> serverId = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<String> type = const Value.absent(),
            Value<int> position = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => ChannelsCompanion(id: id, serverId: serverId, name: name, type: type, position: position, rowid: rowid),
          createCompanionCallback:
              ({
                required String id,
                required String serverId,
                required String name,
                Value<String> type = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChannelsCompanion.insert(
                id: id,
                serverId: serverId,
                name: name,
                type: type,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChannelsTable, Channel>(table),
                  BaseReferences<_$CindrlyDatabase, $ChannelsTable, Channel>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ChannelsTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $ChannelsTable,
      Channel,
      $$ChannelsTableFilterComposer,
      $$ChannelsTableOrderingComposer,
      $$ChannelsTableAnnotationComposer,
      $$ChannelsTableCreateCompanionBuilder,
      $$ChannelsTableUpdateCompanionBuilder,
      (Channel, BaseReferences<_$CindrlyDatabase, $ChannelsTable, Channel>),
      Channel,
      PrefetchHooks Function()
    >;
typedef $$MembersTableCreateCompanionBuilder = MembersCompanion Function({
  required String serverId,
  required String userId,
  Value<String?> nick,
  Value<int> rowid,
});
typedef $$MembersTableUpdateCompanionBuilder = MembersCompanion Function({
  Value<String> serverId,
  Value<String> userId,
  Value<String?> nick,
  Value<int> rowid,
});

class $$MembersTableFilterComposer extends Composer<_$CindrlyDatabase, $MembersTable> {
  $$MembersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get nick => $composableBuilder(column: $table.nick, builder: (column) => ColumnFilters(column));
}

class $$MembersTableOrderingComposer extends Composer<_$CindrlyDatabase, $MembersTable> {
  $$MembersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get nick =>
      $composableBuilder(column: $table.nick, builder: (column) => ColumnOrderings(column));
}

class $$MembersTableAnnotationComposer extends Composer<_$CindrlyDatabase, $MembersTable> {
  $$MembersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get serverId => $composableBuilder(column: $table.serverId, builder: (column) => column);

  GeneratedColumn<String> get userId => $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get nick => $composableBuilder(column: $table.nick, builder: (column) => column);
}

class $$MembersTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $MembersTable,
          Member,
          $$MembersTableFilterComposer,
          $$MembersTableOrderingComposer,
          $$MembersTableAnnotationComposer,
          $$MembersTableCreateCompanionBuilder,
          $$MembersTableUpdateCompanionBuilder,
          (Member, BaseReferences<_$CindrlyDatabase, $MembersTable, Member>),
          Member,
          PrefetchHooks Function()
        > {
  $$MembersTableTableManager(_$CindrlyDatabase db, $MembersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$MembersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$MembersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$MembersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> serverId = const Value.absent(),
            Value<String> userId = const Value.absent(),
            Value<String?> nick = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => MembersCompanion(serverId: serverId, userId: userId, nick: nick, rowid: rowid),
          createCompanionCallback: ({
            required String serverId,
            required String userId,
            Value<String?> nick = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => MembersCompanion.insert(serverId: serverId, userId: userId, nick: nick, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MembersTable, Member>(table),
                  BaseReferences<_$CindrlyDatabase, $MembersTable, Member>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MembersTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $MembersTable,
      Member,
      $$MembersTableFilterComposer,
      $$MembersTableOrderingComposer,
      $$MembersTableAnnotationComposer,
      $$MembersTableCreateCompanionBuilder,
      $$MembersTableUpdateCompanionBuilder,
      (Member, BaseReferences<_$CindrlyDatabase, $MembersTable, Member>),
      Member,
      PrefetchHooks Function()
    >;
typedef $$DmsTableCreateCompanionBuilder = DmsCompanion Function({
  required String id,
  required String userId,
  Value<bool> seenPq,
  Value<int?> lastAt,
  Value<int> rowid,
});
typedef $$DmsTableUpdateCompanionBuilder = DmsCompanion Function({
  Value<String> id,
  Value<String> userId,
  Value<bool> seenPq,
  Value<int?> lastAt,
  Value<int> rowid,
});

class $$DmsTableFilterComposer extends Composer<_$CindrlyDatabase, $DmsTable> {
  $$DmsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get seenPq =>
      $composableBuilder(column: $table.seenPq, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastAt =>
      $composableBuilder(column: $table.lastAt, builder: (column) => ColumnFilters(column));
}

class $$DmsTableOrderingComposer extends Composer<_$CindrlyDatabase, $DmsTable> {
  $$DmsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get seenPq =>
      $composableBuilder(column: $table.seenPq, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastAt =>
      $composableBuilder(column: $table.lastAt, builder: (column) => ColumnOrderings(column));
}

class $$DmsTableAnnotationComposer extends Composer<_$CindrlyDatabase, $DmsTable> {
  $$DmsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get userId => $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<bool> get seenPq => $composableBuilder(column: $table.seenPq, builder: (column) => column);

  GeneratedColumn<int> get lastAt => $composableBuilder(column: $table.lastAt, builder: (column) => column);
}

class $$DmsTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $DmsTable,
          Dm,
          $$DmsTableFilterComposer,
          $$DmsTableOrderingComposer,
          $$DmsTableAnnotationComposer,
          $$DmsTableCreateCompanionBuilder,
          $$DmsTableUpdateCompanionBuilder,
          (Dm, BaseReferences<_$CindrlyDatabase, $DmsTable, Dm>),
          Dm,
          PrefetchHooks Function()
        > {
  $$DmsTableTableManager(_$CindrlyDatabase db, $DmsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$DmsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$DmsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$DmsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> userId = const Value.absent(),
            Value<bool> seenPq = const Value.absent(),
            Value<int?> lastAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => DmsCompanion(id: id, userId: userId, seenPq: seenPq, lastAt: lastAt, rowid: rowid),
          createCompanionCallback: ({
            required String id,
            required String userId,
            Value<bool> seenPq = const Value.absent(),
            Value<int?> lastAt = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => DmsCompanion.insert(id: id, userId: userId, seenPq: seenPq, lastAt: lastAt, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) =>
                    (e.readTable<$DmsTable, Dm>(table), BaseReferences<_$CindrlyDatabase, $DmsTable, Dm>(db, table, e)),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DmsTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $DmsTable,
      Dm,
      $$DmsTableFilterComposer,
      $$DmsTableOrderingComposer,
      $$DmsTableAnnotationComposer,
      $$DmsTableCreateCompanionBuilder,
      $$DmsTableUpdateCompanionBuilder,
      (Dm, BaseReferences<_$CindrlyDatabase, $DmsTable, Dm>),
      Dm,
      PrefetchHooks Function()
    >;
typedef $$MessagesTableCreateCompanionBuilder = MessagesCompanion Function({
  required String id,
  required String conversationId,
  required String kind,
  Value<String?> serverId,
  required String authorId,
  required String ciphertext,
  Value<int?> epoch,
  required int createdAt,
  Value<int?> editedAt,
  Value<String?> replyTo,
  Value<String?> threadId,
  Value<String?> body,
  Value<String?> format,
  Value<bool> verified,
  Value<int> rowid,
});
typedef $$MessagesTableUpdateCompanionBuilder = MessagesCompanion Function({
  Value<String> id,
  Value<String> conversationId,
  Value<String> kind,
  Value<String?> serverId,
  Value<String> authorId,
  Value<String> ciphertext,
  Value<int?> epoch,
  Value<int> createdAt,
  Value<int?> editedAt,
  Value<String?> replyTo,
  Value<String?> threadId,
  Value<String?> body,
  Value<String?> format,
  Value<bool> verified,
  Value<int> rowid,
});

class $$MessagesTableFilterComposer extends Composer<_$CindrlyDatabase, $MessagesTable> {
  $$MessagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ciphertext =>
      $composableBuilder(column: $table.ciphertext, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get epoch => $composableBuilder(column: $table.epoch, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get editedAt =>
      $composableBuilder(column: $table.editedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get replyTo =>
      $composableBuilder(column: $table.replyTo, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get body => $composableBuilder(column: $table.body, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get format =>
      $composableBuilder(column: $table.format, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get verified =>
      $composableBuilder(column: $table.verified, builder: (column) => ColumnFilters(column));
}

class $$MessagesTableOrderingComposer extends Composer<_$CindrlyDatabase, $MessagesTable> {
  $$MessagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ciphertext =>
      $composableBuilder(column: $table.ciphertext, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get epoch =>
      $composableBuilder(column: $table.epoch, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get editedAt =>
      $composableBuilder(column: $table.editedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get replyTo =>
      $composableBuilder(column: $table.replyTo, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get format =>
      $composableBuilder(column: $table.format, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get verified =>
      $composableBuilder(column: $table.verified, builder: (column) => ColumnOrderings(column));
}

class $$MessagesTableAnnotationComposer extends Composer<_$CindrlyDatabase, $MessagesTable> {
  $$MessagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => column);

  GeneratedColumn<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get serverId => $composableBuilder(column: $table.serverId, builder: (column) => column);

  GeneratedColumn<String> get authorId => $composableBuilder(column: $table.authorId, builder: (column) => column);

  GeneratedColumn<String> get ciphertext => $composableBuilder(column: $table.ciphertext, builder: (column) => column);

  GeneratedColumn<int> get epoch => $composableBuilder(column: $table.epoch, builder: (column) => column);

  GeneratedColumn<int> get createdAt => $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get editedAt => $composableBuilder(column: $table.editedAt, builder: (column) => column);

  GeneratedColumn<String> get replyTo => $composableBuilder(column: $table.replyTo, builder: (column) => column);

  GeneratedColumn<String> get threadId => $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<String> get body => $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get format => $composableBuilder(column: $table.format, builder: (column) => column);

  GeneratedColumn<bool> get verified => $composableBuilder(column: $table.verified, builder: (column) => column);
}

class $$MessagesTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $MessagesTable,
          Message,
          $$MessagesTableFilterComposer,
          $$MessagesTableOrderingComposer,
          $$MessagesTableAnnotationComposer,
          $$MessagesTableCreateCompanionBuilder,
          $$MessagesTableUpdateCompanionBuilder,
          (Message, BaseReferences<_$CindrlyDatabase, $MessagesTable, Message>),
          Message,
          PrefetchHooks Function()
        > {
  $$MessagesTableTableManager(_$CindrlyDatabase db, $MessagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$MessagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$MessagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$MessagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> serverId = const Value.absent(),
                Value<String> authorId = const Value.absent(),
                Value<String> ciphertext = const Value.absent(),
                Value<int?> epoch = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> editedAt = const Value.absent(),
                Value<String?> replyTo = const Value.absent(),
                Value<String?> threadId = const Value.absent(),
                Value<String?> body = const Value.absent(),
                Value<String?> format = const Value.absent(),
                Value<bool> verified = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion(
                id: id,
                conversationId: conversationId,
                kind: kind,
                serverId: serverId,
                authorId: authorId,
                ciphertext: ciphertext,
                epoch: epoch,
                createdAt: createdAt,
                editedAt: editedAt,
                replyTo: replyTo,
                threadId: threadId,
                body: body,
                format: format,
                verified: verified,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String conversationId,
                required String kind,
                Value<String?> serverId = const Value.absent(),
                required String authorId,
                required String ciphertext,
                Value<int?> epoch = const Value.absent(),
                required int createdAt,
                Value<int?> editedAt = const Value.absent(),
                Value<String?> replyTo = const Value.absent(),
                Value<String?> threadId = const Value.absent(),
                Value<String?> body = const Value.absent(),
                Value<String?> format = const Value.absent(),
                Value<bool> verified = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion.insert(
                id: id,
                conversationId: conversationId,
                kind: kind,
                serverId: serverId,
                authorId: authorId,
                ciphertext: ciphertext,
                epoch: epoch,
                createdAt: createdAt,
                editedAt: editedAt,
                replyTo: replyTo,
                threadId: threadId,
                body: body,
                format: format,
                verified: verified,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MessagesTable, Message>(table),
                  BaseReferences<_$CindrlyDatabase, $MessagesTable, Message>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MessagesTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $MessagesTable,
      Message,
      $$MessagesTableFilterComposer,
      $$MessagesTableOrderingComposer,
      $$MessagesTableAnnotationComposer,
      $$MessagesTableCreateCompanionBuilder,
      $$MessagesTableUpdateCompanionBuilder,
      (Message, BaseReferences<_$CindrlyDatabase, $MessagesTable, Message>),
      Message,
      PrefetchHooks Function()
    >;
typedef $$GroupKeysTableCreateCompanionBuilder = GroupKeysCompanion Function({
  required String serverId,
  required int epoch,
  required Uint8List raw,
  required String wrapperId,
  Value<int> rowid,
});
typedef $$GroupKeysTableUpdateCompanionBuilder = GroupKeysCompanion Function({
  Value<String> serverId,
  Value<int> epoch,
  Value<Uint8List> raw,
  Value<String> wrapperId,
  Value<int> rowid,
});

class $$GroupKeysTableFilterComposer extends Composer<_$CindrlyDatabase, $GroupKeysTable> {
  $$GroupKeysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get epoch => $composableBuilder(column: $table.epoch, builder: (column) => ColumnFilters(column));

  ColumnFilters<Uint8List> get raw =>
      $composableBuilder(column: $table.raw, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get wrapperId =>
      $composableBuilder(column: $table.wrapperId, builder: (column) => ColumnFilters(column));
}

class $$GroupKeysTableOrderingComposer extends Composer<_$CindrlyDatabase, $GroupKeysTable> {
  $$GroupKeysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get epoch =>
      $composableBuilder(column: $table.epoch, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<Uint8List> get raw =>
      $composableBuilder(column: $table.raw, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get wrapperId =>
      $composableBuilder(column: $table.wrapperId, builder: (column) => ColumnOrderings(column));
}

class $$GroupKeysTableAnnotationComposer extends Composer<_$CindrlyDatabase, $GroupKeysTable> {
  $$GroupKeysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get serverId => $composableBuilder(column: $table.serverId, builder: (column) => column);

  GeneratedColumn<int> get epoch => $composableBuilder(column: $table.epoch, builder: (column) => column);

  GeneratedColumn<Uint8List> get raw => $composableBuilder(column: $table.raw, builder: (column) => column);

  GeneratedColumn<String> get wrapperId => $composableBuilder(column: $table.wrapperId, builder: (column) => column);
}

class $$GroupKeysTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $GroupKeysTable,
          GroupKey,
          $$GroupKeysTableFilterComposer,
          $$GroupKeysTableOrderingComposer,
          $$GroupKeysTableAnnotationComposer,
          $$GroupKeysTableCreateCompanionBuilder,
          $$GroupKeysTableUpdateCompanionBuilder,
          (GroupKey, BaseReferences<_$CindrlyDatabase, $GroupKeysTable, GroupKey>),
          GroupKey,
          PrefetchHooks Function()
        > {
  $$GroupKeysTableTableManager(_$CindrlyDatabase db, $GroupKeysTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$GroupKeysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$GroupKeysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$GroupKeysTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> serverId = const Value.absent(),
            Value<int> epoch = const Value.absent(),
            Value<Uint8List> raw = const Value.absent(),
            Value<String> wrapperId = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => GroupKeysCompanion(serverId: serverId, epoch: epoch, raw: raw, wrapperId: wrapperId, rowid: rowid),
          createCompanionCallback:
              ({
                required String serverId,
                required int epoch,
                required Uint8List raw,
                required String wrapperId,
                Value<int> rowid = const Value.absent(),
              }) => GroupKeysCompanion.insert(
                serverId: serverId,
                epoch: epoch,
                raw: raw,
                wrapperId: wrapperId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$GroupKeysTable, GroupKey>(table),
                  BaseReferences<_$CindrlyDatabase, $GroupKeysTable, GroupKey>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$GroupKeysTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $GroupKeysTable,
      GroupKey,
      $$GroupKeysTableFilterComposer,
      $$GroupKeysTableOrderingComposer,
      $$GroupKeysTableAnnotationComposer,
      $$GroupKeysTableCreateCompanionBuilder,
      $$GroupKeysTableUpdateCompanionBuilder,
      (GroupKey, BaseReferences<_$CindrlyDatabase, $GroupKeysTable, GroupKey>),
      GroupKey,
      PrefetchHooks Function()
    >;
typedef $$RelationshipsTableCreateCompanionBuilder = RelationshipsCompanion Function({
  required String userId,
  required String type,
  Value<int> rowid,
});
typedef $$RelationshipsTableUpdateCompanionBuilder = RelationshipsCompanion Function({
  Value<String> userId,
  Value<String> type,
  Value<int> rowid,
});

class $$RelationshipsTableFilterComposer extends Composer<_$CindrlyDatabase, $RelationshipsTable> {
  $$RelationshipsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get type => $composableBuilder(column: $table.type, builder: (column) => ColumnFilters(column));
}

class $$RelationshipsTableOrderingComposer extends Composer<_$CindrlyDatabase, $RelationshipsTable> {
  $$RelationshipsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => ColumnOrderings(column));
}

class $$RelationshipsTableAnnotationComposer extends Composer<_$CindrlyDatabase, $RelationshipsTable> {
  $$RelationshipsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get userId => $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get type => $composableBuilder(column: $table.type, builder: (column) => column);
}

class $$RelationshipsTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $RelationshipsTable,
          Relationship,
          $$RelationshipsTableFilterComposer,
          $$RelationshipsTableOrderingComposer,
          $$RelationshipsTableAnnotationComposer,
          $$RelationshipsTableCreateCompanionBuilder,
          $$RelationshipsTableUpdateCompanionBuilder,
          (Relationship, BaseReferences<_$CindrlyDatabase, $RelationshipsTable, Relationship>),
          Relationship,
          PrefetchHooks Function()
        > {
  $$RelationshipsTableTableManager(_$CindrlyDatabase db, $RelationshipsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$RelationshipsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$RelationshipsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$RelationshipsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> userId = const Value.absent(),
            Value<String> type = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => RelationshipsCompanion(userId: userId, type: type, rowid: rowid),
          createCompanionCallback: ({
            required String userId,
            required String type,
            Value<int> rowid = const Value.absent(),
          }) => RelationshipsCompanion.insert(userId: userId, type: type, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RelationshipsTable, Relationship>(table),
                  BaseReferences<_$CindrlyDatabase, $RelationshipsTable, Relationship>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RelationshipsTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $RelationshipsTable,
      Relationship,
      $$RelationshipsTableFilterComposer,
      $$RelationshipsTableOrderingComposer,
      $$RelationshipsTableAnnotationComposer,
      $$RelationshipsTableCreateCompanionBuilder,
      $$RelationshipsTableUpdateCompanionBuilder,
      (Relationship, BaseReferences<_$CindrlyDatabase, $RelationshipsTable, Relationship>),
      Relationship,
      PrefetchHooks Function()
    >;
typedef $$ReadStatesTableCreateCompanionBuilder = ReadStatesCompanion Function({
  required String conversationId,
  Value<String?> lastReadId,
  Value<int> unread,
  Value<int> mentions,
  Value<int> rowid,
});
typedef $$ReadStatesTableUpdateCompanionBuilder = ReadStatesCompanion Function({
  Value<String> conversationId,
  Value<String?> lastReadId,
  Value<int> unread,
  Value<int> mentions,
  Value<int> rowid,
});

class $$ReadStatesTableFilterComposer extends Composer<_$CindrlyDatabase, $ReadStatesTable> {
  $$ReadStatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastReadId =>
      $composableBuilder(column: $table.lastReadId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get unread =>
      $composableBuilder(column: $table.unread, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get mentions =>
      $composableBuilder(column: $table.mentions, builder: (column) => ColumnFilters(column));
}

class $$ReadStatesTableOrderingComposer extends Composer<_$CindrlyDatabase, $ReadStatesTable> {
  $$ReadStatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastReadId =>
      $composableBuilder(column: $table.lastReadId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get unread =>
      $composableBuilder(column: $table.unread, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get mentions =>
      $composableBuilder(column: $table.mentions, builder: (column) => ColumnOrderings(column));
}

class $$ReadStatesTableAnnotationComposer extends Composer<_$CindrlyDatabase, $ReadStatesTable> {
  $$ReadStatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => column);

  GeneratedColumn<String> get lastReadId => $composableBuilder(column: $table.lastReadId, builder: (column) => column);

  GeneratedColumn<int> get unread => $composableBuilder(column: $table.unread, builder: (column) => column);

  GeneratedColumn<int> get mentions => $composableBuilder(column: $table.mentions, builder: (column) => column);
}

class $$ReadStatesTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $ReadStatesTable,
          ReadState,
          $$ReadStatesTableFilterComposer,
          $$ReadStatesTableOrderingComposer,
          $$ReadStatesTableAnnotationComposer,
          $$ReadStatesTableCreateCompanionBuilder,
          $$ReadStatesTableUpdateCompanionBuilder,
          (ReadState, BaseReferences<_$CindrlyDatabase, $ReadStatesTable, ReadState>),
          ReadState,
          PrefetchHooks Function()
        > {
  $$ReadStatesTableTableManager(_$CindrlyDatabase db, $ReadStatesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$ReadStatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$ReadStatesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$ReadStatesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> conversationId = const Value.absent(),
                Value<String?> lastReadId = const Value.absent(),
                Value<int> unread = const Value.absent(),
                Value<int> mentions = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadStatesCompanion(
                conversationId: conversationId,
                lastReadId: lastReadId,
                unread: unread,
                mentions: mentions,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String conversationId,
                Value<String?> lastReadId = const Value.absent(),
                Value<int> unread = const Value.absent(),
                Value<int> mentions = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadStatesCompanion.insert(
                conversationId: conversationId,
                lastReadId: lastReadId,
                unread: unread,
                mentions: mentions,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReadStatesTable, ReadState>(table),
                  BaseReferences<_$CindrlyDatabase, $ReadStatesTable, ReadState>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReadStatesTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $ReadStatesTable,
      ReadState,
      $$ReadStatesTableFilterComposer,
      $$ReadStatesTableOrderingComposer,
      $$ReadStatesTableAnnotationComposer,
      $$ReadStatesTableCreateCompanionBuilder,
      $$ReadStatesTableUpdateCompanionBuilder,
      (ReadState, BaseReferences<_$CindrlyDatabase, $ReadStatesTable, ReadState>),
      ReadState,
      PrefetchHooks Function()
    >;

class $CindrlyDatabaseManager {
  final _$CindrlyDatabase _db;
  $CindrlyDatabaseManager(this._db);
  $$MetaTableTableManager get meta => $$MetaTableTableManager(_db, _db.meta);
  $$UsersTableTableManager get users => $$UsersTableTableManager(_db, _db.users);
  $$PinsTableTableManager get pins => $$PinsTableTableManager(_db, _db.pins);
  $$ServersTableTableManager get servers => $$ServersTableTableManager(_db, _db.servers);
  $$ChannelsTableTableManager get channels => $$ChannelsTableTableManager(_db, _db.channels);
  $$MembersTableTableManager get members => $$MembersTableTableManager(_db, _db.members);
  $$DmsTableTableManager get dms => $$DmsTableTableManager(_db, _db.dms);
  $$MessagesTableTableManager get messages => $$MessagesTableTableManager(_db, _db.messages);
  $$GroupKeysTableTableManager get groupKeys => $$GroupKeysTableTableManager(_db, _db.groupKeys);
  $$RelationshipsTableTableManager get relationships => $$RelationshipsTableTableManager(_db, _db.relationships);
  $$ReadStatesTableTableManager get readStates => $$ReadStatesTableTableManager(_db, _db.readStates);
}
