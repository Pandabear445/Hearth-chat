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
  static const VerificationMeta _avatarMeta = const VerificationMeta('avatar');
  @override
  late final GeneratedColumn<String> avatar = GeneratedColumn<String>(
    'avatar',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _customStatusMeta = const VerificationMeta('customStatus');
  @override
  late final GeneratedColumn<String> customStatus = GeneratedColumn<String>(
    'custom_status',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _botMeta = const VerificationMeta('bot');
  @override
  late final GeneratedColumn<bool> bot = GeneratedColumn<bool>(
    'bot',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('CHECK ("bot" IN (0, 1))'),
    defaultValue: const Constant(false),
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
  List<GeneratedColumn> get $columns => [
    id,
    username,
    displayName,
    publicKey,
    signPublicKey,
    pq,
    presence,
    avatar,
    status,
    customStatus,
    bot,
    json,
  ];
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
    if (data.containsKey('avatar')) {
      context.handle(_avatarMeta, avatar.isAcceptableOrUnknown(data['avatar']!, _avatarMeta));
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta, status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    }
    if (data.containsKey('custom_status')) {
      context.handle(_customStatusMeta, customStatus.isAcceptableOrUnknown(data['custom_status']!, _customStatusMeta));
    }
    if (data.containsKey('bot')) {
      context.handle(_botMeta, bot.isAcceptableOrUnknown(data['bot']!, _botMeta));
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
      avatar: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}avatar']),
      status: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}status']),
      customStatus: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}custom_status']),
      bot: attachedDatabase.typeMapping.read(DriftSqlType.bool, data['${effectivePrefix}bot'])!,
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

  /// v2 (LISTS): avatar hash/url, status (online/idle/dnd/invisible), custom status text, bot account.
  final String? avatar;
  final String? status;
  final String? customStatus;
  final bool bot;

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
    this.avatar,
    this.status,
    this.customStatus,
    required this.bot,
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
    if (!nullToAbsent || avatar != null) {
      map['avatar'] = Variable<String>(avatar);
    }
    if (!nullToAbsent || status != null) {
      map['status'] = Variable<String>(status);
    }
    if (!nullToAbsent || customStatus != null) {
      map['custom_status'] = Variable<String>(customStatus);
    }
    map['bot'] = Variable<bool>(bot);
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
      avatar: avatar == null && nullToAbsent ? const Value.absent() : Value(avatar),
      status: status == null && nullToAbsent ? const Value.absent() : Value(status),
      customStatus: customStatus == null && nullToAbsent ? const Value.absent() : Value(customStatus),
      bot: Value(bot),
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
      avatar: serializer.fromJson<String?>(json['avatar']),
      status: serializer.fromJson<String?>(json['status']),
      customStatus: serializer.fromJson<String?>(json['customStatus']),
      bot: serializer.fromJson<bool>(json['bot']),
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
      'avatar': serializer.toJson<String?>(avatar),
      'status': serializer.toJson<String?>(status),
      'customStatus': serializer.toJson<String?>(customStatus),
      'bot': serializer.toJson<bool>(bot),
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
    Value<String?> avatar = const Value.absent(),
    Value<String?> status = const Value.absent(),
    Value<String?> customStatus = const Value.absent(),
    bool? bot,
    String? json,
  }) => User(
    id: id ?? this.id,
    username: username ?? this.username,
    displayName: displayName.present ? displayName.value : this.displayName,
    publicKey: publicKey.present ? publicKey.value : this.publicKey,
    signPublicKey: signPublicKey.present ? signPublicKey.value : this.signPublicKey,
    pq: pq.present ? pq.value : this.pq,
    presence: presence.present ? presence.value : this.presence,
    avatar: avatar.present ? avatar.value : this.avatar,
    status: status.present ? status.value : this.status,
    customStatus: customStatus.present ? customStatus.value : this.customStatus,
    bot: bot ?? this.bot,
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
      avatar: data.avatar.present ? data.avatar.value : this.avatar,
      status: data.status.present ? data.status.value : this.status,
      customStatus: data.customStatus.present ? data.customStatus.value : this.customStatus,
      bot: data.bot.present ? data.bot.value : this.bot,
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
          ..write('avatar: $avatar, ')
          ..write('status: $status, ')
          ..write('customStatus: $customStatus, ')
          ..write('bot: $bot, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    username,
    displayName,
    publicKey,
    signPublicKey,
    pq,
    presence,
    avatar,
    status,
    customStatus,
    bot,
    json,
  );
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
          other.avatar == this.avatar &&
          other.status == this.status &&
          other.customStatus == this.customStatus &&
          other.bot == this.bot &&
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
  final Value<String?> avatar;
  final Value<String?> status;
  final Value<String?> customStatus;
  final Value<bool> bot;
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
    this.avatar = const Value.absent(),
    this.status = const Value.absent(),
    this.customStatus = const Value.absent(),
    this.bot = const Value.absent(),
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
    this.avatar = const Value.absent(),
    this.status = const Value.absent(),
    this.customStatus = const Value.absent(),
    this.bot = const Value.absent(),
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
    Expression<String>? avatar,
    Expression<String>? status,
    Expression<String>? customStatus,
    Expression<bool>? bot,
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
      if (avatar != null) 'avatar': avatar,
      if (status != null) 'status': status,
      if (customStatus != null) 'custom_status': customStatus,
      if (bot != null) 'bot': bot,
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
    Value<String?>? avatar,
    Value<String?>? status,
    Value<String?>? customStatus,
    Value<bool>? bot,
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
      avatar: avatar ?? this.avatar,
      status: status ?? this.status,
      customStatus: customStatus ?? this.customStatus,
      bot: bot ?? this.bot,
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
    if (avatar.present) {
      map['avatar'] = Variable<String>(avatar.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (customStatus.present) {
      map['custom_status'] = Variable<String>(customStatus.value);
    }
    if (bot.present) {
      map['bot'] = Variable<bool>(bot.value);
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
          ..write('avatar: $avatar, ')
          ..write('status: $status, ')
          ..write('customStatus: $customStatus, ')
          ..write('bot: $bot, ')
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
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('server'),
  );
  static const VerificationMeta _iconMeta = const VerificationMeta('icon');
  @override
  late final GeneratedColumn<String> icon = GeneratedColumn<String>(
    'icon',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
  List<GeneratedColumn> get $columns => [id, name, ownerId, keyEpoch, json, kind, icon, position];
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
    if (data.containsKey('kind')) {
      context.handle(_kindMeta, kind.isAcceptableOrUnknown(data['kind']!, _kindMeta));
    }
    if (data.containsKey('icon')) {
      context.handle(_iconMeta, icon.isAcceptableOrUnknown(data['icon']!, _iconMeta));
    }
    if (data.containsKey('position')) {
      context.handle(_positionMeta, position.isAcceptableOrUnknown(data['position']!, _positionMeta));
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
      kind: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}kind'])!,
      icon: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}icon']),
      position: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}position'])!,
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

  /// v2 (LISTS): 'server' or 'group'; icon; rail position.
  final String kind;
  final String? icon;
  final int position;
  const Server({
    required this.id,
    required this.name,
    this.ownerId,
    required this.keyEpoch,
    required this.json,
    required this.kind,
    this.icon,
    required this.position,
  });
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
    map['kind'] = Variable<String>(kind);
    if (!nullToAbsent || icon != null) {
      map['icon'] = Variable<String>(icon);
    }
    map['position'] = Variable<int>(position);
    return map;
  }

  ServersCompanion toCompanion(bool nullToAbsent) {
    return ServersCompanion(
      id: Value(id),
      name: Value(name),
      ownerId: ownerId == null && nullToAbsent ? const Value.absent() : Value(ownerId),
      keyEpoch: Value(keyEpoch),
      json: Value(json),
      kind: Value(kind),
      icon: icon == null && nullToAbsent ? const Value.absent() : Value(icon),
      position: Value(position),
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
      kind: serializer.fromJson<String>(json['kind']),
      icon: serializer.fromJson<String?>(json['icon']),
      position: serializer.fromJson<int>(json['position']),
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
      'kind': serializer.toJson<String>(kind),
      'icon': serializer.toJson<String?>(icon),
      'position': serializer.toJson<int>(position),
    };
  }

  Server copyWith({
    String? id,
    String? name,
    Value<String?> ownerId = const Value.absent(),
    int? keyEpoch,
    String? json,
    String? kind,
    Value<String?> icon = const Value.absent(),
    int? position,
  }) => Server(
    id: id ?? this.id,
    name: name ?? this.name,
    ownerId: ownerId.present ? ownerId.value : this.ownerId,
    keyEpoch: keyEpoch ?? this.keyEpoch,
    json: json ?? this.json,
    kind: kind ?? this.kind,
    icon: icon.present ? icon.value : this.icon,
    position: position ?? this.position,
  );
  Server copyWithCompanion(ServersCompanion data) {
    return Server(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      keyEpoch: data.keyEpoch.present ? data.keyEpoch.value : this.keyEpoch,
      json: data.json.present ? data.json.value : this.json,
      kind: data.kind.present ? data.kind.value : this.kind,
      icon: data.icon.present ? data.icon.value : this.icon,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Server(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('ownerId: $ownerId, ')
          ..write('keyEpoch: $keyEpoch, ')
          ..write('json: $json, ')
          ..write('kind: $kind, ')
          ..write('icon: $icon, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, ownerId, keyEpoch, json, kind, icon, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Server &&
          other.id == this.id &&
          other.name == this.name &&
          other.ownerId == this.ownerId &&
          other.keyEpoch == this.keyEpoch &&
          other.json == this.json &&
          other.kind == this.kind &&
          other.icon == this.icon &&
          other.position == this.position);
}

class ServersCompanion extends UpdateCompanion<Server> {
  final Value<String> id;
  final Value<String> name;
  final Value<String?> ownerId;
  final Value<int> keyEpoch;
  final Value<String> json;
  final Value<String> kind;
  final Value<String?> icon;
  final Value<int> position;
  final Value<int> rowid;
  const ServersCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.keyEpoch = const Value.absent(),
    this.json = const Value.absent(),
    this.kind = const Value.absent(),
    this.icon = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ServersCompanion.insert({
    required String id,
    required String name,
    this.ownerId = const Value.absent(),
    this.keyEpoch = const Value.absent(),
    this.json = const Value.absent(),
    this.kind = const Value.absent(),
    this.icon = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name);
  static Insertable<Server> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? ownerId,
    Expression<int>? keyEpoch,
    Expression<String>? json,
    Expression<String>? kind,
    Expression<String>? icon,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (ownerId != null) 'owner_id': ownerId,
      if (keyEpoch != null) 'key_epoch': keyEpoch,
      if (json != null) 'json': json,
      if (kind != null) 'kind': kind,
      if (icon != null) 'icon': icon,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ServersCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String?>? ownerId,
    Value<int>? keyEpoch,
    Value<String>? json,
    Value<String>? kind,
    Value<String?>? icon,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return ServersCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      ownerId: ownerId ?? this.ownerId,
      keyEpoch: keyEpoch ?? this.keyEpoch,
      json: json ?? this.json,
      kind: kind ?? this.kind,
      icon: icon ?? this.icon,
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
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (icon.present) {
      map['icon'] = Variable<String>(icon.value);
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
    return (StringBuffer('ServersCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('ownerId: $ownerId, ')
          ..write('keyEpoch: $keyEpoch, ')
          ..write('json: $json, ')
          ..write('kind: $kind, ')
          ..write('icon: $icon, ')
          ..write('position: $position, ')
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
  static const VerificationMeta _categoryIdMeta = const VerificationMeta('categoryId');
  @override
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'category_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _topicMeta = const VerificationMeta('topic');
  @override
  late final GeneratedColumn<String> topic = GeneratedColumn<String>(
    'topic',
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
  List<GeneratedColumn> get $columns => [id, serverId, name, type, position, categoryId, topic, json];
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
    if (data.containsKey('category_id')) {
      context.handle(_categoryIdMeta, categoryId.isAcceptableOrUnknown(data['category_id']!, _categoryIdMeta));
    }
    if (data.containsKey('topic')) {
      context.handle(_topicMeta, topic.isAcceptableOrUnknown(data['topic']!, _topicMeta));
    }
    if (data.containsKey('json')) {
      context.handle(_jsonMeta, json.isAcceptableOrUnknown(data['json']!, _jsonMeta));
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
      categoryId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}category_id']),
      topic: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}topic']),
      json: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}json'])!,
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

  /// v2 (LISTS): its category, topic, and the rest (permissions, slow mode, timer) as the server sent it.
  final String? categoryId;
  final String? topic;
  final String json;
  const Channel({
    required this.id,
    required this.serverId,
    required this.name,
    required this.type,
    required this.position,
    this.categoryId,
    this.topic,
    required this.json,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['server_id'] = Variable<String>(serverId);
    map['name'] = Variable<String>(name);
    map['type'] = Variable<String>(type);
    map['position'] = Variable<int>(position);
    if (!nullToAbsent || categoryId != null) {
      map['category_id'] = Variable<String>(categoryId);
    }
    if (!nullToAbsent || topic != null) {
      map['topic'] = Variable<String>(topic);
    }
    map['json'] = Variable<String>(json);
    return map;
  }

  ChannelsCompanion toCompanion(bool nullToAbsent) {
    return ChannelsCompanion(
      id: Value(id),
      serverId: Value(serverId),
      name: Value(name),
      type: Value(type),
      position: Value(position),
      categoryId: categoryId == null && nullToAbsent ? const Value.absent() : Value(categoryId),
      topic: topic == null && nullToAbsent ? const Value.absent() : Value(topic),
      json: Value(json),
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
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      topic: serializer.fromJson<String?>(json['topic']),
      json: serializer.fromJson<String>(json['json']),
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
      'categoryId': serializer.toJson<String?>(categoryId),
      'topic': serializer.toJson<String?>(topic),
      'json': serializer.toJson<String>(json),
    };
  }

  Channel copyWith({
    String? id,
    String? serverId,
    String? name,
    String? type,
    int? position,
    Value<String?> categoryId = const Value.absent(),
    Value<String?> topic = const Value.absent(),
    String? json,
  }) => Channel(
    id: id ?? this.id,
    serverId: serverId ?? this.serverId,
    name: name ?? this.name,
    type: type ?? this.type,
    position: position ?? this.position,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    topic: topic.present ? topic.value : this.topic,
    json: json ?? this.json,
  );
  Channel copyWithCompanion(ChannelsCompanion data) {
    return Channel(
      id: data.id.present ? data.id.value : this.id,
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      name: data.name.present ? data.name.value : this.name,
      type: data.type.present ? data.type.value : this.type,
      position: data.position.present ? data.position.value : this.position,
      categoryId: data.categoryId.present ? data.categoryId.value : this.categoryId,
      topic: data.topic.present ? data.topic.value : this.topic,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Channel(')
          ..write('id: $id, ')
          ..write('serverId: $serverId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('position: $position, ')
          ..write('categoryId: $categoryId, ')
          ..write('topic: $topic, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, serverId, name, type, position, categoryId, topic, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Channel &&
          other.id == this.id &&
          other.serverId == this.serverId &&
          other.name == this.name &&
          other.type == this.type &&
          other.position == this.position &&
          other.categoryId == this.categoryId &&
          other.topic == this.topic &&
          other.json == this.json);
}

class ChannelsCompanion extends UpdateCompanion<Channel> {
  final Value<String> id;
  final Value<String> serverId;
  final Value<String> name;
  final Value<String> type;
  final Value<int> position;
  final Value<String?> categoryId;
  final Value<String?> topic;
  final Value<String> json;
  final Value<int> rowid;
  const ChannelsCompanion({
    this.id = const Value.absent(),
    this.serverId = const Value.absent(),
    this.name = const Value.absent(),
    this.type = const Value.absent(),
    this.position = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.topic = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChannelsCompanion.insert({
    required String id,
    required String serverId,
    required String name,
    this.type = const Value.absent(),
    this.position = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.topic = const Value.absent(),
    this.json = const Value.absent(),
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
    Expression<String>? categoryId,
    Expression<String>? topic,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (serverId != null) 'server_id': serverId,
      if (name != null) 'name': name,
      if (type != null) 'type': type,
      if (position != null) 'position': position,
      if (categoryId != null) 'category_id': categoryId,
      if (topic != null) 'topic': topic,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChannelsCompanion copyWith({
    Value<String>? id,
    Value<String>? serverId,
    Value<String>? name,
    Value<String>? type,
    Value<int>? position,
    Value<String?>? categoryId,
    Value<String?>? topic,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return ChannelsCompanion(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      name: name ?? this.name,
      type: type ?? this.type,
      position: position ?? this.position,
      categoryId: categoryId ?? this.categoryId,
      topic: topic ?? this.topic,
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
    if (categoryId.present) {
      map['category_id'] = Variable<String>(categoryId.value);
    }
    if (topic.present) {
      map['topic'] = Variable<String>(topic.value);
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
    return (StringBuffer('ChannelsCompanion(')
          ..write('id: $id, ')
          ..write('serverId: $serverId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('position: $position, ')
          ..write('categoryId: $categoryId, ')
          ..write('topic: $topic, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CategoriesTable extends Categories with TableInfo<$CategoriesTable, Category> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CategoriesTable(this.attachedDatabase, [this._alias]);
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
  List<GeneratedColumn> get $columns => [id, serverId, name, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'categories';
  @override
  VerificationContext validateIntegrity(Insertable<Category> instance, {bool isInserting = false}) {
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
    if (data.containsKey('position')) {
      context.handle(_positionMeta, position.isAcceptableOrUnknown(data['position']!, _positionMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Category map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Category(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      serverId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}server_id'])!,
      name: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      position: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}position'])!,
    );
  }

  @override
  $CategoriesTable createAlias(String alias) {
    return $CategoriesTable(attachedDatabase, alias);
  }
}

class Category extends DataClass implements Insertable<Category> {
  final String id;
  final String serverId;
  final String name;
  final int position;
  const Category({required this.id, required this.serverId, required this.name, required this.position});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['server_id'] = Variable<String>(serverId);
    map['name'] = Variable<String>(name);
    map['position'] = Variable<int>(position);
    return map;
  }

  CategoriesCompanion toCompanion(bool nullToAbsent) {
    return CategoriesCompanion(id: Value(id), serverId: Value(serverId), name: Value(name), position: Value(position));
  }

  factory Category.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Category(
      id: serializer.fromJson<String>(json['id']),
      serverId: serializer.fromJson<String>(json['serverId']),
      name: serializer.fromJson<String>(json['name']),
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
      'position': serializer.toJson<int>(position),
    };
  }

  Category copyWith({String? id, String? serverId, String? name, int? position}) => Category(
    id: id ?? this.id,
    serverId: serverId ?? this.serverId,
    name: name ?? this.name,
    position: position ?? this.position,
  );
  Category copyWithCompanion(CategoriesCompanion data) {
    return Category(
      id: data.id.present ? data.id.value : this.id,
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      name: data.name.present ? data.name.value : this.name,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Category(')
          ..write('id: $id, ')
          ..write('serverId: $serverId, ')
          ..write('name: $name, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, serverId, name, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Category &&
          other.id == this.id &&
          other.serverId == this.serverId &&
          other.name == this.name &&
          other.position == this.position);
}

class CategoriesCompanion extends UpdateCompanion<Category> {
  final Value<String> id;
  final Value<String> serverId;
  final Value<String> name;
  final Value<int> position;
  final Value<int> rowid;
  const CategoriesCompanion({
    this.id = const Value.absent(),
    this.serverId = const Value.absent(),
    this.name = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CategoriesCompanion.insert({
    required String id,
    required String serverId,
    required String name,
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       serverId = Value(serverId),
       name = Value(name);
  static Insertable<Category> custom({
    Expression<String>? id,
    Expression<String>? serverId,
    Expression<String>? name,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (serverId != null) 'server_id': serverId,
      if (name != null) 'name': name,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CategoriesCompanion copyWith({
    Value<String>? id,
    Value<String>? serverId,
    Value<String>? name,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return CategoriesCompanion(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      name: name ?? this.name,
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
    return (StringBuffer('CategoriesCompanion(')
          ..write('id: $id, ')
          ..write('serverId: $serverId, ')
          ..write('name: $name, ')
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
  static const VerificationMeta _rolesMeta = const VerificationMeta('roles');
  @override
  late final GeneratedColumn<String> roles = GeneratedColumn<String>(
    'roles',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _joinedAtMeta = const VerificationMeta('joinedAt');
  @override
  late final GeneratedColumn<int> joinedAt = GeneratedColumn<int>(
    'joined_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [serverId, userId, nick, roles, joinedAt];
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
    if (data.containsKey('roles')) {
      context.handle(_rolesMeta, roles.isAcceptableOrUnknown(data['roles']!, _rolesMeta));
    }
    if (data.containsKey('joined_at')) {
      context.handle(_joinedAtMeta, joinedAt.isAcceptableOrUnknown(data['joined_at']!, _joinedAtMeta));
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
      roles: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}roles'])!,
      joinedAt: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}joined_at']),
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

  /// v2 (LISTS): role ids (JSON array) and when they joined.
  final String roles;
  final int? joinedAt;
  const Member({required this.serverId, required this.userId, this.nick, required this.roles, this.joinedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['server_id'] = Variable<String>(serverId);
    map['user_id'] = Variable<String>(userId);
    if (!nullToAbsent || nick != null) {
      map['nick'] = Variable<String>(nick);
    }
    map['roles'] = Variable<String>(roles);
    if (!nullToAbsent || joinedAt != null) {
      map['joined_at'] = Variable<int>(joinedAt);
    }
    return map;
  }

  MembersCompanion toCompanion(bool nullToAbsent) {
    return MembersCompanion(
      serverId: Value(serverId),
      userId: Value(userId),
      nick: nick == null && nullToAbsent ? const Value.absent() : Value(nick),
      roles: Value(roles),
      joinedAt: joinedAt == null && nullToAbsent ? const Value.absent() : Value(joinedAt),
    );
  }

  factory Member.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Member(
      serverId: serializer.fromJson<String>(json['serverId']),
      userId: serializer.fromJson<String>(json['userId']),
      nick: serializer.fromJson<String?>(json['nick']),
      roles: serializer.fromJson<String>(json['roles']),
      joinedAt: serializer.fromJson<int?>(json['joinedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'serverId': serializer.toJson<String>(serverId),
      'userId': serializer.toJson<String>(userId),
      'nick': serializer.toJson<String?>(nick),
      'roles': serializer.toJson<String>(roles),
      'joinedAt': serializer.toJson<int?>(joinedAt),
    };
  }

  Member copyWith({
    String? serverId,
    String? userId,
    Value<String?> nick = const Value.absent(),
    String? roles,
    Value<int?> joinedAt = const Value.absent(),
  }) => Member(
    serverId: serverId ?? this.serverId,
    userId: userId ?? this.userId,
    nick: nick.present ? nick.value : this.nick,
    roles: roles ?? this.roles,
    joinedAt: joinedAt.present ? joinedAt.value : this.joinedAt,
  );
  Member copyWithCompanion(MembersCompanion data) {
    return Member(
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      userId: data.userId.present ? data.userId.value : this.userId,
      nick: data.nick.present ? data.nick.value : this.nick,
      roles: data.roles.present ? data.roles.value : this.roles,
      joinedAt: data.joinedAt.present ? data.joinedAt.value : this.joinedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Member(')
          ..write('serverId: $serverId, ')
          ..write('userId: $userId, ')
          ..write('nick: $nick, ')
          ..write('roles: $roles, ')
          ..write('joinedAt: $joinedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(serverId, userId, nick, roles, joinedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Member &&
          other.serverId == this.serverId &&
          other.userId == this.userId &&
          other.nick == this.nick &&
          other.roles == this.roles &&
          other.joinedAt == this.joinedAt);
}

class MembersCompanion extends UpdateCompanion<Member> {
  final Value<String> serverId;
  final Value<String> userId;
  final Value<String?> nick;
  final Value<String> roles;
  final Value<int?> joinedAt;
  final Value<int> rowid;
  const MembersCompanion({
    this.serverId = const Value.absent(),
    this.userId = const Value.absent(),
    this.nick = const Value.absent(),
    this.roles = const Value.absent(),
    this.joinedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MembersCompanion.insert({
    required String serverId,
    required String userId,
    this.nick = const Value.absent(),
    this.roles = const Value.absent(),
    this.joinedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : serverId = Value(serverId),
       userId = Value(userId);
  static Insertable<Member> custom({
    Expression<String>? serverId,
    Expression<String>? userId,
    Expression<String>? nick,
    Expression<String>? roles,
    Expression<int>? joinedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (serverId != null) 'server_id': serverId,
      if (userId != null) 'user_id': userId,
      if (nick != null) 'nick': nick,
      if (roles != null) 'roles': roles,
      if (joinedAt != null) 'joined_at': joinedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MembersCompanion copyWith({
    Value<String>? serverId,
    Value<String>? userId,
    Value<String?>? nick,
    Value<String>? roles,
    Value<int?>? joinedAt,
    Value<int>? rowid,
  }) {
    return MembersCompanion(
      serverId: serverId ?? this.serverId,
      userId: userId ?? this.userId,
      nick: nick ?? this.nick,
      roles: roles ?? this.roles,
      joinedAt: joinedAt ?? this.joinedAt,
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
    if (roles.present) {
      map['roles'] = Variable<String>(roles.value);
    }
    if (joinedAt.present) {
      map['joined_at'] = Variable<int>(joinedAt.value);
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
          ..write('roles: $roles, ')
          ..write('joinedAt: $joinedAt, ')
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
  static const VerificationMeta _hiddenMeta = const VerificationMeta('hidden');
  @override
  late final GeneratedColumn<bool> hidden = GeneratedColumn<bool>(
    'hidden',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('CHECK ("hidden" IN (0, 1))'),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _groupIdMeta = const VerificationMeta('groupId');
  @override
  late final GeneratedColumn<String> groupId = GeneratedColumn<String>(
    'group_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, userId, seenPq, lastAt, hidden, groupId];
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
    if (data.containsKey('hidden')) {
      context.handle(_hiddenMeta, hidden.isAcceptableOrUnknown(data['hidden']!, _hiddenMeta));
    }
    if (data.containsKey('group_id')) {
      context.handle(_groupIdMeta, groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta));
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
      hidden: attachedDatabase.typeMapping.read(DriftSqlType.bool, data['${effectivePrefix}hidden'])!,
      groupId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}group_id']),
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

  /// v2 (LISTS): closed locally (the web hides it until a new message); the group's server id (null for 1:1).
  final bool hidden;
  final String? groupId;
  const Dm({
    required this.id,
    required this.userId,
    required this.seenPq,
    this.lastAt,
    required this.hidden,
    this.groupId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['user_id'] = Variable<String>(userId);
    map['seen_pq'] = Variable<bool>(seenPq);
    if (!nullToAbsent || lastAt != null) {
      map['last_at'] = Variable<int>(lastAt);
    }
    map['hidden'] = Variable<bool>(hidden);
    if (!nullToAbsent || groupId != null) {
      map['group_id'] = Variable<String>(groupId);
    }
    return map;
  }

  DmsCompanion toCompanion(bool nullToAbsent) {
    return DmsCompanion(
      id: Value(id),
      userId: Value(userId),
      seenPq: Value(seenPq),
      lastAt: lastAt == null && nullToAbsent ? const Value.absent() : Value(lastAt),
      hidden: Value(hidden),
      groupId: groupId == null && nullToAbsent ? const Value.absent() : Value(groupId),
    );
  }

  factory Dm.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Dm(
      id: serializer.fromJson<String>(json['id']),
      userId: serializer.fromJson<String>(json['userId']),
      seenPq: serializer.fromJson<bool>(json['seenPq']),
      lastAt: serializer.fromJson<int?>(json['lastAt']),
      hidden: serializer.fromJson<bool>(json['hidden']),
      groupId: serializer.fromJson<String?>(json['groupId']),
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
      'hidden': serializer.toJson<bool>(hidden),
      'groupId': serializer.toJson<String?>(groupId),
    };
  }

  Dm copyWith({
    String? id,
    String? userId,
    bool? seenPq,
    Value<int?> lastAt = const Value.absent(),
    bool? hidden,
    Value<String?> groupId = const Value.absent(),
  }) => Dm(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    seenPq: seenPq ?? this.seenPq,
    lastAt: lastAt.present ? lastAt.value : this.lastAt,
    hidden: hidden ?? this.hidden,
    groupId: groupId.present ? groupId.value : this.groupId,
  );
  Dm copyWithCompanion(DmsCompanion data) {
    return Dm(
      id: data.id.present ? data.id.value : this.id,
      userId: data.userId.present ? data.userId.value : this.userId,
      seenPq: data.seenPq.present ? data.seenPq.value : this.seenPq,
      lastAt: data.lastAt.present ? data.lastAt.value : this.lastAt,
      hidden: data.hidden.present ? data.hidden.value : this.hidden,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Dm(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('seenPq: $seenPq, ')
          ..write('lastAt: $lastAt, ')
          ..write('hidden: $hidden, ')
          ..write('groupId: $groupId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, userId, seenPq, lastAt, hidden, groupId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Dm &&
          other.id == this.id &&
          other.userId == this.userId &&
          other.seenPq == this.seenPq &&
          other.lastAt == this.lastAt &&
          other.hidden == this.hidden &&
          other.groupId == this.groupId);
}

class DmsCompanion extends UpdateCompanion<Dm> {
  final Value<String> id;
  final Value<String> userId;
  final Value<bool> seenPq;
  final Value<int?> lastAt;
  final Value<bool> hidden;
  final Value<String?> groupId;
  final Value<int> rowid;
  const DmsCompanion({
    this.id = const Value.absent(),
    this.userId = const Value.absent(),
    this.seenPq = const Value.absent(),
    this.lastAt = const Value.absent(),
    this.hidden = const Value.absent(),
    this.groupId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DmsCompanion.insert({
    required String id,
    required String userId,
    this.seenPq = const Value.absent(),
    this.lastAt = const Value.absent(),
    this.hidden = const Value.absent(),
    this.groupId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       userId = Value(userId);
  static Insertable<Dm> custom({
    Expression<String>? id,
    Expression<String>? userId,
    Expression<bool>? seenPq,
    Expression<int>? lastAt,
    Expression<bool>? hidden,
    Expression<String>? groupId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (userId != null) 'user_id': userId,
      if (seenPq != null) 'seen_pq': seenPq,
      if (lastAt != null) 'last_at': lastAt,
      if (hidden != null) 'hidden': hidden,
      if (groupId != null) 'group_id': groupId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DmsCompanion copyWith({
    Value<String>? id,
    Value<String>? userId,
    Value<bool>? seenPq,
    Value<int?>? lastAt,
    Value<bool>? hidden,
    Value<String?>? groupId,
    Value<int>? rowid,
  }) {
    return DmsCompanion(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      seenPq: seenPq ?? this.seenPq,
      lastAt: lastAt ?? this.lastAt,
      hidden: hidden ?? this.hidden,
      groupId: groupId ?? this.groupId,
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
    if (hidden.present) {
      map['hidden'] = Variable<bool>(hidden.value);
    }
    if (groupId.present) {
      map['group_id'] = Variable<String>(groupId.value);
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
          ..write('hidden: $hidden, ')
          ..write('groupId: $groupId, ')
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
  static const VerificationMeta _payloadMeta = const VerificationMeta('payload');
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reactionsMeta = const VerificationMeta('reactions');
  @override
  late final GeneratedColumn<String> reactions = GeneratedColumn<String>(
    'reactions',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _expiresAtMeta = const VerificationMeta('expiresAt');
  @override
  late final GeneratedColumn<int> expiresAt = GeneratedColumn<int>(
    'expires_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pendingMeta = const VerificationMeta('pending');
  @override
  late final GeneratedColumn<bool> pending = GeneratedColumn<bool>(
    'pending',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('CHECK ("pending" IN (0, 1))'),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _nonceMeta = const VerificationMeta('nonce');
  @override
  late final GeneratedColumn<String> nonce = GeneratedColumn<String>(
    'nonce',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('ok'),
  );
  static const VerificationMeta _bindingFlagMeta = const VerificationMeta('bindingFlag');
  @override
  late final GeneratedColumn<String> bindingFlag = GeneratedColumn<String>(
    'binding_flag',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _schMeta = const VerificationMeta('sch');
  @override
  late final GeneratedColumn<bool> sch = GeneratedColumn<bool>(
    'sch',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('CHECK ("sch" IN (0, 1))'),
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
    payload,
    reactions,
    expiresAt,
    pending,
    nonce,
    state,
    bindingFlag,
    sch,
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
    if (data.containsKey('payload')) {
      context.handle(_payloadMeta, payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta));
    }
    if (data.containsKey('reactions')) {
      context.handle(_reactionsMeta, reactions.isAcceptableOrUnknown(data['reactions']!, _reactionsMeta));
    }
    if (data.containsKey('expires_at')) {
      context.handle(_expiresAtMeta, expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta));
    }
    if (data.containsKey('pending')) {
      context.handle(_pendingMeta, pending.isAcceptableOrUnknown(data['pending']!, _pendingMeta));
    }
    if (data.containsKey('nonce')) {
      context.handle(_nonceMeta, nonce.isAcceptableOrUnknown(data['nonce']!, _nonceMeta));
    }
    if (data.containsKey('state')) {
      context.handle(_stateMeta, state.isAcceptableOrUnknown(data['state']!, _stateMeta));
    }
    if (data.containsKey('binding_flag')) {
      context.handle(_bindingFlagMeta, bindingFlag.isAcceptableOrUnknown(data['binding_flag']!, _bindingFlagMeta));
    }
    if (data.containsKey('sch')) {
      context.handle(_schMeta, sch.isAcceptableOrUnknown(data['sch']!, _schMeta));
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
      payload: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}payload']),
      reactions: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}reactions'])!,
      expiresAt: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}expires_at']),
      pending: attachedDatabase.typeMapping.read(DriftSqlType.bool, data['${effectivePrefix}pending'])!,
      nonce: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}nonce']),
      state: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}state'])!,
      bindingFlag: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}binding_flag']),
      sch: attachedDatabase.typeMapping.read(DriftSqlType.bool, data['${effectivePrefix}sch'])!,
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

  /// v2 (MESSAGES): the cleaned payload (clean_payload JSON), reactions (JSON), the disappearing deadline (server
  /// clock ms), pending (an outgoing message not yet echoed: id `pending-<nonce>`), its nonce, the open state
  /// (ok / failed / unknownFormat, spec §2.4), TRUST's binding flag, and the scheduled flag (`sch`).
  final String? payload;
  final String reactions;
  final int? expiresAt;
  final bool pending;
  final String? nonce;
  final String state;
  final String? bindingFlag;
  final bool sch;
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
    this.payload,
    required this.reactions,
    this.expiresAt,
    required this.pending,
    this.nonce,
    required this.state,
    this.bindingFlag,
    required this.sch,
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
    if (!nullToAbsent || payload != null) {
      map['payload'] = Variable<String>(payload);
    }
    map['reactions'] = Variable<String>(reactions);
    if (!nullToAbsent || expiresAt != null) {
      map['expires_at'] = Variable<int>(expiresAt);
    }
    map['pending'] = Variable<bool>(pending);
    if (!nullToAbsent || nonce != null) {
      map['nonce'] = Variable<String>(nonce);
    }
    map['state'] = Variable<String>(state);
    if (!nullToAbsent || bindingFlag != null) {
      map['binding_flag'] = Variable<String>(bindingFlag);
    }
    map['sch'] = Variable<bool>(sch);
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
      payload: payload == null && nullToAbsent ? const Value.absent() : Value(payload),
      reactions: Value(reactions),
      expiresAt: expiresAt == null && nullToAbsent ? const Value.absent() : Value(expiresAt),
      pending: Value(pending),
      nonce: nonce == null && nullToAbsent ? const Value.absent() : Value(nonce),
      state: Value(state),
      bindingFlag: bindingFlag == null && nullToAbsent ? const Value.absent() : Value(bindingFlag),
      sch: Value(sch),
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
      payload: serializer.fromJson<String?>(json['payload']),
      reactions: serializer.fromJson<String>(json['reactions']),
      expiresAt: serializer.fromJson<int?>(json['expiresAt']),
      pending: serializer.fromJson<bool>(json['pending']),
      nonce: serializer.fromJson<String?>(json['nonce']),
      state: serializer.fromJson<String>(json['state']),
      bindingFlag: serializer.fromJson<String?>(json['bindingFlag']),
      sch: serializer.fromJson<bool>(json['sch']),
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
      'payload': serializer.toJson<String?>(payload),
      'reactions': serializer.toJson<String>(reactions),
      'expiresAt': serializer.toJson<int?>(expiresAt),
      'pending': serializer.toJson<bool>(pending),
      'nonce': serializer.toJson<String?>(nonce),
      'state': serializer.toJson<String>(state),
      'bindingFlag': serializer.toJson<String?>(bindingFlag),
      'sch': serializer.toJson<bool>(sch),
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
    Value<String?> payload = const Value.absent(),
    String? reactions,
    Value<int?> expiresAt = const Value.absent(),
    bool? pending,
    Value<String?> nonce = const Value.absent(),
    String? state,
    Value<String?> bindingFlag = const Value.absent(),
    bool? sch,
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
    payload: payload.present ? payload.value : this.payload,
    reactions: reactions ?? this.reactions,
    expiresAt: expiresAt.present ? expiresAt.value : this.expiresAt,
    pending: pending ?? this.pending,
    nonce: nonce.present ? nonce.value : this.nonce,
    state: state ?? this.state,
    bindingFlag: bindingFlag.present ? bindingFlag.value : this.bindingFlag,
    sch: sch ?? this.sch,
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
      payload: data.payload.present ? data.payload.value : this.payload,
      reactions: data.reactions.present ? data.reactions.value : this.reactions,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
      pending: data.pending.present ? data.pending.value : this.pending,
      nonce: data.nonce.present ? data.nonce.value : this.nonce,
      state: data.state.present ? data.state.value : this.state,
      bindingFlag: data.bindingFlag.present ? data.bindingFlag.value : this.bindingFlag,
      sch: data.sch.present ? data.sch.value : this.sch,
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
          ..write('verified: $verified, ')
          ..write('payload: $payload, ')
          ..write('reactions: $reactions, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('pending: $pending, ')
          ..write('nonce: $nonce, ')
          ..write('state: $state, ')
          ..write('bindingFlag: $bindingFlag, ')
          ..write('sch: $sch')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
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
    payload,
    reactions,
    expiresAt,
    pending,
    nonce,
    state,
    bindingFlag,
    sch,
  ]);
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
          other.verified == this.verified &&
          other.payload == this.payload &&
          other.reactions == this.reactions &&
          other.expiresAt == this.expiresAt &&
          other.pending == this.pending &&
          other.nonce == this.nonce &&
          other.state == this.state &&
          other.bindingFlag == this.bindingFlag &&
          other.sch == this.sch);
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
  final Value<String?> payload;
  final Value<String> reactions;
  final Value<int?> expiresAt;
  final Value<bool> pending;
  final Value<String?> nonce;
  final Value<String> state;
  final Value<String?> bindingFlag;
  final Value<bool> sch;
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
    this.payload = const Value.absent(),
    this.reactions = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.pending = const Value.absent(),
    this.nonce = const Value.absent(),
    this.state = const Value.absent(),
    this.bindingFlag = const Value.absent(),
    this.sch = const Value.absent(),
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
    this.payload = const Value.absent(),
    this.reactions = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.pending = const Value.absent(),
    this.nonce = const Value.absent(),
    this.state = const Value.absent(),
    this.bindingFlag = const Value.absent(),
    this.sch = const Value.absent(),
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
    Expression<String>? payload,
    Expression<String>? reactions,
    Expression<int>? expiresAt,
    Expression<bool>? pending,
    Expression<String>? nonce,
    Expression<String>? state,
    Expression<String>? bindingFlag,
    Expression<bool>? sch,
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
      if (payload != null) 'payload': payload,
      if (reactions != null) 'reactions': reactions,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (pending != null) 'pending': pending,
      if (nonce != null) 'nonce': nonce,
      if (state != null) 'state': state,
      if (bindingFlag != null) 'binding_flag': bindingFlag,
      if (sch != null) 'sch': sch,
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
    Value<String?>? payload,
    Value<String>? reactions,
    Value<int?>? expiresAt,
    Value<bool>? pending,
    Value<String?>? nonce,
    Value<String>? state,
    Value<String?>? bindingFlag,
    Value<bool>? sch,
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
      payload: payload ?? this.payload,
      reactions: reactions ?? this.reactions,
      expiresAt: expiresAt ?? this.expiresAt,
      pending: pending ?? this.pending,
      nonce: nonce ?? this.nonce,
      state: state ?? this.state,
      bindingFlag: bindingFlag ?? this.bindingFlag,
      sch: sch ?? this.sch,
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
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (reactions.present) {
      map['reactions'] = Variable<String>(reactions.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<int>(expiresAt.value);
    }
    if (pending.present) {
      map['pending'] = Variable<bool>(pending.value);
    }
    if (nonce.present) {
      map['nonce'] = Variable<String>(nonce.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (bindingFlag.present) {
      map['binding_flag'] = Variable<String>(bindingFlag.value);
    }
    if (sch.present) {
      map['sch'] = Variable<bool>(sch.value);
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
          ..write('payload: $payload, ')
          ..write('reactions: $reactions, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('pending: $pending, ')
          ..write('nonce: $nonce, ')
          ..write('state: $state, ')
          ..write('bindingFlag: $bindingFlag, ')
          ..write('sch: $sch, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxTable extends Outbox with TableInfo<$OutboxTable, OutboxData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _nonceMeta = const VerificationMeta('nonce');
  @override
  late final GeneratedColumn<String> nonce = GeneratedColumn<String>(
    'nonce',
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
  static const VerificationMeta _payloadMeta = const VerificationMeta('payload');
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('queued'),
  );
  static const VerificationMeta _attemptsMeta = const VerificationMeta('attempts');
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _errorMeta = const VerificationMeta('error');
  @override
  late final GeneratedColumn<String> error = GeneratedColumn<String>(
    'error',
    aliasedName,
    true,
    type: DriftSqlType.string,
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
  @override
  List<GeneratedColumn> get $columns => [nonce, conversationId, kind, payload, state, attempts, error, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox';
  @override
  VerificationContext validateIntegrity(Insertable<OutboxData> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('nonce')) {
      context.handle(_nonceMeta, nonce.isAcceptableOrUnknown(data['nonce']!, _nonceMeta));
    } else if (isInserting) {
      context.missing(_nonceMeta);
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
    if (data.containsKey('payload')) {
      context.handle(_payloadMeta, payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta));
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('state')) {
      context.handle(_stateMeta, state.isAcceptableOrUnknown(data['state']!, _stateMeta));
    }
    if (data.containsKey('attempts')) {
      context.handle(_attemptsMeta, attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta));
    }
    if (data.containsKey('error')) {
      context.handle(_errorMeta, error.isAcceptableOrUnknown(data['error']!, _errorMeta));
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta, createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {nonce};
  @override
  OutboxData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxData(
      nonce: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}nonce'])!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}kind'])!,
      payload: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}payload'])!,
      state: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}state'])!,
      attempts: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}attempts'])!,
      error: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}error']),
      createdAt: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $OutboxTable createAlias(String alias) {
    return $OutboxTable(attachedDatabase, alias);
  }
}

class OutboxData extends DataClass implements Insertable<OutboxData> {
  final String nonce;
  final String conversationId;

  /// 'c' (channel), 'd' (DM), 'edit', 'delete', 'react'.
  final String kind;
  final String payload;

  /// queued / sending / failed.
  final String state;
  final int attempts;
  final String? error;
  final int createdAt;
  const OutboxData({
    required this.nonce,
    required this.conversationId,
    required this.kind,
    required this.payload,
    required this.state,
    required this.attempts,
    this.error,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['nonce'] = Variable<String>(nonce);
    map['conversation_id'] = Variable<String>(conversationId);
    map['kind'] = Variable<String>(kind);
    map['payload'] = Variable<String>(payload);
    map['state'] = Variable<String>(state);
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || error != null) {
      map['error'] = Variable<String>(error);
    }
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  OutboxCompanion toCompanion(bool nullToAbsent) {
    return OutboxCompanion(
      nonce: Value(nonce),
      conversationId: Value(conversationId),
      kind: Value(kind),
      payload: Value(payload),
      state: Value(state),
      attempts: Value(attempts),
      error: error == null && nullToAbsent ? const Value.absent() : Value(error),
      createdAt: Value(createdAt),
    );
  }

  factory OutboxData.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxData(
      nonce: serializer.fromJson<String>(json['nonce']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      kind: serializer.fromJson<String>(json['kind']),
      payload: serializer.fromJson<String>(json['payload']),
      state: serializer.fromJson<String>(json['state']),
      attempts: serializer.fromJson<int>(json['attempts']),
      error: serializer.fromJson<String?>(json['error']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'nonce': serializer.toJson<String>(nonce),
      'conversationId': serializer.toJson<String>(conversationId),
      'kind': serializer.toJson<String>(kind),
      'payload': serializer.toJson<String>(payload),
      'state': serializer.toJson<String>(state),
      'attempts': serializer.toJson<int>(attempts),
      'error': serializer.toJson<String?>(error),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  OutboxData copyWith({
    String? nonce,
    String? conversationId,
    String? kind,
    String? payload,
    String? state,
    int? attempts,
    Value<String?> error = const Value.absent(),
    int? createdAt,
  }) => OutboxData(
    nonce: nonce ?? this.nonce,
    conversationId: conversationId ?? this.conversationId,
    kind: kind ?? this.kind,
    payload: payload ?? this.payload,
    state: state ?? this.state,
    attempts: attempts ?? this.attempts,
    error: error.present ? error.value : this.error,
    createdAt: createdAt ?? this.createdAt,
  );
  OutboxData copyWithCompanion(OutboxCompanion data) {
    return OutboxData(
      nonce: data.nonce.present ? data.nonce.value : this.nonce,
      conversationId: data.conversationId.present ? data.conversationId.value : this.conversationId,
      kind: data.kind.present ? data.kind.value : this.kind,
      payload: data.payload.present ? data.payload.value : this.payload,
      state: data.state.present ? data.state.value : this.state,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      error: data.error.present ? data.error.value : this.error,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxData(')
          ..write('nonce: $nonce, ')
          ..write('conversationId: $conversationId, ')
          ..write('kind: $kind, ')
          ..write('payload: $payload, ')
          ..write('state: $state, ')
          ..write('attempts: $attempts, ')
          ..write('error: $error, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(nonce, conversationId, kind, payload, state, attempts, error, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxData &&
          other.nonce == this.nonce &&
          other.conversationId == this.conversationId &&
          other.kind == this.kind &&
          other.payload == this.payload &&
          other.state == this.state &&
          other.attempts == this.attempts &&
          other.error == this.error &&
          other.createdAt == this.createdAt);
}

class OutboxCompanion extends UpdateCompanion<OutboxData> {
  final Value<String> nonce;
  final Value<String> conversationId;
  final Value<String> kind;
  final Value<String> payload;
  final Value<String> state;
  final Value<int> attempts;
  final Value<String?> error;
  final Value<int> createdAt;
  final Value<int> rowid;
  const OutboxCompanion({
    this.nonce = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.kind = const Value.absent(),
    this.payload = const Value.absent(),
    this.state = const Value.absent(),
    this.attempts = const Value.absent(),
    this.error = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxCompanion.insert({
    required String nonce,
    required String conversationId,
    required String kind,
    required String payload,
    this.state = const Value.absent(),
    this.attempts = const Value.absent(),
    this.error = const Value.absent(),
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : nonce = Value(nonce),
       conversationId = Value(conversationId),
       kind = Value(kind),
       payload = Value(payload),
       createdAt = Value(createdAt);
  static Insertable<OutboxData> custom({
    Expression<String>? nonce,
    Expression<String>? conversationId,
    Expression<String>? kind,
    Expression<String>? payload,
    Expression<String>? state,
    Expression<int>? attempts,
    Expression<String>? error,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (nonce != null) 'nonce': nonce,
      if (conversationId != null) 'conversation_id': conversationId,
      if (kind != null) 'kind': kind,
      if (payload != null) 'payload': payload,
      if (state != null) 'state': state,
      if (attempts != null) 'attempts': attempts,
      if (error != null) 'error': error,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxCompanion copyWith({
    Value<String>? nonce,
    Value<String>? conversationId,
    Value<String>? kind,
    Value<String>? payload,
    Value<String>? state,
    Value<int>? attempts,
    Value<String?>? error,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return OutboxCompanion(
      nonce: nonce ?? this.nonce,
      conversationId: conversationId ?? this.conversationId,
      kind: kind ?? this.kind,
      payload: payload ?? this.payload,
      state: state ?? this.state,
      attempts: attempts ?? this.attempts,
      error: error ?? this.error,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (nonce.present) {
      map['nonce'] = Variable<String>(nonce.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (error.present) {
      map['error'] = Variable<String>(error.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxCompanion(')
          ..write('nonce: $nonce, ')
          ..write('conversationId: $conversationId, ')
          ..write('kind: $kind, ')
          ..write('payload: $payload, ')
          ..write('state: $state, ')
          ..write('attempts: $attempts, ')
          ..write('error: $error, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $UploadsTable extends Uploads with TableInfo<$UploadsTable, Upload> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UploadsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localPathMeta = const VerificationMeta('localPath');
  @override
  late final GeneratedColumn<String> localPath = GeneratedColumn<String>(
    'local_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _offsetMeta = const VerificationMeta('offset');
  @override
  late final GeneratedColumn<int> offset = GeneratedColumn<int>(
    'offset',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
    'sha256',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('queued'),
  );
  @override
  List<GeneratedColumn> get $columns => [id, localPath, size, offset, sha256, serverId, key, state];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'uploads';
  @override
  VerificationContext validateIntegrity(Insertable<Upload> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('local_path')) {
      context.handle(_localPathMeta, localPath.isAcceptableOrUnknown(data['local_path']!, _localPathMeta));
    } else if (isInserting) {
      context.missing(_localPathMeta);
    }
    if (data.containsKey('size')) {
      context.handle(_sizeMeta, size.isAcceptableOrUnknown(data['size']!, _sizeMeta));
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('offset')) {
      context.handle(_offsetMeta, offset.isAcceptableOrUnknown(data['offset']!, _offsetMeta));
    }
    if (data.containsKey('sha256')) {
      context.handle(_sha256Meta, sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta));
    }
    if (data.containsKey('server_id')) {
      context.handle(_serverIdMeta, serverId.isAcceptableOrUnknown(data['server_id']!, _serverIdMeta));
    }
    if (data.containsKey('key')) {
      context.handle(_keyMeta, key.isAcceptableOrUnknown(data['key']!, _keyMeta));
    }
    if (data.containsKey('state')) {
      context.handle(_stateMeta, state.isAcceptableOrUnknown(data['state']!, _stateMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Upload map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Upload(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      localPath: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}local_path'])!,
      size: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}size'])!,
      offset: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}offset'])!,
      sha256: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}sha256']),
      serverId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}server_id']),
      key: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}key']),
      state: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}state'])!,
    );
  }

  @override
  $UploadsTable createAlias(String alias) {
    return $UploadsTable(attachedDatabase, alias);
  }
}

class Upload extends DataClass implements Insertable<Upload> {
  final String id;
  final String localPath;
  final int size;
  final int offset;
  final String? sha256;
  final String? serverId;

  /// The file's key (base64), as it will go in the message; the database is encrypted.
  final String? key;
  final String state;
  const Upload({
    required this.id,
    required this.localPath,
    required this.size,
    required this.offset,
    this.sha256,
    this.serverId,
    this.key,
    required this.state,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['local_path'] = Variable<String>(localPath);
    map['size'] = Variable<int>(size);
    map['offset'] = Variable<int>(offset);
    if (!nullToAbsent || sha256 != null) {
      map['sha256'] = Variable<String>(sha256);
    }
    if (!nullToAbsent || serverId != null) {
      map['server_id'] = Variable<String>(serverId);
    }
    if (!nullToAbsent || key != null) {
      map['key'] = Variable<String>(key);
    }
    map['state'] = Variable<String>(state);
    return map;
  }

  UploadsCompanion toCompanion(bool nullToAbsent) {
    return UploadsCompanion(
      id: Value(id),
      localPath: Value(localPath),
      size: Value(size),
      offset: Value(offset),
      sha256: sha256 == null && nullToAbsent ? const Value.absent() : Value(sha256),
      serverId: serverId == null && nullToAbsent ? const Value.absent() : Value(serverId),
      key: key == null && nullToAbsent ? const Value.absent() : Value(key),
      state: Value(state),
    );
  }

  factory Upload.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Upload(
      id: serializer.fromJson<String>(json['id']),
      localPath: serializer.fromJson<String>(json['localPath']),
      size: serializer.fromJson<int>(json['size']),
      offset: serializer.fromJson<int>(json['offset']),
      sha256: serializer.fromJson<String?>(json['sha256']),
      serverId: serializer.fromJson<String?>(json['serverId']),
      key: serializer.fromJson<String?>(json['key']),
      state: serializer.fromJson<String>(json['state']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'localPath': serializer.toJson<String>(localPath),
      'size': serializer.toJson<int>(size),
      'offset': serializer.toJson<int>(offset),
      'sha256': serializer.toJson<String?>(sha256),
      'serverId': serializer.toJson<String?>(serverId),
      'key': serializer.toJson<String?>(key),
      'state': serializer.toJson<String>(state),
    };
  }

  Upload copyWith({
    String? id,
    String? localPath,
    int? size,
    int? offset,
    Value<String?> sha256 = const Value.absent(),
    Value<String?> serverId = const Value.absent(),
    Value<String?> key = const Value.absent(),
    String? state,
  }) => Upload(
    id: id ?? this.id,
    localPath: localPath ?? this.localPath,
    size: size ?? this.size,
    offset: offset ?? this.offset,
    sha256: sha256.present ? sha256.value : this.sha256,
    serverId: serverId.present ? serverId.value : this.serverId,
    key: key.present ? key.value : this.key,
    state: state ?? this.state,
  );
  Upload copyWithCompanion(UploadsCompanion data) {
    return Upload(
      id: data.id.present ? data.id.value : this.id,
      localPath: data.localPath.present ? data.localPath.value : this.localPath,
      size: data.size.present ? data.size.value : this.size,
      offset: data.offset.present ? data.offset.value : this.offset,
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      serverId: data.serverId.present ? data.serverId.value : this.serverId,
      key: data.key.present ? data.key.value : this.key,
      state: data.state.present ? data.state.value : this.state,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Upload(')
          ..write('id: $id, ')
          ..write('localPath: $localPath, ')
          ..write('size: $size, ')
          ..write('offset: $offset, ')
          ..write('sha256: $sha256, ')
          ..write('serverId: $serverId, ')
          ..write('key: $key, ')
          ..write('state: $state')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, localPath, size, offset, sha256, serverId, key, state);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Upload &&
          other.id == this.id &&
          other.localPath == this.localPath &&
          other.size == this.size &&
          other.offset == this.offset &&
          other.sha256 == this.sha256 &&
          other.serverId == this.serverId &&
          other.key == this.key &&
          other.state == this.state);
}

class UploadsCompanion extends UpdateCompanion<Upload> {
  final Value<String> id;
  final Value<String> localPath;
  final Value<int> size;
  final Value<int> offset;
  final Value<String?> sha256;
  final Value<String?> serverId;
  final Value<String?> key;
  final Value<String> state;
  final Value<int> rowid;
  const UploadsCompanion({
    this.id = const Value.absent(),
    this.localPath = const Value.absent(),
    this.size = const Value.absent(),
    this.offset = const Value.absent(),
    this.sha256 = const Value.absent(),
    this.serverId = const Value.absent(),
    this.key = const Value.absent(),
    this.state = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UploadsCompanion.insert({
    required String id,
    required String localPath,
    required int size,
    this.offset = const Value.absent(),
    this.sha256 = const Value.absent(),
    this.serverId = const Value.absent(),
    this.key = const Value.absent(),
    this.state = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       localPath = Value(localPath),
       size = Value(size);
  static Insertable<Upload> custom({
    Expression<String>? id,
    Expression<String>? localPath,
    Expression<int>? size,
    Expression<int>? offset,
    Expression<String>? sha256,
    Expression<String>? serverId,
    Expression<String>? key,
    Expression<String>? state,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (localPath != null) 'local_path': localPath,
      if (size != null) 'size': size,
      if (offset != null) 'offset': offset,
      if (sha256 != null) 'sha256': sha256,
      if (serverId != null) 'server_id': serverId,
      if (key != null) 'key': key,
      if (state != null) 'state': state,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UploadsCompanion copyWith({
    Value<String>? id,
    Value<String>? localPath,
    Value<int>? size,
    Value<int>? offset,
    Value<String?>? sha256,
    Value<String?>? serverId,
    Value<String?>? key,
    Value<String>? state,
    Value<int>? rowid,
  }) {
    return UploadsCompanion(
      id: id ?? this.id,
      localPath: localPath ?? this.localPath,
      size: size ?? this.size,
      offset: offset ?? this.offset,
      sha256: sha256 ?? this.sha256,
      serverId: serverId ?? this.serverId,
      key: key ?? this.key,
      state: state ?? this.state,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (localPath.present) {
      map['local_path'] = Variable<String>(localPath.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (offset.present) {
      map['offset'] = Variable<int>(offset.value);
    }
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (serverId.present) {
      map['server_id'] = Variable<String>(serverId.value);
    }
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UploadsCompanion(')
          ..write('id: $id, ')
          ..write('localPath: $localPath, ')
          ..write('size: $size, ')
          ..write('offset: $offset, ')
          ..write('sha256: $sha256, ')
          ..write('serverId: $serverId, ')
          ..write('key: $key, ')
          ..write('state: $state, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DraftsTable extends Drafts with TableInfo<$DraftsTable, Draft> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _conversationIdMeta = const VerificationMeta('conversationId');
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _draftMeta = const VerificationMeta('draft');
  @override
  late final GeneratedColumn<String> draft = GeneratedColumn<String>(
    'text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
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
  @override
  List<GeneratedColumn> get $columns => [conversationId, draft, replyTo];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'drafts';
  @override
  VerificationContext validateIntegrity(Insertable<Draft> instance, {bool isInserting = false}) {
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
    if (data.containsKey('text')) {
      context.handle(_draftMeta, draft.isAcceptableOrUnknown(data['text']!, _draftMeta));
    } else if (isInserting) {
      context.missing(_draftMeta);
    }
    if (data.containsKey('reply_to')) {
      context.handle(_replyToMeta, replyTo.isAcceptableOrUnknown(data['reply_to']!, _replyToMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {conversationId};
  @override
  Draft map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Draft(
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      draft: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}text'])!,
      replyTo: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}reply_to']),
    );
  }

  @override
  $DraftsTable createAlias(String alias) {
    return $DraftsTable(attachedDatabase, alias);
  }
}

class Draft extends DataClass implements Insertable<Draft> {
  final String conversationId;
  final String draft;
  final String? replyTo;
  const Draft({required this.conversationId, required this.draft, this.replyTo});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['conversation_id'] = Variable<String>(conversationId);
    map['text'] = Variable<String>(draft);
    if (!nullToAbsent || replyTo != null) {
      map['reply_to'] = Variable<String>(replyTo);
    }
    return map;
  }

  DraftsCompanion toCompanion(bool nullToAbsent) {
    return DraftsCompanion(
      conversationId: Value(conversationId),
      draft: Value(draft),
      replyTo: replyTo == null && nullToAbsent ? const Value.absent() : Value(replyTo),
    );
  }

  factory Draft.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Draft(
      conversationId: serializer.fromJson<String>(json['conversationId']),
      draft: serializer.fromJson<String>(json['draft']),
      replyTo: serializer.fromJson<String?>(json['replyTo']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'conversationId': serializer.toJson<String>(conversationId),
      'draft': serializer.toJson<String>(draft),
      'replyTo': serializer.toJson<String?>(replyTo),
    };
  }

  Draft copyWith({String? conversationId, String? draft, Value<String?> replyTo = const Value.absent()}) => Draft(
    conversationId: conversationId ?? this.conversationId,
    draft: draft ?? this.draft,
    replyTo: replyTo.present ? replyTo.value : this.replyTo,
  );
  Draft copyWithCompanion(DraftsCompanion data) {
    return Draft(
      conversationId: data.conversationId.present ? data.conversationId.value : this.conversationId,
      draft: data.draft.present ? data.draft.value : this.draft,
      replyTo: data.replyTo.present ? data.replyTo.value : this.replyTo,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Draft(')
          ..write('conversationId: $conversationId, ')
          ..write('draft: $draft, ')
          ..write('replyTo: $replyTo')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(conversationId, draft, replyTo);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Draft &&
          other.conversationId == this.conversationId &&
          other.draft == this.draft &&
          other.replyTo == this.replyTo);
}

class DraftsCompanion extends UpdateCompanion<Draft> {
  final Value<String> conversationId;
  final Value<String> draft;
  final Value<String?> replyTo;
  final Value<int> rowid;
  const DraftsCompanion({
    this.conversationId = const Value.absent(),
    this.draft = const Value.absent(),
    this.replyTo = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DraftsCompanion.insert({
    required String conversationId,
    required String draft,
    this.replyTo = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : conversationId = Value(conversationId),
       draft = Value(draft);
  static Insertable<Draft> custom({
    Expression<String>? conversationId,
    Expression<String>? draft,
    Expression<String>? replyTo,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (conversationId != null) 'conversation_id': conversationId,
      if (draft != null) 'text': draft,
      if (replyTo != null) 'reply_to': replyTo,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DraftsCompanion copyWith({
    Value<String>? conversationId,
    Value<String>? draft,
    Value<String?>? replyTo,
    Value<int>? rowid,
  }) {
    return DraftsCompanion(
      conversationId: conversationId ?? this.conversationId,
      draft: draft ?? this.draft,
      replyTo: replyTo ?? this.replyTo,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (draft.present) {
      map['text'] = Variable<String>(draft.value);
    }
    if (replyTo.present) {
      map['reply_to'] = Variable<String>(replyTo.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DraftsCompanion(')
          ..write('conversationId: $conversationId, ')
          ..write('draft: $draft, ')
          ..write('replyTo: $replyTo, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FileCacheTable extends FileCache with TableInfo<$FileCacheTable, FileCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FileCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _urlMeta = const VerificationMeta('url');
  @override
  late final GeneratedColumn<String> url = GeneratedColumn<String>(
    'url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bytesMeta = const VerificationMeta('bytes');
  @override
  late final GeneratedColumn<int> bytes = GeneratedColumn<int>(
    'bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastUsedMeta = const VerificationMeta('lastUsed');
  @override
  late final GeneratedColumn<int> lastUsed = GeneratedColumn<int>(
    'last_used',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [url, path, bytes, lastUsed];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'file_cache';
  @override
  VerificationContext validateIntegrity(Insertable<FileCacheData> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('url')) {
      context.handle(_urlMeta, url.isAcceptableOrUnknown(data['url']!, _urlMeta));
    } else if (isInserting) {
      context.missing(_urlMeta);
    }
    if (data.containsKey('path')) {
      context.handle(_pathMeta, path.isAcceptableOrUnknown(data['path']!, _pathMeta));
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('bytes')) {
      context.handle(_bytesMeta, bytes.isAcceptableOrUnknown(data['bytes']!, _bytesMeta));
    } else if (isInserting) {
      context.missing(_bytesMeta);
    }
    if (data.containsKey('last_used')) {
      context.handle(_lastUsedMeta, lastUsed.isAcceptableOrUnknown(data['last_used']!, _lastUsedMeta));
    } else if (isInserting) {
      context.missing(_lastUsedMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {url};
  @override
  FileCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FileCacheData(
      url: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}url'])!,
      path: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}path'])!,
      bytes: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}bytes'])!,
      lastUsed: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}last_used'])!,
    );
  }

  @override
  $FileCacheTable createAlias(String alias) {
    return $FileCacheTable(attachedDatabase, alias);
  }
}

class FileCacheData extends DataClass implements Insertable<FileCacheData> {
  final String url;
  final String path;
  final int bytes;
  final int lastUsed;
  const FileCacheData({required this.url, required this.path, required this.bytes, required this.lastUsed});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['url'] = Variable<String>(url);
    map['path'] = Variable<String>(path);
    map['bytes'] = Variable<int>(bytes);
    map['last_used'] = Variable<int>(lastUsed);
    return map;
  }

  FileCacheCompanion toCompanion(bool nullToAbsent) {
    return FileCacheCompanion(url: Value(url), path: Value(path), bytes: Value(bytes), lastUsed: Value(lastUsed));
  }

  factory FileCacheData.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FileCacheData(
      url: serializer.fromJson<String>(json['url']),
      path: serializer.fromJson<String>(json['path']),
      bytes: serializer.fromJson<int>(json['bytes']),
      lastUsed: serializer.fromJson<int>(json['lastUsed']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'url': serializer.toJson<String>(url),
      'path': serializer.toJson<String>(path),
      'bytes': serializer.toJson<int>(bytes),
      'lastUsed': serializer.toJson<int>(lastUsed),
    };
  }

  FileCacheData copyWith({String? url, String? path, int? bytes, int? lastUsed}) => FileCacheData(
    url: url ?? this.url,
    path: path ?? this.path,
    bytes: bytes ?? this.bytes,
    lastUsed: lastUsed ?? this.lastUsed,
  );
  FileCacheData copyWithCompanion(FileCacheCompanion data) {
    return FileCacheData(
      url: data.url.present ? data.url.value : this.url,
      path: data.path.present ? data.path.value : this.path,
      bytes: data.bytes.present ? data.bytes.value : this.bytes,
      lastUsed: data.lastUsed.present ? data.lastUsed.value : this.lastUsed,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FileCacheData(')
          ..write('url: $url, ')
          ..write('path: $path, ')
          ..write('bytes: $bytes, ')
          ..write('lastUsed: $lastUsed')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(url, path, bytes, lastUsed);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FileCacheData &&
          other.url == this.url &&
          other.path == this.path &&
          other.bytes == this.bytes &&
          other.lastUsed == this.lastUsed);
}

class FileCacheCompanion extends UpdateCompanion<FileCacheData> {
  final Value<String> url;
  final Value<String> path;
  final Value<int> bytes;
  final Value<int> lastUsed;
  final Value<int> rowid;
  const FileCacheCompanion({
    this.url = const Value.absent(),
    this.path = const Value.absent(),
    this.bytes = const Value.absent(),
    this.lastUsed = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FileCacheCompanion.insert({
    required String url,
    required String path,
    required int bytes,
    required int lastUsed,
    this.rowid = const Value.absent(),
  }) : url = Value(url),
       path = Value(path),
       bytes = Value(bytes),
       lastUsed = Value(lastUsed);
  static Insertable<FileCacheData> custom({
    Expression<String>? url,
    Expression<String>? path,
    Expression<int>? bytes,
    Expression<int>? lastUsed,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (url != null) 'url': url,
      if (path != null) 'path': path,
      if (bytes != null) 'bytes': bytes,
      if (lastUsed != null) 'last_used': lastUsed,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FileCacheCompanion copyWith({
    Value<String>? url,
    Value<String>? path,
    Value<int>? bytes,
    Value<int>? lastUsed,
    Value<int>? rowid,
  }) {
    return FileCacheCompanion(
      url: url ?? this.url,
      path: path ?? this.path,
      bytes: bytes ?? this.bytes,
      lastUsed: lastUsed ?? this.lastUsed,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (url.present) {
      map['url'] = Variable<String>(url.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (bytes.present) {
      map['bytes'] = Variable<int>(bytes.value);
    }
    if (lastUsed.present) {
      map['last_used'] = Variable<int>(lastUsed.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FileCacheCompanion(')
          ..write('url: $url, ')
          ..write('path: $path, ')
          ..write('bytes: $bytes, ')
          ..write('lastUsed: $lastUsed, ')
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

class $NotifyPrefsTable extends NotifyPrefs with TableInfo<$NotifyPrefsTable, NotifyPref> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $NotifyPrefsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _targetMeta = const VerificationMeta('target');
  @override
  late final GeneratedColumn<String> target = GeneratedColumn<String>(
    'target',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _levelMeta = const VerificationMeta('level');
  @override
  late final GeneratedColumn<String> level = GeneratedColumn<String>(
    'level',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [target, level];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'notify_prefs';
  @override
  VerificationContext validateIntegrity(Insertable<NotifyPref> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('target')) {
      context.handle(_targetMeta, target.isAcceptableOrUnknown(data['target']!, _targetMeta));
    } else if (isInserting) {
      context.missing(_targetMeta);
    }
    if (data.containsKey('level')) {
      context.handle(_levelMeta, level.isAcceptableOrUnknown(data['level']!, _levelMeta));
    } else if (isInserting) {
      context.missing(_levelMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {target};
  @override
  NotifyPref map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NotifyPref(
      target: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}target'])!,
      level: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}level'])!,
    );
  }

  @override
  $NotifyPrefsTable createAlias(String alias) {
    return $NotifyPrefsTable(attachedDatabase, alias);
  }
}

class NotifyPref extends DataClass implements Insertable<NotifyPref> {
  final String target;
  final String level;
  const NotifyPref({required this.target, required this.level});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['target'] = Variable<String>(target);
    map['level'] = Variable<String>(level);
    return map;
  }

  NotifyPrefsCompanion toCompanion(bool nullToAbsent) {
    return NotifyPrefsCompanion(target: Value(target), level: Value(level));
  }

  factory NotifyPref.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NotifyPref(
      target: serializer.fromJson<String>(json['target']),
      level: serializer.fromJson<String>(json['level']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'target': serializer.toJson<String>(target), 'level': serializer.toJson<String>(level)};
  }

  NotifyPref copyWith({String? target, String? level}) =>
      NotifyPref(target: target ?? this.target, level: level ?? this.level);
  NotifyPref copyWithCompanion(NotifyPrefsCompanion data) {
    return NotifyPref(
      target: data.target.present ? data.target.value : this.target,
      level: data.level.present ? data.level.value : this.level,
    );
  }

  @override
  String toString() {
    return (StringBuffer('NotifyPref(')
          ..write('target: $target, ')
          ..write('level: $level')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(target, level);
  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is NotifyPref && other.target == this.target && other.level == this.level);
}

class NotifyPrefsCompanion extends UpdateCompanion<NotifyPref> {
  final Value<String> target;
  final Value<String> level;
  final Value<int> rowid;
  const NotifyPrefsCompanion({
    this.target = const Value.absent(),
    this.level = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  NotifyPrefsCompanion.insert({required String target, required String level, this.rowid = const Value.absent()})
    : target = Value(target),
      level = Value(level);
  static Insertable<NotifyPref> custom({
    Expression<String>? target,
    Expression<String>? level,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (target != null) 'target': target,
      if (level != null) 'level': level,
      if (rowid != null) 'rowid': rowid,
    });
  }

  NotifyPrefsCompanion copyWith({Value<String>? target, Value<String>? level, Value<int>? rowid}) {
    return NotifyPrefsCompanion(target: target ?? this.target, level: level ?? this.level, rowid: rowid ?? this.rowid);
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (target.present) {
      map['target'] = Variable<String>(target.value);
    }
    if (level.present) {
      map['level'] = Variable<String>(level.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('NotifyPrefsCompanion(')
          ..write('target: $target, ')
          ..write('level: $level, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WordFiltersTable extends WordFilters with TableInfo<$WordFiltersTable, WordFilter> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WordFiltersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<String> scope = GeneratedColumn<String>(
    'scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sealedMeta = const VerificationMeta('sealed');
  @override
  late final GeneratedColumn<String> sealed = GeneratedColumn<String>(
    'sealed',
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
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta('enabled');
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('CHECK ("enabled" IN (0, 1))'),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
    'action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('hide'),
  );
  @override
  List<GeneratedColumn> get $columns => [scope, sealed, json, enabled, action];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'word_filters';
  @override
  VerificationContext validateIntegrity(Insertable<WordFilter> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('scope')) {
      context.handle(_scopeMeta, scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta));
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('sealed')) {
      context.handle(_sealedMeta, sealed.isAcceptableOrUnknown(data['sealed']!, _sealedMeta));
    }
    if (data.containsKey('json')) {
      context.handle(_jsonMeta, json.isAcceptableOrUnknown(data['json']!, _jsonMeta));
    }
    if (data.containsKey('enabled')) {
      context.handle(_enabledMeta, enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta));
    }
    if (data.containsKey('action')) {
      context.handle(_actionMeta, action.isAcceptableOrUnknown(data['action']!, _actionMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {scope};
  @override
  WordFilter map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WordFilter(
      scope: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}scope'])!,
      sealed: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}sealed']),
      json: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}json'])!,
      enabled: attachedDatabase.typeMapping.read(DriftSqlType.bool, data['${effectivePrefix}enabled'])!,
      action: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}action'])!,
    );
  }

  @override
  $WordFiltersTable createAlias(String alias) {
    return $WordFiltersTable(attachedDatabase, alias);
  }
}

class WordFilter extends DataClass implements Insertable<WordFilter> {
  final String scope;
  final String? sealed;
  final String json;
  final bool enabled;

  /// hide / blur.
  final String action;
  const WordFilter({required this.scope, this.sealed, required this.json, required this.enabled, required this.action});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['scope'] = Variable<String>(scope);
    if (!nullToAbsent || sealed != null) {
      map['sealed'] = Variable<String>(sealed);
    }
    map['json'] = Variable<String>(json);
    map['enabled'] = Variable<bool>(enabled);
    map['action'] = Variable<String>(action);
    return map;
  }

  WordFiltersCompanion toCompanion(bool nullToAbsent) {
    return WordFiltersCompanion(
      scope: Value(scope),
      sealed: sealed == null && nullToAbsent ? const Value.absent() : Value(sealed),
      json: Value(json),
      enabled: Value(enabled),
      action: Value(action),
    );
  }

  factory WordFilter.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WordFilter(
      scope: serializer.fromJson<String>(json['scope']),
      sealed: serializer.fromJson<String?>(json['sealed']),
      json: serializer.fromJson<String>(json['json']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      action: serializer.fromJson<String>(json['action']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'scope': serializer.toJson<String>(scope),
      'sealed': serializer.toJson<String?>(sealed),
      'json': serializer.toJson<String>(json),
      'enabled': serializer.toJson<bool>(enabled),
      'action': serializer.toJson<String>(action),
    };
  }

  WordFilter copyWith({
    String? scope,
    Value<String?> sealed = const Value.absent(),
    String? json,
    bool? enabled,
    String? action,
  }) => WordFilter(
    scope: scope ?? this.scope,
    sealed: sealed.present ? sealed.value : this.sealed,
    json: json ?? this.json,
    enabled: enabled ?? this.enabled,
    action: action ?? this.action,
  );
  WordFilter copyWithCompanion(WordFiltersCompanion data) {
    return WordFilter(
      scope: data.scope.present ? data.scope.value : this.scope,
      sealed: data.sealed.present ? data.sealed.value : this.sealed,
      json: data.json.present ? data.json.value : this.json,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      action: data.action.present ? data.action.value : this.action,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WordFilter(')
          ..write('scope: $scope, ')
          ..write('sealed: $sealed, ')
          ..write('json: $json, ')
          ..write('enabled: $enabled, ')
          ..write('action: $action')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(scope, sealed, json, enabled, action);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WordFilter &&
          other.scope == this.scope &&
          other.sealed == this.sealed &&
          other.json == this.json &&
          other.enabled == this.enabled &&
          other.action == this.action);
}

class WordFiltersCompanion extends UpdateCompanion<WordFilter> {
  final Value<String> scope;
  final Value<String?> sealed;
  final Value<String> json;
  final Value<bool> enabled;
  final Value<String> action;
  final Value<int> rowid;
  const WordFiltersCompanion({
    this.scope = const Value.absent(),
    this.sealed = const Value.absent(),
    this.json = const Value.absent(),
    this.enabled = const Value.absent(),
    this.action = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WordFiltersCompanion.insert({
    required String scope,
    this.sealed = const Value.absent(),
    this.json = const Value.absent(),
    this.enabled = const Value.absent(),
    this.action = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : scope = Value(scope);
  static Insertable<WordFilter> custom({
    Expression<String>? scope,
    Expression<String>? sealed,
    Expression<String>? json,
    Expression<bool>? enabled,
    Expression<String>? action,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (scope != null) 'scope': scope,
      if (sealed != null) 'sealed': sealed,
      if (json != null) 'json': json,
      if (enabled != null) 'enabled': enabled,
      if (action != null) 'action': action,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WordFiltersCompanion copyWith({
    Value<String>? scope,
    Value<String?>? sealed,
    Value<String>? json,
    Value<bool>? enabled,
    Value<String>? action,
    Value<int>? rowid,
  }) {
    return WordFiltersCompanion(
      scope: scope ?? this.scope,
      sealed: sealed ?? this.sealed,
      json: json ?? this.json,
      enabled: enabled ?? this.enabled,
      action: action ?? this.action,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (scope.present) {
      map['scope'] = Variable<String>(scope.value);
    }
    if (sealed.present) {
      map['sealed'] = Variable<String>(sealed.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WordFiltersCompanion(')
          ..write('scope: $scope, ')
          ..write('sealed: $sealed, ')
          ..write('json: $json, ')
          ..write('enabled: $enabled, ')
          ..write('action: $action, ')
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
  late final $CategoriesTable categories = $CategoriesTable(this);
  late final $MembersTable members = $MembersTable(this);
  late final $DmsTable dms = $DmsTable(this);
  late final $MessagesTable messages = $MessagesTable(this);
  late final $OutboxTable outbox = $OutboxTable(this);
  late final $UploadsTable uploads = $UploadsTable(this);
  late final $DraftsTable drafts = $DraftsTable(this);
  late final $FileCacheTable fileCache = $FileCacheTable(this);
  late final $RelationshipsTable relationships = $RelationshipsTable(this);
  late final $ReadStatesTable readStates = $ReadStatesTable(this);
  late final $NotifyPrefsTable notifyPrefs = $NotifyPrefsTable(this);
  late final $WordFiltersTable wordFilters = $WordFiltersTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    meta,
    users,
    pins,
    servers,
    channels,
    categories,
    members,
    dms,
    messages,
    outbox,
    uploads,
    drafts,
    fileCache,
    relationships,
    readStates,
    notifyPrefs,
    wordFilters,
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
  Value<String?> avatar,
  Value<String?> status,
  Value<String?> customStatus,
  Value<bool> bot,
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
  Value<String?> avatar,
  Value<String?> status,
  Value<String?> customStatus,
  Value<bool> bot,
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

  ColumnFilters<String> get avatar =>
      $composableBuilder(column: $table.avatar, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get customStatus =>
      $composableBuilder(column: $table.customStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get bot => $composableBuilder(column: $table.bot, builder: (column) => ColumnFilters(column));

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

  ColumnOrderings<String> get avatar =>
      $composableBuilder(column: $table.avatar, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get customStatus =>
      $composableBuilder(column: $table.customStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get bot => $composableBuilder(column: $table.bot, builder: (column) => ColumnOrderings(column));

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

  GeneratedColumn<String> get avatar => $composableBuilder(column: $table.avatar, builder: (column) => column);

  GeneratedColumn<String> get status => $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get customStatus =>
      $composableBuilder(column: $table.customStatus, builder: (column) => column);

  GeneratedColumn<bool> get bot => $composableBuilder(column: $table.bot, builder: (column) => column);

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
                Value<String?> avatar = const Value.absent(),
                Value<String?> status = const Value.absent(),
                Value<String?> customStatus = const Value.absent(),
                Value<bool> bot = const Value.absent(),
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
                avatar: avatar,
                status: status,
                customStatus: customStatus,
                bot: bot,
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
                Value<String?> avatar = const Value.absent(),
                Value<String?> status = const Value.absent(),
                Value<String?> customStatus = const Value.absent(),
                Value<bool> bot = const Value.absent(),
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
                avatar: avatar,
                status: status,
                customStatus: customStatus,
                bot: bot,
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
  Value<String> kind,
  Value<String?> icon,
  Value<int> position,
  Value<int> rowid,
});
typedef $$ServersTableUpdateCompanionBuilder = ServersCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<String?> ownerId,
  Value<int> keyEpoch,
  Value<String> json,
  Value<String> kind,
  Value<String?> icon,
  Value<int> position,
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

  ColumnFilters<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get icon => $composableBuilder(column: $table.icon, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => ColumnFilters(column));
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

  ColumnOrderings<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get icon =>
      $composableBuilder(column: $table.icon, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => ColumnOrderings(column));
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

  GeneratedColumn<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get icon => $composableBuilder(column: $table.icon, builder: (column) => column);

  GeneratedColumn<int> get position => $composableBuilder(column: $table.position, builder: (column) => column);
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
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> ownerId = const Value.absent(),
                Value<int> keyEpoch = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> icon = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ServersCompanion(
                id: id,
                name: name,
                ownerId: ownerId,
                keyEpoch: keyEpoch,
                json: json,
                kind: kind,
                icon: icon,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String?> ownerId = const Value.absent(),
                Value<int> keyEpoch = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> icon = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ServersCompanion.insert(
                id: id,
                name: name,
                ownerId: ownerId,
                keyEpoch: keyEpoch,
                json: json,
                kind: kind,
                icon: icon,
                position: position,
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
  Value<String?> categoryId,
  Value<String?> topic,
  Value<String> json,
  Value<int> rowid,
});
typedef $$ChannelsTableUpdateCompanionBuilder = ChannelsCompanion Function({
  Value<String> id,
  Value<String> serverId,
  Value<String> name,
  Value<String> type,
  Value<int> position,
  Value<String?> categoryId,
  Value<String?> topic,
  Value<String> json,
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

  ColumnFilters<String> get categoryId =>
      $composableBuilder(column: $table.categoryId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get topic =>
      $composableBuilder(column: $table.topic, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get json => $composableBuilder(column: $table.json, builder: (column) => ColumnFilters(column));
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

  ColumnOrderings<String> get categoryId =>
      $composableBuilder(column: $table.categoryId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get topic =>
      $composableBuilder(column: $table.topic, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => ColumnOrderings(column));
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

  GeneratedColumn<String> get categoryId => $composableBuilder(column: $table.categoryId, builder: (column) => column);

  GeneratedColumn<String> get topic => $composableBuilder(column: $table.topic, builder: (column) => column);

  GeneratedColumn<String> get json => $composableBuilder(column: $table.json, builder: (column) => column);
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
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> serverId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String?> topic = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChannelsCompanion(
                id: id,
                serverId: serverId,
                name: name,
                type: type,
                position: position,
                categoryId: categoryId,
                topic: topic,
                json: json,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String serverId,
                required String name,
                Value<String> type = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String?> topic = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChannelsCompanion.insert(
                id: id,
                serverId: serverId,
                name: name,
                type: type,
                position: position,
                categoryId: categoryId,
                topic: topic,
                json: json,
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
typedef $$CategoriesTableCreateCompanionBuilder = CategoriesCompanion Function({
  required String id,
  required String serverId,
  required String name,
  Value<int> position,
  Value<int> rowid,
});
typedef $$CategoriesTableUpdateCompanionBuilder = CategoriesCompanion Function({
  Value<String> id,
  Value<String> serverId,
  Value<String> name,
  Value<int> position,
  Value<int> rowid,
});

class $$CategoriesTableFilterComposer extends Composer<_$CindrlyDatabase, $CategoriesTable> {
  $$CategoriesTableFilterComposer({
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

  ColumnFilters<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => ColumnFilters(column));
}

class $$CategoriesTableOrderingComposer extends Composer<_$CindrlyDatabase, $CategoriesTable> {
  $$CategoriesTableOrderingComposer({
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

  ColumnOrderings<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => ColumnOrderings(column));
}

class $$CategoriesTableAnnotationComposer extends Composer<_$CindrlyDatabase, $CategoriesTable> {
  $$CategoriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get serverId => $composableBuilder(column: $table.serverId, builder: (column) => column);

  GeneratedColumn<String> get name => $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get position => $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$CategoriesTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $CategoriesTable,
          Category,
          $$CategoriesTableFilterComposer,
          $$CategoriesTableOrderingComposer,
          $$CategoriesTableAnnotationComposer,
          $$CategoriesTableCreateCompanionBuilder,
          $$CategoriesTableUpdateCompanionBuilder,
          (Category, BaseReferences<_$CindrlyDatabase, $CategoriesTable, Category>),
          Category,
          PrefetchHooks Function()
        > {
  $$CategoriesTableTableManager(_$CindrlyDatabase db, $CategoriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$CategoriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$CategoriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$CategoriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> serverId = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<int> position = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => CategoriesCompanion(id: id, serverId: serverId, name: name, position: position, rowid: rowid),
          createCompanionCallback: ({
            required String id,
            required String serverId,
            required String name,
            Value<int> position = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => CategoriesCompanion.insert(id: id, serverId: serverId, name: name, position: position, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CategoriesTable, Category>(table),
                  BaseReferences<_$CindrlyDatabase, $CategoriesTable, Category>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CategoriesTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $CategoriesTable,
      Category,
      $$CategoriesTableFilterComposer,
      $$CategoriesTableOrderingComposer,
      $$CategoriesTableAnnotationComposer,
      $$CategoriesTableCreateCompanionBuilder,
      $$CategoriesTableUpdateCompanionBuilder,
      (Category, BaseReferences<_$CindrlyDatabase, $CategoriesTable, Category>),
      Category,
      PrefetchHooks Function()
    >;
typedef $$MembersTableCreateCompanionBuilder = MembersCompanion Function({
  required String serverId,
  required String userId,
  Value<String?> nick,
  Value<String> roles,
  Value<int?> joinedAt,
  Value<int> rowid,
});
typedef $$MembersTableUpdateCompanionBuilder = MembersCompanion Function({
  Value<String> serverId,
  Value<String> userId,
  Value<String?> nick,
  Value<String> roles,
  Value<int?> joinedAt,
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

  ColumnFilters<String> get roles =>
      $composableBuilder(column: $table.roles, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get joinedAt =>
      $composableBuilder(column: $table.joinedAt, builder: (column) => ColumnFilters(column));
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

  ColumnOrderings<String> get roles =>
      $composableBuilder(column: $table.roles, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get joinedAt =>
      $composableBuilder(column: $table.joinedAt, builder: (column) => ColumnOrderings(column));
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

  GeneratedColumn<String> get roles => $composableBuilder(column: $table.roles, builder: (column) => column);

  GeneratedColumn<int> get joinedAt => $composableBuilder(column: $table.joinedAt, builder: (column) => column);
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
          updateCompanionCallback:
              ({
                Value<String> serverId = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<String?> nick = const Value.absent(),
                Value<String> roles = const Value.absent(),
                Value<int?> joinedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MembersCompanion(
                serverId: serverId,
                userId: userId,
                nick: nick,
                roles: roles,
                joinedAt: joinedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String serverId,
                required String userId,
                Value<String?> nick = const Value.absent(),
                Value<String> roles = const Value.absent(),
                Value<int?> joinedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MembersCompanion.insert(
                serverId: serverId,
                userId: userId,
                nick: nick,
                roles: roles,
                joinedAt: joinedAt,
                rowid: rowid,
              ),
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
  Value<bool> hidden,
  Value<String?> groupId,
  Value<int> rowid,
});
typedef $$DmsTableUpdateCompanionBuilder = DmsCompanion Function({
  Value<String> id,
  Value<String> userId,
  Value<bool> seenPq,
  Value<int?> lastAt,
  Value<bool> hidden,
  Value<String?> groupId,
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

  ColumnFilters<bool> get hidden =>
      $composableBuilder(column: $table.hidden, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => ColumnFilters(column));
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

  ColumnOrderings<bool> get hidden =>
      $composableBuilder(column: $table.hidden, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => ColumnOrderings(column));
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

  GeneratedColumn<bool> get hidden => $composableBuilder(column: $table.hidden, builder: (column) => column);

  GeneratedColumn<String> get groupId => $composableBuilder(column: $table.groupId, builder: (column) => column);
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
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<bool> seenPq = const Value.absent(),
                Value<int?> lastAt = const Value.absent(),
                Value<bool> hidden = const Value.absent(),
                Value<String?> groupId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DmsCompanion(
                id: id,
                userId: userId,
                seenPq: seenPq,
                lastAt: lastAt,
                hidden: hidden,
                groupId: groupId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String userId,
                Value<bool> seenPq = const Value.absent(),
                Value<int?> lastAt = const Value.absent(),
                Value<bool> hidden = const Value.absent(),
                Value<String?> groupId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DmsCompanion.insert(
                id: id,
                userId: userId,
                seenPq: seenPq,
                lastAt: lastAt,
                hidden: hidden,
                groupId: groupId,
                rowid: rowid,
              ),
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
  Value<String?> payload,
  Value<String> reactions,
  Value<int?> expiresAt,
  Value<bool> pending,
  Value<String?> nonce,
  Value<String> state,
  Value<String?> bindingFlag,
  Value<bool> sch,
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
  Value<String?> payload,
  Value<String> reactions,
  Value<int?> expiresAt,
  Value<bool> pending,
  Value<String?> nonce,
  Value<String> state,
  Value<String?> bindingFlag,
  Value<bool> sch,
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

  ColumnFilters<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get reactions =>
      $composableBuilder(column: $table.reactions, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get pending =>
      $composableBuilder(column: $table.pending, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get nonce =>
      $composableBuilder(column: $table.nonce, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get bindingFlag =>
      $composableBuilder(column: $table.bindingFlag, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get sch => $composableBuilder(column: $table.sch, builder: (column) => ColumnFilters(column));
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

  ColumnOrderings<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get reactions =>
      $composableBuilder(column: $table.reactions, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get pending =>
      $composableBuilder(column: $table.pending, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get nonce =>
      $composableBuilder(column: $table.nonce, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get bindingFlag =>
      $composableBuilder(column: $table.bindingFlag, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get sch => $composableBuilder(column: $table.sch, builder: (column) => ColumnOrderings(column));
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

  GeneratedColumn<String> get payload => $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get reactions => $composableBuilder(column: $table.reactions, builder: (column) => column);

  GeneratedColumn<int> get expiresAt => $composableBuilder(column: $table.expiresAt, builder: (column) => column);

  GeneratedColumn<bool> get pending => $composableBuilder(column: $table.pending, builder: (column) => column);

  GeneratedColumn<String> get nonce => $composableBuilder(column: $table.nonce, builder: (column) => column);

  GeneratedColumn<String> get state => $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<String> get bindingFlag =>
      $composableBuilder(column: $table.bindingFlag, builder: (column) => column);

  GeneratedColumn<bool> get sch => $composableBuilder(column: $table.sch, builder: (column) => column);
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
                Value<String?> payload = const Value.absent(),
                Value<String> reactions = const Value.absent(),
                Value<int?> expiresAt = const Value.absent(),
                Value<bool> pending = const Value.absent(),
                Value<String?> nonce = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<String?> bindingFlag = const Value.absent(),
                Value<bool> sch = const Value.absent(),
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
                payload: payload,
                reactions: reactions,
                expiresAt: expiresAt,
                pending: pending,
                nonce: nonce,
                state: state,
                bindingFlag: bindingFlag,
                sch: sch,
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
                Value<String?> payload = const Value.absent(),
                Value<String> reactions = const Value.absent(),
                Value<int?> expiresAt = const Value.absent(),
                Value<bool> pending = const Value.absent(),
                Value<String?> nonce = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<String?> bindingFlag = const Value.absent(),
                Value<bool> sch = const Value.absent(),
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
                payload: payload,
                reactions: reactions,
                expiresAt: expiresAt,
                pending: pending,
                nonce: nonce,
                state: state,
                bindingFlag: bindingFlag,
                sch: sch,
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
typedef $$OutboxTableCreateCompanionBuilder = OutboxCompanion Function({
  required String nonce,
  required String conversationId,
  required String kind,
  required String payload,
  Value<String> state,
  Value<int> attempts,
  Value<String?> error,
  required int createdAt,
  Value<int> rowid,
});
typedef $$OutboxTableUpdateCompanionBuilder = OutboxCompanion Function({
  Value<String> nonce,
  Value<String> conversationId,
  Value<String> kind,
  Value<String> payload,
  Value<String> state,
  Value<int> attempts,
  Value<String?> error,
  Value<int> createdAt,
  Value<int> rowid,
});

class $$OutboxTableFilterComposer extends Composer<_$CindrlyDatabase, $OutboxTable> {
  $$OutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get nonce =>
      $composableBuilder(column: $table.nonce, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get error =>
      $composableBuilder(column: $table.error, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnFilters(column));
}

class $$OutboxTableOrderingComposer extends Composer<_$CindrlyDatabase, $OutboxTable> {
  $$OutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get nonce =>
      $composableBuilder(column: $table.nonce, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get error =>
      $composableBuilder(column: $table.error, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnOrderings(column));
}

class $$OutboxTableAnnotationComposer extends Composer<_$CindrlyDatabase, $OutboxTable> {
  $$OutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get nonce => $composableBuilder(column: $table.nonce, builder: (column) => column);

  GeneratedColumn<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => column);

  GeneratedColumn<String> get kind => $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get payload => $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get state => $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get attempts => $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<String> get error => $composableBuilder(column: $table.error, builder: (column) => column);

  GeneratedColumn<int> get createdAt => $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$OutboxTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $OutboxTable,
          OutboxData,
          $$OutboxTableFilterComposer,
          $$OutboxTableOrderingComposer,
          $$OutboxTableAnnotationComposer,
          $$OutboxTableCreateCompanionBuilder,
          $$OutboxTableUpdateCompanionBuilder,
          (OutboxData, BaseReferences<_$CindrlyDatabase, $OutboxTable, OutboxData>),
          OutboxData,
          PrefetchHooks Function()
        > {
  $$OutboxTableTableManager(_$CindrlyDatabase db, $OutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$OutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$OutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$OutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> nonce = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> error = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxCompanion(
                nonce: nonce,
                conversationId: conversationId,
                kind: kind,
                payload: payload,
                state: state,
                attempts: attempts,
                error: error,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String nonce,
                required String conversationId,
                required String kind,
                required String payload,
                Value<String> state = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> error = const Value.absent(),
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => OutboxCompanion.insert(
                nonce: nonce,
                conversationId: conversationId,
                kind: kind,
                payload: payload,
                state: state,
                attempts: attempts,
                error: error,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxTable, OutboxData>(table),
                  BaseReferences<_$CindrlyDatabase, $OutboxTable, OutboxData>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $OutboxTable,
      OutboxData,
      $$OutboxTableFilterComposer,
      $$OutboxTableOrderingComposer,
      $$OutboxTableAnnotationComposer,
      $$OutboxTableCreateCompanionBuilder,
      $$OutboxTableUpdateCompanionBuilder,
      (OutboxData, BaseReferences<_$CindrlyDatabase, $OutboxTable, OutboxData>),
      OutboxData,
      PrefetchHooks Function()
    >;
typedef $$UploadsTableCreateCompanionBuilder = UploadsCompanion Function({
  required String id,
  required String localPath,
  required int size,
  Value<int> offset,
  Value<String?> sha256,
  Value<String?> serverId,
  Value<String?> key,
  Value<String> state,
  Value<int> rowid,
});
typedef $$UploadsTableUpdateCompanionBuilder = UploadsCompanion Function({
  Value<String> id,
  Value<String> localPath,
  Value<int> size,
  Value<int> offset,
  Value<String?> sha256,
  Value<String?> serverId,
  Value<String?> key,
  Value<String> state,
  Value<int> rowid,
});

class $$UploadsTableFilterComposer extends Composer<_$CindrlyDatabase, $UploadsTable> {
  $$UploadsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get localPath =>
      $composableBuilder(column: $table.localPath, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get size => $composableBuilder(column: $table.size, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get offset =>
      $composableBuilder(column: $table.offset, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get key => $composableBuilder(column: $table.key, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => ColumnFilters(column));
}

class $$UploadsTableOrderingComposer extends Composer<_$CindrlyDatabase, $UploadsTable> {
  $$UploadsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get localPath =>
      $composableBuilder(column: $table.localPath, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get offset =>
      $composableBuilder(column: $table.offset, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get serverId =>
      $composableBuilder(column: $table.serverId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => ColumnOrderings(column));
}

class $$UploadsTableAnnotationComposer extends Composer<_$CindrlyDatabase, $UploadsTable> {
  $$UploadsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get localPath => $composableBuilder(column: $table.localPath, builder: (column) => column);

  GeneratedColumn<int> get size => $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<int> get offset => $composableBuilder(column: $table.offset, builder: (column) => column);

  GeneratedColumn<String> get sha256 => $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<String> get serverId => $composableBuilder(column: $table.serverId, builder: (column) => column);

  GeneratedColumn<String> get key => $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get state => $composableBuilder(column: $table.state, builder: (column) => column);
}

class $$UploadsTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $UploadsTable,
          Upload,
          $$UploadsTableFilterComposer,
          $$UploadsTableOrderingComposer,
          $$UploadsTableAnnotationComposer,
          $$UploadsTableCreateCompanionBuilder,
          $$UploadsTableUpdateCompanionBuilder,
          (Upload, BaseReferences<_$CindrlyDatabase, $UploadsTable, Upload>),
          Upload,
          PrefetchHooks Function()
        > {
  $$UploadsTableTableManager(_$CindrlyDatabase db, $UploadsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$UploadsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$UploadsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$UploadsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> localPath = const Value.absent(),
                Value<int> size = const Value.absent(),
                Value<int> offset = const Value.absent(),
                Value<String?> sha256 = const Value.absent(),
                Value<String?> serverId = const Value.absent(),
                Value<String?> key = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UploadsCompanion(
                id: id,
                localPath: localPath,
                size: size,
                offset: offset,
                sha256: sha256,
                serverId: serverId,
                key: key,
                state: state,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String localPath,
                required int size,
                Value<int> offset = const Value.absent(),
                Value<String?> sha256 = const Value.absent(),
                Value<String?> serverId = const Value.absent(),
                Value<String?> key = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UploadsCompanion.insert(
                id: id,
                localPath: localPath,
                size: size,
                offset: offset,
                sha256: sha256,
                serverId: serverId,
                key: key,
                state: state,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$UploadsTable, Upload>(table),
                  BaseReferences<_$CindrlyDatabase, $UploadsTable, Upload>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UploadsTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $UploadsTable,
      Upload,
      $$UploadsTableFilterComposer,
      $$UploadsTableOrderingComposer,
      $$UploadsTableAnnotationComposer,
      $$UploadsTableCreateCompanionBuilder,
      $$UploadsTableUpdateCompanionBuilder,
      (Upload, BaseReferences<_$CindrlyDatabase, $UploadsTable, Upload>),
      Upload,
      PrefetchHooks Function()
    >;
typedef $$DraftsTableCreateCompanionBuilder = DraftsCompanion Function({
  required String conversationId,
  required String draft,
  Value<String?> replyTo,
  Value<int> rowid,
});
typedef $$DraftsTableUpdateCompanionBuilder = DraftsCompanion Function({
  Value<String> conversationId,
  Value<String> draft,
  Value<String?> replyTo,
  Value<int> rowid,
});

class $$DraftsTableFilterComposer extends Composer<_$CindrlyDatabase, $DraftsTable> {
  $$DraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get draft =>
      $composableBuilder(column: $table.draft, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get replyTo =>
      $composableBuilder(column: $table.replyTo, builder: (column) => ColumnFilters(column));
}

class $$DraftsTableOrderingComposer extends Composer<_$CindrlyDatabase, $DraftsTable> {
  $$DraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get draft =>
      $composableBuilder(column: $table.draft, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get replyTo =>
      $composableBuilder(column: $table.replyTo, builder: (column) => ColumnOrderings(column));
}

class $$DraftsTableAnnotationComposer extends Composer<_$CindrlyDatabase, $DraftsTable> {
  $$DraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get conversationId =>
      $composableBuilder(column: $table.conversationId, builder: (column) => column);

  GeneratedColumn<String> get draft => $composableBuilder(column: $table.draft, builder: (column) => column);

  GeneratedColumn<String> get replyTo => $composableBuilder(column: $table.replyTo, builder: (column) => column);
}

class $$DraftsTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $DraftsTable,
          Draft,
          $$DraftsTableFilterComposer,
          $$DraftsTableOrderingComposer,
          $$DraftsTableAnnotationComposer,
          $$DraftsTableCreateCompanionBuilder,
          $$DraftsTableUpdateCompanionBuilder,
          (Draft, BaseReferences<_$CindrlyDatabase, $DraftsTable, Draft>),
          Draft,
          PrefetchHooks Function()
        > {
  $$DraftsTableTableManager(_$CindrlyDatabase db, $DraftsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$DraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$DraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$DraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> conversationId = const Value.absent(),
            Value<String> draft = const Value.absent(),
            Value<String?> replyTo = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => DraftsCompanion(conversationId: conversationId, draft: draft, replyTo: replyTo, rowid: rowid),
          createCompanionCallback: ({
            required String conversationId,
            required String draft,
            Value<String?> replyTo = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => DraftsCompanion.insert(conversationId: conversationId, draft: draft, replyTo: replyTo, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DraftsTable, Draft>(table),
                  BaseReferences<_$CindrlyDatabase, $DraftsTable, Draft>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $DraftsTable,
      Draft,
      $$DraftsTableFilterComposer,
      $$DraftsTableOrderingComposer,
      $$DraftsTableAnnotationComposer,
      $$DraftsTableCreateCompanionBuilder,
      $$DraftsTableUpdateCompanionBuilder,
      (Draft, BaseReferences<_$CindrlyDatabase, $DraftsTable, Draft>),
      Draft,
      PrefetchHooks Function()
    >;
typedef $$FileCacheTableCreateCompanionBuilder = FileCacheCompanion Function({
  required String url,
  required String path,
  required int bytes,
  required int lastUsed,
  Value<int> rowid,
});
typedef $$FileCacheTableUpdateCompanionBuilder = FileCacheCompanion Function({
  Value<String> url,
  Value<String> path,
  Value<int> bytes,
  Value<int> lastUsed,
  Value<int> rowid,
});

class $$FileCacheTableFilterComposer extends Composer<_$CindrlyDatabase, $FileCacheTable> {
  $$FileCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get url => $composableBuilder(column: $table.url, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get path => $composableBuilder(column: $table.path, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get bytes => $composableBuilder(column: $table.bytes, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get lastUsed =>
      $composableBuilder(column: $table.lastUsed, builder: (column) => ColumnFilters(column));
}

class $$FileCacheTableOrderingComposer extends Composer<_$CindrlyDatabase, $FileCacheTable> {
  $$FileCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get url =>
      $composableBuilder(column: $table.url, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get bytes =>
      $composableBuilder(column: $table.bytes, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get lastUsed =>
      $composableBuilder(column: $table.lastUsed, builder: (column) => ColumnOrderings(column));
}

class $$FileCacheTableAnnotationComposer extends Composer<_$CindrlyDatabase, $FileCacheTable> {
  $$FileCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get url => $composableBuilder(column: $table.url, builder: (column) => column);

  GeneratedColumn<String> get path => $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<int> get bytes => $composableBuilder(column: $table.bytes, builder: (column) => column);

  GeneratedColumn<int> get lastUsed => $composableBuilder(column: $table.lastUsed, builder: (column) => column);
}

class $$FileCacheTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $FileCacheTable,
          FileCacheData,
          $$FileCacheTableFilterComposer,
          $$FileCacheTableOrderingComposer,
          $$FileCacheTableAnnotationComposer,
          $$FileCacheTableCreateCompanionBuilder,
          $$FileCacheTableUpdateCompanionBuilder,
          (FileCacheData, BaseReferences<_$CindrlyDatabase, $FileCacheTable, FileCacheData>),
          FileCacheData,
          PrefetchHooks Function()
        > {
  $$FileCacheTableTableManager(_$CindrlyDatabase db, $FileCacheTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$FileCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$FileCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$FileCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> url = const Value.absent(),
            Value<String> path = const Value.absent(),
            Value<int> bytes = const Value.absent(),
            Value<int> lastUsed = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => FileCacheCompanion(url: url, path: path, bytes: bytes, lastUsed: lastUsed, rowid: rowid),
          createCompanionCallback: ({
            required String url,
            required String path,
            required int bytes,
            required int lastUsed,
            Value<int> rowid = const Value.absent(),
          }) => FileCacheCompanion.insert(url: url, path: path, bytes: bytes, lastUsed: lastUsed, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FileCacheTable, FileCacheData>(table),
                  BaseReferences<_$CindrlyDatabase, $FileCacheTable, FileCacheData>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FileCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $FileCacheTable,
      FileCacheData,
      $$FileCacheTableFilterComposer,
      $$FileCacheTableOrderingComposer,
      $$FileCacheTableAnnotationComposer,
      $$FileCacheTableCreateCompanionBuilder,
      $$FileCacheTableUpdateCompanionBuilder,
      (FileCacheData, BaseReferences<_$CindrlyDatabase, $FileCacheTable, FileCacheData>),
      FileCacheData,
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
typedef $$NotifyPrefsTableCreateCompanionBuilder = NotifyPrefsCompanion Function({
  required String target,
  required String level,
  Value<int> rowid,
});
typedef $$NotifyPrefsTableUpdateCompanionBuilder = NotifyPrefsCompanion Function({
  Value<String> target,
  Value<String> level,
  Value<int> rowid,
});

class $$NotifyPrefsTableFilterComposer extends Composer<_$CindrlyDatabase, $NotifyPrefsTable> {
  $$NotifyPrefsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get target =>
      $composableBuilder(column: $table.target, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get level =>
      $composableBuilder(column: $table.level, builder: (column) => ColumnFilters(column));
}

class $$NotifyPrefsTableOrderingComposer extends Composer<_$CindrlyDatabase, $NotifyPrefsTable> {
  $$NotifyPrefsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get target =>
      $composableBuilder(column: $table.target, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get level =>
      $composableBuilder(column: $table.level, builder: (column) => ColumnOrderings(column));
}

class $$NotifyPrefsTableAnnotationComposer extends Composer<_$CindrlyDatabase, $NotifyPrefsTable> {
  $$NotifyPrefsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get target => $composableBuilder(column: $table.target, builder: (column) => column);

  GeneratedColumn<String> get level => $composableBuilder(column: $table.level, builder: (column) => column);
}

class $$NotifyPrefsTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $NotifyPrefsTable,
          NotifyPref,
          $$NotifyPrefsTableFilterComposer,
          $$NotifyPrefsTableOrderingComposer,
          $$NotifyPrefsTableAnnotationComposer,
          $$NotifyPrefsTableCreateCompanionBuilder,
          $$NotifyPrefsTableUpdateCompanionBuilder,
          (NotifyPref, BaseReferences<_$CindrlyDatabase, $NotifyPrefsTable, NotifyPref>),
          NotifyPref,
          PrefetchHooks Function()
        > {
  $$NotifyPrefsTableTableManager(_$CindrlyDatabase db, $NotifyPrefsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$NotifyPrefsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$NotifyPrefsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$NotifyPrefsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> target = const Value.absent(),
            Value<String> level = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => NotifyPrefsCompanion(target: target, level: level, rowid: rowid),
          createCompanionCallback: ({
            required String target,
            required String level,
            Value<int> rowid = const Value.absent(),
          }) => NotifyPrefsCompanion.insert(target: target, level: level, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$NotifyPrefsTable, NotifyPref>(table),
                  BaseReferences<_$CindrlyDatabase, $NotifyPrefsTable, NotifyPref>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$NotifyPrefsTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $NotifyPrefsTable,
      NotifyPref,
      $$NotifyPrefsTableFilterComposer,
      $$NotifyPrefsTableOrderingComposer,
      $$NotifyPrefsTableAnnotationComposer,
      $$NotifyPrefsTableCreateCompanionBuilder,
      $$NotifyPrefsTableUpdateCompanionBuilder,
      (NotifyPref, BaseReferences<_$CindrlyDatabase, $NotifyPrefsTable, NotifyPref>),
      NotifyPref,
      PrefetchHooks Function()
    >;
typedef $$WordFiltersTableCreateCompanionBuilder = WordFiltersCompanion Function({
  required String scope,
  Value<String?> sealed,
  Value<String> json,
  Value<bool> enabled,
  Value<String> action,
  Value<int> rowid,
});
typedef $$WordFiltersTableUpdateCompanionBuilder = WordFiltersCompanion Function({
  Value<String> scope,
  Value<String?> sealed,
  Value<String> json,
  Value<bool> enabled,
  Value<String> action,
  Value<int> rowid,
});

class $$WordFiltersTableFilterComposer extends Composer<_$CindrlyDatabase, $WordFiltersTable> {
  $$WordFiltersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get sealed =>
      $composableBuilder(column: $table.sealed, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get json => $composableBuilder(column: $table.json, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => ColumnFilters(column));
}

class $$WordFiltersTableOrderingComposer extends Composer<_$CindrlyDatabase, $WordFiltersTable> {
  $$WordFiltersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sealed =>
      $composableBuilder(column: $table.sealed, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => ColumnOrderings(column));
}

class $$WordFiltersTableAnnotationComposer extends Composer<_$CindrlyDatabase, $WordFiltersTable> {
  $$WordFiltersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get scope => $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<String> get sealed => $composableBuilder(column: $table.sealed, builder: (column) => column);

  GeneratedColumn<String> get json => $composableBuilder(column: $table.json, builder: (column) => column);

  GeneratedColumn<bool> get enabled => $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<String> get action => $composableBuilder(column: $table.action, builder: (column) => column);
}

class $$WordFiltersTableTableManager
    extends
        RootTableManager<
          _$CindrlyDatabase,
          $WordFiltersTable,
          WordFilter,
          $$WordFiltersTableFilterComposer,
          $$WordFiltersTableOrderingComposer,
          $$WordFiltersTableAnnotationComposer,
          $$WordFiltersTableCreateCompanionBuilder,
          $$WordFiltersTableUpdateCompanionBuilder,
          (WordFilter, BaseReferences<_$CindrlyDatabase, $WordFiltersTable, WordFilter>),
          WordFilter,
          PrefetchHooks Function()
        > {
  $$WordFiltersTableTableManager(_$CindrlyDatabase db, $WordFiltersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$WordFiltersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$WordFiltersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$WordFiltersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> scope = const Value.absent(),
                Value<String?> sealed = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<String> action = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WordFiltersCompanion(
                scope: scope,
                sealed: sealed,
                json: json,
                enabled: enabled,
                action: action,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String scope,
                Value<String?> sealed = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<String> action = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WordFiltersCompanion.insert(
                scope: scope,
                sealed: sealed,
                json: json,
                enabled: enabled,
                action: action,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WordFiltersTable, WordFilter>(table),
                  BaseReferences<_$CindrlyDatabase, $WordFiltersTable, WordFilter>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WordFiltersTableProcessedTableManager =
    ProcessedTableManager<
      _$CindrlyDatabase,
      $WordFiltersTable,
      WordFilter,
      $$WordFiltersTableFilterComposer,
      $$WordFiltersTableOrderingComposer,
      $$WordFiltersTableAnnotationComposer,
      $$WordFiltersTableCreateCompanionBuilder,
      $$WordFiltersTableUpdateCompanionBuilder,
      (WordFilter, BaseReferences<_$CindrlyDatabase, $WordFiltersTable, WordFilter>),
      WordFilter,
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
  $$CategoriesTableTableManager get categories => $$CategoriesTableTableManager(_db, _db.categories);
  $$MembersTableTableManager get members => $$MembersTableTableManager(_db, _db.members);
  $$DmsTableTableManager get dms => $$DmsTableTableManager(_db, _db.dms);
  $$MessagesTableTableManager get messages => $$MessagesTableTableManager(_db, _db.messages);
  $$OutboxTableTableManager get outbox => $$OutboxTableTableManager(_db, _db.outbox);
  $$UploadsTableTableManager get uploads => $$UploadsTableTableManager(_db, _db.uploads);
  $$DraftsTableTableManager get drafts => $$DraftsTableTableManager(_db, _db.drafts);
  $$FileCacheTableTableManager get fileCache => $$FileCacheTableTableManager(_db, _db.fileCache);
  $$RelationshipsTableTableManager get relationships => $$RelationshipsTableTableManager(_db, _db.relationships);
  $$ReadStatesTableTableManager get readStates => $$ReadStatesTableTableManager(_db, _db.readStates);
  $$NotifyPrefsTableTableManager get notifyPrefs => $$NotifyPrefsTableTableManager(_db, _db.notifyPrefs);
  $$WordFiltersTableTableManager get wordFilters => $$WordFiltersTableTableManager(_db, _db.wordFilters);
}
