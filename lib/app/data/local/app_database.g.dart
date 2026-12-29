// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LocalProducersTable extends LocalProducers
    with TableInfo<$LocalProducersTable, LocalProducer> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalProducersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _clientIdMeta =
      const VerificationMeta('clientId');
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
      'client_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _remoteIdMeta =
      const VerificationMeta('remoteId');
  @override
  late final GeneratedColumn<String> remoteId = GeneratedColumn<String>(
      'remote_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
      'code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> firstName =
      GeneratedColumn<String>('first_name', aliasedName, false,
              type: DriftSqlType.string, requiredDuringInsert: true)
          .withConverter<String>($LocalProducersTable.$converterfirstName);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> lastName =
      GeneratedColumn<String>('last_name', aliasedName, false,
              type: DriftSqlType.string, requiredDuringInsert: true)
          .withConverter<String>($LocalProducersTable.$converterlastName);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> village =
      GeneratedColumn<String>('village', aliasedName, false,
              type: DriftSqlType.string,
              requiredDuringInsert: false,
              defaultValue: const Constant(''))
          .withConverter<String>($LocalProducersTable.$convertervillage);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> phone =
      GeneratedColumn<String>('phone', aliasedName, false,
              type: DriftSqlType.string,
              requiredDuringInsert: false,
              defaultValue: const Constant(''))
          .withConverter<String>($LocalProducersTable.$converterphone);
  static const VerificationMeta _sexMeta = const VerificationMeta('sex');
  @override
  late final GeneratedColumn<String> sex = GeneratedColumn<String>(
      'sex', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _orgMeta = const VerificationMeta('org');
  @override
  late final GeneratedColumn<String> org = GeneratedColumn<String>(
      'org', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _ageMeta = const VerificationMeta('age');
  @override
  late final GeneratedColumn<int> age = GeneratedColumn<int>(
      'age', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _isNewMeta = const VerificationMeta('isNew');
  @override
  late final GeneratedColumn<bool> isNew = GeneratedColumn<bool>(
      'is_new', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_new" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _archivedMeta =
      const VerificationMeta('archived');
  @override
  late final GeneratedColumn<bool> archived = GeneratedColumn<bool>(
      'archived', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("archived" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _tenantIdMeta =
      const VerificationMeta('tenantId');
  @override
  late final GeneratedColumn<String> tenantId = GeneratedColumn<String>(
      'tenant_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  @override
  List<GeneratedColumn> get $columns => [
        clientId,
        remoteId,
        code,
        firstName,
        lastName,
        village,
        phone,
        sex,
        org,
        age,
        isNew,
        archived,
        updatedAt,
        tenantId
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_producers';
  @override
  VerificationContext validateIntegrity(Insertable<LocalProducer> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('client_id')) {
      context.handle(_clientIdMeta,
          clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta));
    } else if (isInserting) {
      context.missing(_clientIdMeta);
    }
    if (data.containsKey('remote_id')) {
      context.handle(_remoteIdMeta,
          remoteId.isAcceptableOrUnknown(data['remote_id']!, _remoteIdMeta));
    }
    if (data.containsKey('code')) {
      context.handle(
          _codeMeta, code.isAcceptableOrUnknown(data['code']!, _codeMeta));
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('sex')) {
      context.handle(
          _sexMeta, sex.isAcceptableOrUnknown(data['sex']!, _sexMeta));
    }
    if (data.containsKey('org')) {
      context.handle(
          _orgMeta, org.isAcceptableOrUnknown(data['org']!, _orgMeta));
    }
    if (data.containsKey('age')) {
      context.handle(
          _ageMeta, age.isAcceptableOrUnknown(data['age']!, _ageMeta));
    }
    if (data.containsKey('is_new')) {
      context.handle(
          _isNewMeta, isNew.isAcceptableOrUnknown(data['is_new']!, _isNewMeta));
    }
    if (data.containsKey('archived')) {
      context.handle(_archivedMeta,
          archived.isAcceptableOrUnknown(data['archived']!, _archivedMeta));
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('tenant_id')) {
      context.handle(_tenantIdMeta,
          tenantId.isAcceptableOrUnknown(data['tenant_id']!, _tenantIdMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {clientId};
  @override
  LocalProducer map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalProducer(
      clientId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}client_id'])!,
      remoteId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}remote_id']),
      code: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}code'])!,
      firstName: $LocalProducersTable.$converterfirstName.fromSql(
          attachedDatabase.typeMapping.read(
              DriftSqlType.string, data['${effectivePrefix}first_name'])!),
      lastName: $LocalProducersTable.$converterlastName.fromSql(attachedDatabase
          .typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}last_name'])!),
      village: $LocalProducersTable.$convertervillage.fromSql(attachedDatabase
          .typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}village'])!),
      phone: $LocalProducersTable.$converterphone.fromSql(attachedDatabase
          .typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}phone'])!),
      sex: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sex'])!,
      org: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}org'])!,
      age: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}age'])!,
      isNew: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_new'])!,
      archived: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}archived'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}updated_at'])!,
      tenantId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}tenant_id'])!,
    );
  }

  @override
  $LocalProducersTable createAlias(String alias) {
    return $LocalProducersTable(attachedDatabase, alias);
  }

  static TypeConverter<String, String> $converterfirstName =
      const EncryptedText();
  static TypeConverter<String, String> $converterlastName =
      const EncryptedText();
  static TypeConverter<String, String> $convertervillage =
      const EncryptedText();
  static TypeConverter<String, String> $converterphone = const EncryptedText();
}

class LocalProducer extends DataClass implements Insertable<LocalProducer> {
  final String clientId;
  final String? remoteId;
  final String code;
  final String firstName;
  final String lastName;
  final String village;
  final String phone;
  final String sex;
  final String org;
  final int age;
  final bool isNew;
  final bool archived;
  final DateTime updatedAt;

  /// Coopérative à laquelle la fiche appartient.
  final String tenantId;
  const LocalProducer(
      {required this.clientId,
      this.remoteId,
      required this.code,
      required this.firstName,
      required this.lastName,
      required this.village,
      required this.phone,
      required this.sex,
      required this.org,
      required this.age,
      required this.isNew,
      required this.archived,
      required this.updatedAt,
      required this.tenantId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['client_id'] = Variable<String>(clientId);
    if (!nullToAbsent || remoteId != null) {
      map['remote_id'] = Variable<String>(remoteId);
    }
    map['code'] = Variable<String>(code);
    {
      map['first_name'] = Variable<String>(
          $LocalProducersTable.$converterfirstName.toSql(firstName));
    }
    {
      map['last_name'] = Variable<String>(
          $LocalProducersTable.$converterlastName.toSql(lastName));
    }
    {
      map['village'] = Variable<String>(
          $LocalProducersTable.$convertervillage.toSql(village));
    }
    {
      map['phone'] =
          Variable<String>($LocalProducersTable.$converterphone.toSql(phone));
    }
    map['sex'] = Variable<String>(sex);
    map['org'] = Variable<String>(org);
    map['age'] = Variable<int>(age);
    map['is_new'] = Variable<bool>(isNew);
    map['archived'] = Variable<bool>(archived);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['tenant_id'] = Variable<String>(tenantId);
    return map;
  }

  LocalProducersCompanion toCompanion(bool nullToAbsent) {
    return LocalProducersCompanion(
      clientId: Value(clientId),
      remoteId: remoteId == null && nullToAbsent
          ? const Value.absent()
          : Value(remoteId),
      code: Value(code),
      firstName: Value(firstName),
      lastName: Value(lastName),
      village: Value(village),
      phone: Value(phone),
      sex: Value(sex),
      org: Value(org),
      age: Value(age),
      isNew: Value(isNew),
      archived: Value(archived),
      updatedAt: Value(updatedAt),
      tenantId: Value(tenantId),
    );
  }

  factory LocalProducer.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalProducer(
      clientId: serializer.fromJson<String>(json['clientId']),
      remoteId: serializer.fromJson<String?>(json['remoteId']),
      code: serializer.fromJson<String>(json['code']),
      firstName: serializer.fromJson<String>(json['firstName']),
      lastName: serializer.fromJson<String>(json['lastName']),
      village: serializer.fromJson<String>(json['village']),
      phone: serializer.fromJson<String>(json['phone']),
      sex: serializer.fromJson<String>(json['sex']),
      org: serializer.fromJson<String>(json['org']),
      age: serializer.fromJson<int>(json['age']),
      isNew: serializer.fromJson<bool>(json['isNew']),
      archived: serializer.fromJson<bool>(json['archived']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      tenantId: serializer.fromJson<String>(json['tenantId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'clientId': serializer.toJson<String>(clientId),
      'remoteId': serializer.toJson<String?>(remoteId),
      'code': serializer.toJson<String>(code),
      'firstName': serializer.toJson<String>(firstName),
      'lastName': serializer.toJson<String>(lastName),
      'village': serializer.toJson<String>(village),
      'phone': serializer.toJson<String>(phone),
      'sex': serializer.toJson<String>(sex),
      'org': serializer.toJson<String>(org),
      'age': serializer.toJson<int>(age),
      'isNew': serializer.toJson<bool>(isNew),
      'archived': serializer.toJson<bool>(archived),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'tenantId': serializer.toJson<String>(tenantId),
    };
  }

  LocalProducer copyWith(
          {String? clientId,
          Value<String?> remoteId = const Value.absent(),
          String? code,
          String? firstName,
          String? lastName,
          String? village,
          String? phone,
          String? sex,
          String? org,
          int? age,
          bool? isNew,
          bool? archived,
          DateTime? updatedAt,
          String? tenantId}) =>
      LocalProducer(
        clientId: clientId ?? this.clientId,
        remoteId: remoteId.present ? remoteId.value : this.remoteId,
        code: code ?? this.code,
        firstName: firstName ?? this.firstName,
        lastName: lastName ?? this.lastName,
        village: village ?? this.village,
        phone: phone ?? this.phone,
        sex: sex ?? this.sex,
        org: org ?? this.org,
        age: age ?? this.age,
        isNew: isNew ?? this.isNew,
        archived: archived ?? this.archived,
        updatedAt: updatedAt ?? this.updatedAt,
        tenantId: tenantId ?? this.tenantId,
      );
  LocalProducer copyWithCompanion(LocalProducersCompanion data) {
    return LocalProducer(
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      remoteId: data.remoteId.present ? data.remoteId.value : this.remoteId,
      code: data.code.present ? data.code.value : this.code,
      firstName: data.firstName.present ? data.firstName.value : this.firstName,
      lastName: data.lastName.present ? data.lastName.value : this.lastName,
      village: data.village.present ? data.village.value : this.village,
      phone: data.phone.present ? data.phone.value : this.phone,
      sex: data.sex.present ? data.sex.value : this.sex,
      org: data.org.present ? data.org.value : this.org,
      age: data.age.present ? data.age.value : this.age,
      isNew: data.isNew.present ? data.isNew.value : this.isNew,
      archived: data.archived.present ? data.archived.value : this.archived,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      tenantId: data.tenantId.present ? data.tenantId.value : this.tenantId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalProducer(')
          ..write('clientId: $clientId, ')
          ..write('remoteId: $remoteId, ')
          ..write('code: $code, ')
          ..write('firstName: $firstName, ')
          ..write('lastName: $lastName, ')
          ..write('village: $village, ')
          ..write('phone: $phone, ')
          ..write('sex: $sex, ')
          ..write('org: $org, ')
          ..write('age: $age, ')
          ..write('isNew: $isNew, ')
          ..write('archived: $archived, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('tenantId: $tenantId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(clientId, remoteId, code, firstName, lastName,
      village, phone, sex, org, age, isNew, archived, updatedAt, tenantId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalProducer &&
          other.clientId == this.clientId &&
          other.remoteId == this.remoteId &&
          other.code == this.code &&
          other.firstName == this.firstName &&
          other.lastName == this.lastName &&
          other.village == this.village &&
          other.phone == this.phone &&
          other.sex == this.sex &&
          other.org == this.org &&
          other.age == this.age &&
          other.isNew == this.isNew &&
          other.archived == this.archived &&
          other.updatedAt == this.updatedAt &&
          other.tenantId == this.tenantId);
}

class LocalProducersCompanion extends UpdateCompanion<LocalProducer> {
  final Value<String> clientId;
  final Value<String?> remoteId;
  final Value<String> code;
  final Value<String> firstName;
  final Value<String> lastName;
  final Value<String> village;
  final Value<String> phone;
  final Value<String> sex;
  final Value<String> org;
  final Value<int> age;
  final Value<bool> isNew;
  final Value<bool> archived;
  final Value<DateTime> updatedAt;
  final Value<String> tenantId;
  final Value<int> rowid;
  const LocalProducersCompanion({
    this.clientId = const Value.absent(),
    this.remoteId = const Value.absent(),
    this.code = const Value.absent(),
    this.firstName = const Value.absent(),
    this.lastName = const Value.absent(),
    this.village = const Value.absent(),
    this.phone = const Value.absent(),
    this.sex = const Value.absent(),
    this.org = const Value.absent(),
    this.age = const Value.absent(),
    this.isNew = const Value.absent(),
    this.archived = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.tenantId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalProducersCompanion.insert({
    required String clientId,
    this.remoteId = const Value.absent(),
    required String code,
    required String firstName,
    required String lastName,
    this.village = const Value.absent(),
    this.phone = const Value.absent(),
    this.sex = const Value.absent(),
    this.org = const Value.absent(),
    this.age = const Value.absent(),
    this.isNew = const Value.absent(),
    this.archived = const Value.absent(),
    required DateTime updatedAt,
    this.tenantId = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : clientId = Value(clientId),
        code = Value(code),
        firstName = Value(firstName),
        lastName = Value(lastName),
        updatedAt = Value(updatedAt);
  static Insertable<LocalProducer> custom({
    Expression<String>? clientId,
    Expression<String>? remoteId,
    Expression<String>? code,
    Expression<String>? firstName,
    Expression<String>? lastName,
    Expression<String>? village,
    Expression<String>? phone,
    Expression<String>? sex,
    Expression<String>? org,
    Expression<int>? age,
    Expression<bool>? isNew,
    Expression<bool>? archived,
    Expression<DateTime>? updatedAt,
    Expression<String>? tenantId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (clientId != null) 'client_id': clientId,
      if (remoteId != null) 'remote_id': remoteId,
      if (code != null) 'code': code,
      if (firstName != null) 'first_name': firstName,
      if (lastName != null) 'last_name': lastName,
      if (village != null) 'village': village,
      if (phone != null) 'phone': phone,
      if (sex != null) 'sex': sex,
      if (org != null) 'org': org,
      if (age != null) 'age': age,
      if (isNew != null) 'is_new': isNew,
      if (archived != null) 'archived': archived,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (tenantId != null) 'tenant_id': tenantId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalProducersCompanion copyWith(
      {Value<String>? clientId,
      Value<String?>? remoteId,
      Value<String>? code,
      Value<String>? firstName,
      Value<String>? lastName,
      Value<String>? village,
      Value<String>? phone,
      Value<String>? sex,
      Value<String>? org,
      Value<int>? age,
      Value<bool>? isNew,
      Value<bool>? archived,
      Value<DateTime>? updatedAt,
      Value<String>? tenantId,
      Value<int>? rowid}) {
    return LocalProducersCompanion(
      clientId: clientId ?? this.clientId,
      remoteId: remoteId ?? this.remoteId,
      code: code ?? this.code,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      village: village ?? this.village,
      phone: phone ?? this.phone,
      sex: sex ?? this.sex,
      org: org ?? this.org,
      age: age ?? this.age,
      isNew: isNew ?? this.isNew,
      archived: archived ?? this.archived,
      updatedAt: updatedAt ?? this.updatedAt,
      tenantId: tenantId ?? this.tenantId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (remoteId.present) {
      map['remote_id'] = Variable<String>(remoteId.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (firstName.present) {
      map['first_name'] = Variable<String>(
          $LocalProducersTable.$converterfirstName.toSql(firstName.value));
    }
    if (lastName.present) {
      map['last_name'] = Variable<String>(
          $LocalProducersTable.$converterlastName.toSql(lastName.value));
    }
    if (village.present) {
      map['village'] = Variable<String>(
          $LocalProducersTable.$convertervillage.toSql(village.value));
    }
    if (phone.present) {
      map['phone'] = Variable<String>(
          $LocalProducersTable.$converterphone.toSql(phone.value));
    }
    if (sex.present) {
      map['sex'] = Variable<String>(sex.value);
    }
    if (org.present) {
      map['org'] = Variable<String>(org.value);
    }
    if (age.present) {
      map['age'] = Variable<int>(age.value);
    }
    if (isNew.present) {
      map['is_new'] = Variable<bool>(isNew.value);
    }
    if (archived.present) {
      map['archived'] = Variable<bool>(archived.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (tenantId.present) {
      map['tenant_id'] = Variable<String>(tenantId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalProducersCompanion(')
          ..write('clientId: $clientId, ')
          ..write('remoteId: $remoteId, ')
          ..write('code: $code, ')
          ..write('firstName: $firstName, ')
          ..write('lastName: $lastName, ')
          ..write('village: $village, ')
          ..write('phone: $phone, ')
          ..write('sex: $sex, ')
          ..write('org: $org, ')
          ..write('age: $age, ')
          ..write('isNew: $isNew, ')
          ..write('archived: $archived, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('tenantId: $tenantId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxEntriesTable extends OutboxEntries
    with TableInfo<$OutboxEntriesTable, OutboxEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _clientMutationIdMeta =
      const VerificationMeta('clientMutationId');
  @override
  late final GeneratedColumn<String> clientMutationId = GeneratedColumn<String>(
      'client_mutation_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _entityMeta = const VerificationMeta('entity');
  @override
  late final GeneratedColumn<String> entity = GeneratedColumn<String>(
      'entity', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _operationMeta =
      const VerificationMeta('operation');
  @override
  late final GeneratedColumn<String> operation = GeneratedColumn<String>(
      'operation', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> payloadJson =
      GeneratedColumn<String>('payload_json', aliasedName, false,
              type: DriftSqlType.string, requiredDuringInsert: true)
          .withConverter<String>($OutboxEntriesTable.$converterpayloadJson);
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
      'status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('pending'));
  static const VerificationMeta _lastErrorMeta =
      const VerificationMeta('lastError');
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
      'last_error', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
      'created_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _attemptsMeta =
      const VerificationMeta('attempts');
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
      'attempts', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _nextAttemptAtMeta =
      const VerificationMeta('nextAttemptAt');
  @override
  late final GeneratedColumn<DateTime> nextAttemptAt =
      GeneratedColumn<DateTime>('next_attempt_at', aliasedName, true,
          type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _accountIdMeta =
      const VerificationMeta('accountId');
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
      'account_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  @override
  List<GeneratedColumn> get $columns => [
        id,
        clientMutationId,
        entity,
        operation,
        payloadJson,
        status,
        lastError,
        createdAt,
        updatedAt,
        attempts,
        nextAttemptAt,
        accountId
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox_entries';
  @override
  VerificationContext validateIntegrity(Insertable<OutboxEntry> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('client_mutation_id')) {
      context.handle(
          _clientMutationIdMeta,
          clientMutationId.isAcceptableOrUnknown(
              data['client_mutation_id']!, _clientMutationIdMeta));
    } else if (isInserting) {
      context.missing(_clientMutationIdMeta);
    }
    if (data.containsKey('entity')) {
      context.handle(_entityMeta,
          entity.isAcceptableOrUnknown(data['entity']!, _entityMeta));
    } else if (isInserting) {
      context.missing(_entityMeta);
    }
    if (data.containsKey('operation')) {
      context.handle(_operationMeta,
          operation.isAcceptableOrUnknown(data['operation']!, _operationMeta));
    } else if (isInserting) {
      context.missing(_operationMeta);
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta,
          status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    }
    if (data.containsKey('last_error')) {
      context.handle(_lastErrorMeta,
          lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta));
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta,
          createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('attempts')) {
      context.handle(_attemptsMeta,
          attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta));
    }
    if (data.containsKey('next_attempt_at')) {
      context.handle(
          _nextAttemptAtMeta,
          nextAttemptAt.isAcceptableOrUnknown(
              data['next_attempt_at']!, _nextAttemptAtMeta));
    }
    if (data.containsKey('account_id')) {
      context.handle(_accountIdMeta,
          accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OutboxEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxEntry(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      clientMutationId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}client_mutation_id'])!,
      entity: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}entity'])!,
      operation: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}operation'])!,
      payloadJson: $OutboxEntriesTable.$converterpayloadJson.fromSql(
          attachedDatabase.typeMapping.read(
              DriftSqlType.string, data['${effectivePrefix}payload_json'])!),
      status: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}status'])!,
      lastError: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}last_error']),
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}updated_at'])!,
      attempts: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}attempts'])!,
      nextAttemptAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}next_attempt_at']),
      accountId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}account_id'])!,
    );
  }

  @override
  $OutboxEntriesTable createAlias(String alias) {
    return $OutboxEntriesTable(attachedDatabase, alias);
  }

  static TypeConverter<String, String> $converterpayloadJson =
      const EncryptedText();
}

class OutboxEntry extends DataClass implements Insertable<OutboxEntry> {
  final int id;
  final String clientMutationId;
  final String entity;
  final String operation;
  final String payloadJson;
  final String status;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Tentatives d'envoi déjà faites (backoff + plafond).
  final int attempts;

  /// Prochain essai autorisé (null = tout de suite).
  final DateTime? nextAttemptAt;

  /// Compte producteur propriétaire de la mutation. Vide = technicien / legacy.
  final String accountId;
  const OutboxEntry(
      {required this.id,
      required this.clientMutationId,
      required this.entity,
      required this.operation,
      required this.payloadJson,
      required this.status,
      this.lastError,
      required this.createdAt,
      required this.updatedAt,
      required this.attempts,
      this.nextAttemptAt,
      required this.accountId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['client_mutation_id'] = Variable<String>(clientMutationId);
    map['entity'] = Variable<String>(entity);
    map['operation'] = Variable<String>(operation);
    {
      map['payload_json'] = Variable<String>(
          $OutboxEntriesTable.$converterpayloadJson.toSql(payloadJson));
    }
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || nextAttemptAt != null) {
      map['next_attempt_at'] = Variable<DateTime>(nextAttemptAt);
    }
    map['account_id'] = Variable<String>(accountId);
    return map;
  }

  OutboxEntriesCompanion toCompanion(bool nullToAbsent) {
    return OutboxEntriesCompanion(
      id: Value(id),
      clientMutationId: Value(clientMutationId),
      entity: Value(entity),
      operation: Value(operation),
      payloadJson: Value(payloadJson),
      status: Value(status),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      attempts: Value(attempts),
      nextAttemptAt: nextAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(nextAttemptAt),
      accountId: Value(accountId),
    );
  }

  factory OutboxEntry.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxEntry(
      id: serializer.fromJson<int>(json['id']),
      clientMutationId: serializer.fromJson<String>(json['clientMutationId']),
      entity: serializer.fromJson<String>(json['entity']),
      operation: serializer.fromJson<String>(json['operation']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      status: serializer.fromJson<String>(json['status']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      attempts: serializer.fromJson<int>(json['attempts']),
      nextAttemptAt: serializer.fromJson<DateTime?>(json['nextAttemptAt']),
      accountId: serializer.fromJson<String>(json['accountId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'clientMutationId': serializer.toJson<String>(clientMutationId),
      'entity': serializer.toJson<String>(entity),
      'operation': serializer.toJson<String>(operation),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'status': serializer.toJson<String>(status),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'attempts': serializer.toJson<int>(attempts),
      'nextAttemptAt': serializer.toJson<DateTime?>(nextAttemptAt),
      'accountId': serializer.toJson<String>(accountId),
    };
  }

  OutboxEntry copyWith(
          {int? id,
          String? clientMutationId,
          String? entity,
          String? operation,
          String? payloadJson,
          String? status,
          Value<String?> lastError = const Value.absent(),
          DateTime? createdAt,
          DateTime? updatedAt,
          int? attempts,
          Value<DateTime?> nextAttemptAt = const Value.absent(),
          String? accountId}) =>
      OutboxEntry(
        id: id ?? this.id,
        clientMutationId: clientMutationId ?? this.clientMutationId,
        entity: entity ?? this.entity,
        operation: operation ?? this.operation,
        payloadJson: payloadJson ?? this.payloadJson,
        status: status ?? this.status,
        lastError: lastError.present ? lastError.value : this.lastError,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        attempts: attempts ?? this.attempts,
        nextAttemptAt:
            nextAttemptAt.present ? nextAttemptAt.value : this.nextAttemptAt,
        accountId: accountId ?? this.accountId,
      );
  OutboxEntry copyWithCompanion(OutboxEntriesCompanion data) {
    return OutboxEntry(
      id: data.id.present ? data.id.value : this.id,
      clientMutationId: data.clientMutationId.present
          ? data.clientMutationId.value
          : this.clientMutationId,
      entity: data.entity.present ? data.entity.value : this.entity,
      operation: data.operation.present ? data.operation.value : this.operation,
      payloadJson:
          data.payloadJson.present ? data.payloadJson.value : this.payloadJson,
      status: data.status.present ? data.status.value : this.status,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      nextAttemptAt: data.nextAttemptAt.present
          ? data.nextAttemptAt.value
          : this.nextAttemptAt,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxEntry(')
          ..write('id: $id, ')
          ..write('clientMutationId: $clientMutationId, ')
          ..write('entity: $entity, ')
          ..write('operation: $operation, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('status: $status, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('attempts: $attempts, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('accountId: $accountId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      clientMutationId,
      entity,
      operation,
      payloadJson,
      status,
      lastError,
      createdAt,
      updatedAt,
      attempts,
      nextAttemptAt,
      accountId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxEntry &&
          other.id == this.id &&
          other.clientMutationId == this.clientMutationId &&
          other.entity == this.entity &&
          other.operation == this.operation &&
          other.payloadJson == this.payloadJson &&
          other.status == this.status &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.attempts == this.attempts &&
          other.nextAttemptAt == this.nextAttemptAt &&
          other.accountId == this.accountId);
}

class OutboxEntriesCompanion extends UpdateCompanion<OutboxEntry> {
  final Value<int> id;
  final Value<String> clientMutationId;
  final Value<String> entity;
  final Value<String> operation;
  final Value<String> payloadJson;
  final Value<String> status;
  final Value<String?> lastError;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> attempts;
  final Value<DateTime?> nextAttemptAt;
  final Value<String> accountId;
  const OutboxEntriesCompanion({
    this.id = const Value.absent(),
    this.clientMutationId = const Value.absent(),
    this.entity = const Value.absent(),
    this.operation = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.status = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.attempts = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.accountId = const Value.absent(),
  });
  OutboxEntriesCompanion.insert({
    this.id = const Value.absent(),
    required String clientMutationId,
    required String entity,
    required String operation,
    required String payloadJson,
    this.status = const Value.absent(),
    this.lastError = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.attempts = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.accountId = const Value.absent(),
  })  : clientMutationId = Value(clientMutationId),
        entity = Value(entity),
        operation = Value(operation),
        payloadJson = Value(payloadJson),
        createdAt = Value(createdAt),
        updatedAt = Value(updatedAt);
  static Insertable<OutboxEntry> custom({
    Expression<int>? id,
    Expression<String>? clientMutationId,
    Expression<String>? entity,
    Expression<String>? operation,
    Expression<String>? payloadJson,
    Expression<String>? status,
    Expression<String>? lastError,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? attempts,
    Expression<DateTime>? nextAttemptAt,
    Expression<String>? accountId,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (clientMutationId != null) 'client_mutation_id': clientMutationId,
      if (entity != null) 'entity': entity,
      if (operation != null) 'operation': operation,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (status != null) 'status': status,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (attempts != null) 'attempts': attempts,
      if (nextAttemptAt != null) 'next_attempt_at': nextAttemptAt,
      if (accountId != null) 'account_id': accountId,
    });
  }

  OutboxEntriesCompanion copyWith(
      {Value<int>? id,
      Value<String>? clientMutationId,
      Value<String>? entity,
      Value<String>? operation,
      Value<String>? payloadJson,
      Value<String>? status,
      Value<String?>? lastError,
      Value<DateTime>? createdAt,
      Value<DateTime>? updatedAt,
      Value<int>? attempts,
      Value<DateTime?>? nextAttemptAt,
      Value<String>? accountId}) {
    return OutboxEntriesCompanion(
      id: id ?? this.id,
      clientMutationId: clientMutationId ?? this.clientMutationId,
      entity: entity ?? this.entity,
      operation: operation ?? this.operation,
      payloadJson: payloadJson ?? this.payloadJson,
      status: status ?? this.status,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
      accountId: accountId ?? this.accountId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (clientMutationId.present) {
      map['client_mutation_id'] = Variable<String>(clientMutationId.value);
    }
    if (entity.present) {
      map['entity'] = Variable<String>(entity.value);
    }
    if (operation.present) {
      map['operation'] = Variable<String>(operation.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(
          $OutboxEntriesTable.$converterpayloadJson.toSql(payloadJson.value));
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (nextAttemptAt.present) {
      map['next_attempt_at'] = Variable<DateTime>(nextAttemptAt.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxEntriesCompanion(')
          ..write('id: $id, ')
          ..write('clientMutationId: $clientMutationId, ')
          ..write('entity: $entity, ')
          ..write('operation: $operation, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('status: $status, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('attempts: $attempts, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('accountId: $accountId')
          ..write(')'))
        .toString();
  }
}

class $LocalCommerceTable extends LocalCommerce
    with TableInfo<$LocalCommerceTable, LocalCommerceData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalCommerceTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
      'kind', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> label =
      GeneratedColumn<String>('label', aliasedName, false,
              type: DriftSqlType.string, requiredDuringInsert: true)
          .withConverter<String>($LocalCommerceTable.$converterlabel);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> producerName =
      GeneratedColumn<String>('producer_name', aliasedName, false,
              type: DriftSqlType.string, requiredDuringInsert: true)
          .withConverter<String>($LocalCommerceTable.$converterproducerName);
  static const VerificationMeta _producerCodeMeta =
      const VerificationMeta('producerCode');
  @override
  late final GeneratedColumn<String> producerCode = GeneratedColumn<String>(
      'producer_code', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _amountMeta = const VerificationMeta('amount');
  @override
  late final GeneratedColumn<double> amount = GeneratedColumn<double>(
      'amount', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _qtyMeta = const VerificationMeta('qty');
  @override
  late final GeneratedColumn<double> qty = GeneratedColumn<double>(
      'qty', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _unitMeta = const VerificationMeta('unit');
  @override
  late final GeneratedColumn<String> unit = GeneratedColumn<String>(
      'unit', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _categoryMeta =
      const VerificationMeta('category');
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
      'category', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<DateTime> at = GeneratedColumn<DateTime>(
      'at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _tenantIdMeta =
      const VerificationMeta('tenantId');
  @override
  late final GeneratedColumn<String> tenantId = GeneratedColumn<String>(
      'tenant_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  @override
  List<GeneratedColumn> get $columns => [
        id,
        kind,
        label,
        producerName,
        producerCode,
        amount,
        qty,
        unit,
        category,
        at,
        tenantId
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_commerce';
  @override
  VerificationContext validateIntegrity(Insertable<LocalCommerceData> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('kind')) {
      context.handle(
          _kindMeta, kind.isAcceptableOrUnknown(data['kind']!, _kindMeta));
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('producer_code')) {
      context.handle(
          _producerCodeMeta,
          producerCode.isAcceptableOrUnknown(
              data['producer_code']!, _producerCodeMeta));
    }
    if (data.containsKey('amount')) {
      context.handle(_amountMeta,
          amount.isAcceptableOrUnknown(data['amount']!, _amountMeta));
    }
    if (data.containsKey('qty')) {
      context.handle(
          _qtyMeta, qty.isAcceptableOrUnknown(data['qty']!, _qtyMeta));
    }
    if (data.containsKey('unit')) {
      context.handle(
          _unitMeta, unit.isAcceptableOrUnknown(data['unit']!, _unitMeta));
    }
    if (data.containsKey('category')) {
      context.handle(_categoryMeta,
          category.isAcceptableOrUnknown(data['category']!, _categoryMeta));
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('tenant_id')) {
      context.handle(_tenantIdMeta,
          tenantId.isAcceptableOrUnknown(data['tenant_id']!, _tenantIdMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalCommerceData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalCommerceData(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      kind: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}kind'])!,
      label: $LocalCommerceTable.$converterlabel.fromSql(attachedDatabase
          .typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}label'])!),
      producerName: $LocalCommerceTable.$converterproducerName.fromSql(
          attachedDatabase.typeMapping.read(
              DriftSqlType.string, data['${effectivePrefix}producer_name'])!),
      producerCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}producer_code'])!,
      amount: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}amount'])!,
      qty: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}qty'])!,
      unit: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}unit'])!,
      category: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}category'])!,
      at: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}at'])!,
      tenantId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}tenant_id'])!,
    );
  }

  @override
  $LocalCommerceTable createAlias(String alias) {
    return $LocalCommerceTable(attachedDatabase, alias);
  }

  static TypeConverter<String, String> $converterlabel = const EncryptedText();
  static TypeConverter<String, String> $converterproducerName =
      const EncryptedText();
}

class LocalCommerceData extends DataClass
    implements Insertable<LocalCommerceData> {
  final int id;
  final String kind;
  final String label;
  final String producerName;
  final String producerCode;
  final double amount;
  final double qty;
  final String unit;
  final String category;
  final DateTime at;

  /// Coopérative dans laquelle l'écriture a été faite.
  final String tenantId;
  const LocalCommerceData(
      {required this.id,
      required this.kind,
      required this.label,
      required this.producerName,
      required this.producerCode,
      required this.amount,
      required this.qty,
      required this.unit,
      required this.category,
      required this.at,
      required this.tenantId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['kind'] = Variable<String>(kind);
    {
      map['label'] =
          Variable<String>($LocalCommerceTable.$converterlabel.toSql(label));
    }
    {
      map['producer_name'] = Variable<String>(
          $LocalCommerceTable.$converterproducerName.toSql(producerName));
    }
    map['producer_code'] = Variable<String>(producerCode);
    map['amount'] = Variable<double>(amount);
    map['qty'] = Variable<double>(qty);
    map['unit'] = Variable<String>(unit);
    map['category'] = Variable<String>(category);
    map['at'] = Variable<DateTime>(at);
    map['tenant_id'] = Variable<String>(tenantId);
    return map;
  }

  LocalCommerceCompanion toCompanion(bool nullToAbsent) {
    return LocalCommerceCompanion(
      id: Value(id),
      kind: Value(kind),
      label: Value(label),
      producerName: Value(producerName),
      producerCode: Value(producerCode),
      amount: Value(amount),
      qty: Value(qty),
      unit: Value(unit),
      category: Value(category),
      at: Value(at),
      tenantId: Value(tenantId),
    );
  }

  factory LocalCommerceData.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalCommerceData(
      id: serializer.fromJson<int>(json['id']),
      kind: serializer.fromJson<String>(json['kind']),
      label: serializer.fromJson<String>(json['label']),
      producerName: serializer.fromJson<String>(json['producerName']),
      producerCode: serializer.fromJson<String>(json['producerCode']),
      amount: serializer.fromJson<double>(json['amount']),
      qty: serializer.fromJson<double>(json['qty']),
      unit: serializer.fromJson<String>(json['unit']),
      category: serializer.fromJson<String>(json['category']),
      at: serializer.fromJson<DateTime>(json['at']),
      tenantId: serializer.fromJson<String>(json['tenantId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'kind': serializer.toJson<String>(kind),
      'label': serializer.toJson<String>(label),
      'producerName': serializer.toJson<String>(producerName),
      'producerCode': serializer.toJson<String>(producerCode),
      'amount': serializer.toJson<double>(amount),
      'qty': serializer.toJson<double>(qty),
      'unit': serializer.toJson<String>(unit),
      'category': serializer.toJson<String>(category),
      'at': serializer.toJson<DateTime>(at),
      'tenantId': serializer.toJson<String>(tenantId),
    };
  }

  LocalCommerceData copyWith(
          {int? id,
          String? kind,
          String? label,
          String? producerName,
          String? producerCode,
          double? amount,
          double? qty,
          String? unit,
          String? category,
          DateTime? at,
          String? tenantId}) =>
      LocalCommerceData(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        label: label ?? this.label,
        producerName: producerName ?? this.producerName,
        producerCode: producerCode ?? this.producerCode,
        amount: amount ?? this.amount,
        qty: qty ?? this.qty,
        unit: unit ?? this.unit,
        category: category ?? this.category,
        at: at ?? this.at,
        tenantId: tenantId ?? this.tenantId,
      );
  LocalCommerceData copyWithCompanion(LocalCommerceCompanion data) {
    return LocalCommerceData(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      label: data.label.present ? data.label.value : this.label,
      producerName: data.producerName.present
          ? data.producerName.value
          : this.producerName,
      producerCode: data.producerCode.present
          ? data.producerCode.value
          : this.producerCode,
      amount: data.amount.present ? data.amount.value : this.amount,
      qty: data.qty.present ? data.qty.value : this.qty,
      unit: data.unit.present ? data.unit.value : this.unit,
      category: data.category.present ? data.category.value : this.category,
      at: data.at.present ? data.at.value : this.at,
      tenantId: data.tenantId.present ? data.tenantId.value : this.tenantId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalCommerceData(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('label: $label, ')
          ..write('producerName: $producerName, ')
          ..write('producerCode: $producerCode, ')
          ..write('amount: $amount, ')
          ..write('qty: $qty, ')
          ..write('unit: $unit, ')
          ..write('category: $category, ')
          ..write('at: $at, ')
          ..write('tenantId: $tenantId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, kind, label, producerName, producerCode,
      amount, qty, unit, category, at, tenantId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalCommerceData &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.label == this.label &&
          other.producerName == this.producerName &&
          other.producerCode == this.producerCode &&
          other.amount == this.amount &&
          other.qty == this.qty &&
          other.unit == this.unit &&
          other.category == this.category &&
          other.at == this.at &&
          other.tenantId == this.tenantId);
}

class LocalCommerceCompanion extends UpdateCompanion<LocalCommerceData> {
  final Value<int> id;
  final Value<String> kind;
  final Value<String> label;
  final Value<String> producerName;
  final Value<String> producerCode;
  final Value<double> amount;
  final Value<double> qty;
  final Value<String> unit;
  final Value<String> category;
  final Value<DateTime> at;
  final Value<String> tenantId;
  const LocalCommerceCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.label = const Value.absent(),
    this.producerName = const Value.absent(),
    this.producerCode = const Value.absent(),
    this.amount = const Value.absent(),
    this.qty = const Value.absent(),
    this.unit = const Value.absent(),
    this.category = const Value.absent(),
    this.at = const Value.absent(),
    this.tenantId = const Value.absent(),
  });
  LocalCommerceCompanion.insert({
    this.id = const Value.absent(),
    required String kind,
    required String label,
    required String producerName,
    this.producerCode = const Value.absent(),
    this.amount = const Value.absent(),
    this.qty = const Value.absent(),
    this.unit = const Value.absent(),
    this.category = const Value.absent(),
    required DateTime at,
    this.tenantId = const Value.absent(),
  })  : kind = Value(kind),
        label = Value(label),
        producerName = Value(producerName),
        at = Value(at);
  static Insertable<LocalCommerceData> custom({
    Expression<int>? id,
    Expression<String>? kind,
    Expression<String>? label,
    Expression<String>? producerName,
    Expression<String>? producerCode,
    Expression<double>? amount,
    Expression<double>? qty,
    Expression<String>? unit,
    Expression<String>? category,
    Expression<DateTime>? at,
    Expression<String>? tenantId,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (label != null) 'label': label,
      if (producerName != null) 'producer_name': producerName,
      if (producerCode != null) 'producer_code': producerCode,
      if (amount != null) 'amount': amount,
      if (qty != null) 'qty': qty,
      if (unit != null) 'unit': unit,
      if (category != null) 'category': category,
      if (at != null) 'at': at,
      if (tenantId != null) 'tenant_id': tenantId,
    });
  }

  LocalCommerceCompanion copyWith(
      {Value<int>? id,
      Value<String>? kind,
      Value<String>? label,
      Value<String>? producerName,
      Value<String>? producerCode,
      Value<double>? amount,
      Value<double>? qty,
      Value<String>? unit,
      Value<String>? category,
      Value<DateTime>? at,
      Value<String>? tenantId}) {
    return LocalCommerceCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      label: label ?? this.label,
      producerName: producerName ?? this.producerName,
      producerCode: producerCode ?? this.producerCode,
      amount: amount ?? this.amount,
      qty: qty ?? this.qty,
      unit: unit ?? this.unit,
      category: category ?? this.category,
      at: at ?? this.at,
      tenantId: tenantId ?? this.tenantId,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(
          $LocalCommerceTable.$converterlabel.toSql(label.value));
    }
    if (producerName.present) {
      map['producer_name'] = Variable<String>(
          $LocalCommerceTable.$converterproducerName.toSql(producerName.value));
    }
    if (producerCode.present) {
      map['producer_code'] = Variable<String>(producerCode.value);
    }
    if (amount.present) {
      map['amount'] = Variable<double>(amount.value);
    }
    if (qty.present) {
      map['qty'] = Variable<double>(qty.value);
    }
    if (unit.present) {
      map['unit'] = Variable<String>(unit.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (at.present) {
      map['at'] = Variable<DateTime>(at.value);
    }
    if (tenantId.present) {
      map['tenant_id'] = Variable<String>(tenantId.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalCommerceCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('label: $label, ')
          ..write('producerName: $producerName, ')
          ..write('producerCode: $producerCode, ')
          ..write('amount: $amount, ')
          ..write('qty: $qty, ')
          ..write('unit: $unit, ')
          ..write('category: $category, ')
          ..write('at: $at, ')
          ..write('tenantId: $tenantId')
          ..write(')'))
        .toString();
  }
}

class $LocalPlotsTable extends LocalPlots
    with TableInfo<$LocalPlotsTable, LocalPlot> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPlotsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _clientIdMeta =
      const VerificationMeta('clientId');
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
      'client_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _ownerClientIdMeta =
      const VerificationMeta('ownerClientId');
  @override
  late final GeneratedColumn<String> ownerClientId = GeneratedColumn<String>(
      'owner_client_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _ownerRemoteIdMeta =
      const VerificationMeta('ownerRemoteId');
  @override
  late final GeneratedColumn<String> ownerRemoteId = GeneratedColumn<String>(
      'owner_remote_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _remoteIdMeta =
      const VerificationMeta('remoteId');
  @override
  late final GeneratedColumn<String> remoteId = GeneratedColumn<String>(
      'remote_id', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
      'code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _areaHaMeta = const VerificationMeta('areaHa');
  @override
  late final GeneratedColumn<double> areaHa = GeneratedColumn<double>(
      'area_ha', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  @override
  late final GeneratedColumnWithTypeConverter<double?, String> lat =
      GeneratedColumn<String>('lat', aliasedName, true,
              type: DriftSqlType.string, requiredDuringInsert: false)
          .withConverter<double?>($LocalPlotsTable.$converterlat);
  @override
  late final GeneratedColumnWithTypeConverter<double?, String> lng =
      GeneratedColumn<String>('lng', aliasedName, true,
              type: DriftSqlType.string, requiredDuringInsert: false)
          .withConverter<double?>($LocalPlotsTable.$converterlng);
  @override
  late final GeneratedColumnWithTypeConverter<String, String> contourJson =
      GeneratedColumn<String>('contour_json', aliasedName, false,
              type: DriftSqlType.string,
              requiredDuringInsert: false,
              defaultValue: const Constant('[]'))
          .withConverter<String>($LocalPlotsTable.$convertercontourJson);
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
      'status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _statusBgMeta =
      const VerificationMeta('statusBg');
  @override
  late final GeneratedColumn<int> statusBg = GeneratedColumn<int>(
      'status_bg', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _statusInkMeta =
      const VerificationMeta('statusInk');
  @override
  late final GeneratedColumn<int> statusInk = GeneratedColumn<int>(
      'status_ink', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _cropsMeta = const VerificationMeta('crops');
  @override
  late final GeneratedColumn<String> crops = GeneratedColumn<String>(
      'crops', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  @override
  late final GeneratedColumnWithTypeConverter<String?, String> label =
      GeneratedColumn<String>('label', aliasedName, true,
              type: DriftSqlType.string, requiredDuringInsert: false)
          .withConverter<String?>($LocalPlotsTable.$converterlabeln);
  static const VerificationMeta _syncStatusMeta =
      const VerificationMeta('syncStatus');
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
      'sync_status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('pending'));
  static const VerificationMeta _tenantIdMeta =
      const VerificationMeta('tenantId');
  @override
  late final GeneratedColumn<String> tenantId = GeneratedColumn<String>(
      'tenant_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _accountIdMeta =
      const VerificationMeta('accountId');
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
      'account_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _originMeta = const VerificationMeta('origin');
  @override
  late final GeneratedColumn<String> origin = GeneratedColumn<String>(
      'origin', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('local'));
  @override
  List<GeneratedColumn> get $columns => [
        clientId,
        ownerClientId,
        ownerRemoteId,
        remoteId,
        code,
        areaHa,
        lat,
        lng,
        contourJson,
        status,
        statusBg,
        statusInk,
        crops,
        label,
        syncStatus,
        tenantId,
        updatedAt,
        accountId,
        origin
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_plots';
  @override
  VerificationContext validateIntegrity(Insertable<LocalPlot> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('client_id')) {
      context.handle(_clientIdMeta,
          clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta));
    } else if (isInserting) {
      context.missing(_clientIdMeta);
    }
    if (data.containsKey('owner_client_id')) {
      context.handle(
          _ownerClientIdMeta,
          ownerClientId.isAcceptableOrUnknown(
              data['owner_client_id']!, _ownerClientIdMeta));
    } else if (isInserting) {
      context.missing(_ownerClientIdMeta);
    }
    if (data.containsKey('owner_remote_id')) {
      context.handle(
          _ownerRemoteIdMeta,
          ownerRemoteId.isAcceptableOrUnknown(
              data['owner_remote_id']!, _ownerRemoteIdMeta));
    }
    if (data.containsKey('remote_id')) {
      context.handle(_remoteIdMeta,
          remoteId.isAcceptableOrUnknown(data['remote_id']!, _remoteIdMeta));
    }
    if (data.containsKey('code')) {
      context.handle(
          _codeMeta, code.isAcceptableOrUnknown(data['code']!, _codeMeta));
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('area_ha')) {
      context.handle(_areaHaMeta,
          areaHa.isAcceptableOrUnknown(data['area_ha']!, _areaHaMeta));
    }
    if (data.containsKey('status')) {
      context.handle(_statusMeta,
          status.isAcceptableOrUnknown(data['status']!, _statusMeta));
    }
    if (data.containsKey('status_bg')) {
      context.handle(_statusBgMeta,
          statusBg.isAcceptableOrUnknown(data['status_bg']!, _statusBgMeta));
    }
    if (data.containsKey('status_ink')) {
      context.handle(_statusInkMeta,
          statusInk.isAcceptableOrUnknown(data['status_ink']!, _statusInkMeta));
    }
    if (data.containsKey('crops')) {
      context.handle(
          _cropsMeta, crops.isAcceptableOrUnknown(data['crops']!, _cropsMeta));
    }
    if (data.containsKey('sync_status')) {
      context.handle(
          _syncStatusMeta,
          syncStatus.isAcceptableOrUnknown(
              data['sync_status']!, _syncStatusMeta));
    }
    if (data.containsKey('tenant_id')) {
      context.handle(_tenantIdMeta,
          tenantId.isAcceptableOrUnknown(data['tenant_id']!, _tenantIdMeta));
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(_accountIdMeta,
          accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta));
    }
    if (data.containsKey('origin')) {
      context.handle(_originMeta,
          origin.isAcceptableOrUnknown(data['origin']!, _originMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {clientId, accountId};
  @override
  LocalPlot map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPlot(
      clientId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}client_id'])!,
      ownerClientId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}owner_client_id'])!,
      ownerRemoteId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}owner_remote_id']),
      remoteId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}remote_id']),
      code: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}code'])!,
      areaHa: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}area_ha'])!,
      lat: $LocalPlotsTable.$converterlat.fromSql(attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}lat'])),
      lng: $LocalPlotsTable.$converterlng.fromSql(attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}lng'])),
      contourJson: $LocalPlotsTable.$convertercontourJson.fromSql(
          attachedDatabase.typeMapping.read(
              DriftSqlType.string, data['${effectivePrefix}contour_json'])!),
      status: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}status'])!,
      statusBg: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}status_bg'])!,
      statusInk: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}status_ink'])!,
      crops: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}crops'])!,
      label: $LocalPlotsTable.$converterlabeln.fromSql(attachedDatabase
          .typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}label'])),
      syncStatus: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sync_status'])!,
      tenantId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}tenant_id'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}updated_at'])!,
      accountId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}account_id'])!,
      origin: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}origin'])!,
    );
  }

  @override
  $LocalPlotsTable createAlias(String alias) {
    return $LocalPlotsTable(attachedDatabase, alias);
  }

  static TypeConverter<double?, String?> $converterlat =
      const EncryptedCoordinate();
  static TypeConverter<double?, String?> $converterlng =
      const EncryptedCoordinate();
  static TypeConverter<String, String> $convertercontourJson =
      const EncryptedText();
  static TypeConverter<String, String> $converterlabel = const EncryptedText();
  static TypeConverter<String?, String?> $converterlabeln =
      NullAwareTypeConverter.wrap($converterlabel);
}

class LocalPlot extends DataClass implements Insertable<LocalPlot> {
  final String clientId;
  final String ownerClientId;
  final String? ownerRemoteId;
  final String? remoteId;
  final String code;
  final double areaHa;
  final double? lat;
  final double? lng;
  final String contourJson;
  final String status;
  final int statusBg;
  final int statusInk;
  final String crops;
  final String? label;

  /// pending | syncing | synced | error
  final String syncStatus;
  final String tenantId;
  final DateTime updatedAt;

  /// Compte producteur (parcelles `MOI`). Vide = technicien / legacy.
  final String accountId;

  /// `local` = relevée sur ce téléphone ; `server` = déjà enregistrée (coop / technicien).
  final String origin;
  const LocalPlot(
      {required this.clientId,
      required this.ownerClientId,
      this.ownerRemoteId,
      this.remoteId,
      required this.code,
      required this.areaHa,
      this.lat,
      this.lng,
      required this.contourJson,
      required this.status,
      required this.statusBg,
      required this.statusInk,
      required this.crops,
      this.label,
      required this.syncStatus,
      required this.tenantId,
      required this.updatedAt,
      required this.accountId,
      required this.origin});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['client_id'] = Variable<String>(clientId);
    map['owner_client_id'] = Variable<String>(ownerClientId);
    if (!nullToAbsent || ownerRemoteId != null) {
      map['owner_remote_id'] = Variable<String>(ownerRemoteId);
    }
    if (!nullToAbsent || remoteId != null) {
      map['remote_id'] = Variable<String>(remoteId);
    }
    map['code'] = Variable<String>(code);
    map['area_ha'] = Variable<double>(areaHa);
    if (!nullToAbsent || lat != null) {
      map['lat'] = Variable<String>($LocalPlotsTable.$converterlat.toSql(lat));
    }
    if (!nullToAbsent || lng != null) {
      map['lng'] = Variable<String>($LocalPlotsTable.$converterlng.toSql(lng));
    }
    {
      map['contour_json'] = Variable<String>(
          $LocalPlotsTable.$convertercontourJson.toSql(contourJson));
    }
    map['status'] = Variable<String>(status);
    map['status_bg'] = Variable<int>(statusBg);
    map['status_ink'] = Variable<int>(statusInk);
    map['crops'] = Variable<String>(crops);
    if (!nullToAbsent || label != null) {
      map['label'] =
          Variable<String>($LocalPlotsTable.$converterlabeln.toSql(label));
    }
    map['sync_status'] = Variable<String>(syncStatus);
    map['tenant_id'] = Variable<String>(tenantId);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['account_id'] = Variable<String>(accountId);
    map['origin'] = Variable<String>(origin);
    return map;
  }

  LocalPlotsCompanion toCompanion(bool nullToAbsent) {
    return LocalPlotsCompanion(
      clientId: Value(clientId),
      ownerClientId: Value(ownerClientId),
      ownerRemoteId: ownerRemoteId == null && nullToAbsent
          ? const Value.absent()
          : Value(ownerRemoteId),
      remoteId: remoteId == null && nullToAbsent
          ? const Value.absent()
          : Value(remoteId),
      code: Value(code),
      areaHa: Value(areaHa),
      lat: lat == null && nullToAbsent ? const Value.absent() : Value(lat),
      lng: lng == null && nullToAbsent ? const Value.absent() : Value(lng),
      contourJson: Value(contourJson),
      status: Value(status),
      statusBg: Value(statusBg),
      statusInk: Value(statusInk),
      crops: Value(crops),
      label:
          label == null && nullToAbsent ? const Value.absent() : Value(label),
      syncStatus: Value(syncStatus),
      tenantId: Value(tenantId),
      updatedAt: Value(updatedAt),
      accountId: Value(accountId),
      origin: Value(origin),
    );
  }

  factory LocalPlot.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPlot(
      clientId: serializer.fromJson<String>(json['clientId']),
      ownerClientId: serializer.fromJson<String>(json['ownerClientId']),
      ownerRemoteId: serializer.fromJson<String?>(json['ownerRemoteId']),
      remoteId: serializer.fromJson<String?>(json['remoteId']),
      code: serializer.fromJson<String>(json['code']),
      areaHa: serializer.fromJson<double>(json['areaHa']),
      lat: serializer.fromJson<double?>(json['lat']),
      lng: serializer.fromJson<double?>(json['lng']),
      contourJson: serializer.fromJson<String>(json['contourJson']),
      status: serializer.fromJson<String>(json['status']),
      statusBg: serializer.fromJson<int>(json['statusBg']),
      statusInk: serializer.fromJson<int>(json['statusInk']),
      crops: serializer.fromJson<String>(json['crops']),
      label: serializer.fromJson<String?>(json['label']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      tenantId: serializer.fromJson<String>(json['tenantId']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      accountId: serializer.fromJson<String>(json['accountId']),
      origin: serializer.fromJson<String>(json['origin']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'clientId': serializer.toJson<String>(clientId),
      'ownerClientId': serializer.toJson<String>(ownerClientId),
      'ownerRemoteId': serializer.toJson<String?>(ownerRemoteId),
      'remoteId': serializer.toJson<String?>(remoteId),
      'code': serializer.toJson<String>(code),
      'areaHa': serializer.toJson<double>(areaHa),
      'lat': serializer.toJson<double?>(lat),
      'lng': serializer.toJson<double?>(lng),
      'contourJson': serializer.toJson<String>(contourJson),
      'status': serializer.toJson<String>(status),
      'statusBg': serializer.toJson<int>(statusBg),
      'statusInk': serializer.toJson<int>(statusInk),
      'crops': serializer.toJson<String>(crops),
      'label': serializer.toJson<String?>(label),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'tenantId': serializer.toJson<String>(tenantId),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'accountId': serializer.toJson<String>(accountId),
      'origin': serializer.toJson<String>(origin),
    };
  }

  LocalPlot copyWith(
          {String? clientId,
          String? ownerClientId,
          Value<String?> ownerRemoteId = const Value.absent(),
          Value<String?> remoteId = const Value.absent(),
          String? code,
          double? areaHa,
          Value<double?> lat = const Value.absent(),
          Value<double?> lng = const Value.absent(),
          String? contourJson,
          String? status,
          int? statusBg,
          int? statusInk,
          String? crops,
          Value<String?> label = const Value.absent(),
          String? syncStatus,
          String? tenantId,
          DateTime? updatedAt,
          String? accountId,
          String? origin}) =>
      LocalPlot(
        clientId: clientId ?? this.clientId,
        ownerClientId: ownerClientId ?? this.ownerClientId,
        ownerRemoteId:
            ownerRemoteId.present ? ownerRemoteId.value : this.ownerRemoteId,
        remoteId: remoteId.present ? remoteId.value : this.remoteId,
        code: code ?? this.code,
        areaHa: areaHa ?? this.areaHa,
        lat: lat.present ? lat.value : this.lat,
        lng: lng.present ? lng.value : this.lng,
        contourJson: contourJson ?? this.contourJson,
        status: status ?? this.status,
        statusBg: statusBg ?? this.statusBg,
        statusInk: statusInk ?? this.statusInk,
        crops: crops ?? this.crops,
        label: label.present ? label.value : this.label,
        syncStatus: syncStatus ?? this.syncStatus,
        tenantId: tenantId ?? this.tenantId,
        updatedAt: updatedAt ?? this.updatedAt,
        accountId: accountId ?? this.accountId,
        origin: origin ?? this.origin,
      );
  LocalPlot copyWithCompanion(LocalPlotsCompanion data) {
    return LocalPlot(
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      ownerClientId: data.ownerClientId.present
          ? data.ownerClientId.value
          : this.ownerClientId,
      ownerRemoteId: data.ownerRemoteId.present
          ? data.ownerRemoteId.value
          : this.ownerRemoteId,
      remoteId: data.remoteId.present ? data.remoteId.value : this.remoteId,
      code: data.code.present ? data.code.value : this.code,
      areaHa: data.areaHa.present ? data.areaHa.value : this.areaHa,
      lat: data.lat.present ? data.lat.value : this.lat,
      lng: data.lng.present ? data.lng.value : this.lng,
      contourJson:
          data.contourJson.present ? data.contourJson.value : this.contourJson,
      status: data.status.present ? data.status.value : this.status,
      statusBg: data.statusBg.present ? data.statusBg.value : this.statusBg,
      statusInk: data.statusInk.present ? data.statusInk.value : this.statusInk,
      crops: data.crops.present ? data.crops.value : this.crops,
      label: data.label.present ? data.label.value : this.label,
      syncStatus:
          data.syncStatus.present ? data.syncStatus.value : this.syncStatus,
      tenantId: data.tenantId.present ? data.tenantId.value : this.tenantId,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      origin: data.origin.present ? data.origin.value : this.origin,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPlot(')
          ..write('clientId: $clientId, ')
          ..write('ownerClientId: $ownerClientId, ')
          ..write('ownerRemoteId: $ownerRemoteId, ')
          ..write('remoteId: $remoteId, ')
          ..write('code: $code, ')
          ..write('areaHa: $areaHa, ')
          ..write('lat: $lat, ')
          ..write('lng: $lng, ')
          ..write('contourJson: $contourJson, ')
          ..write('status: $status, ')
          ..write('statusBg: $statusBg, ')
          ..write('statusInk: $statusInk, ')
          ..write('crops: $crops, ')
          ..write('label: $label, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('tenantId: $tenantId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('accountId: $accountId, ')
          ..write('origin: $origin')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      clientId,
      ownerClientId,
      ownerRemoteId,
      remoteId,
      code,
      areaHa,
      lat,
      lng,
      contourJson,
      status,
      statusBg,
      statusInk,
      crops,
      label,
      syncStatus,
      tenantId,
      updatedAt,
      accountId,
      origin);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPlot &&
          other.clientId == this.clientId &&
          other.ownerClientId == this.ownerClientId &&
          other.ownerRemoteId == this.ownerRemoteId &&
          other.remoteId == this.remoteId &&
          other.code == this.code &&
          other.areaHa == this.areaHa &&
          other.lat == this.lat &&
          other.lng == this.lng &&
          other.contourJson == this.contourJson &&
          other.status == this.status &&
          other.statusBg == this.statusBg &&
          other.statusInk == this.statusInk &&
          other.crops == this.crops &&
          other.label == this.label &&
          other.syncStatus == this.syncStatus &&
          other.tenantId == this.tenantId &&
          other.updatedAt == this.updatedAt &&
          other.accountId == this.accountId &&
          other.origin == this.origin);
}

class LocalPlotsCompanion extends UpdateCompanion<LocalPlot> {
  final Value<String> clientId;
  final Value<String> ownerClientId;
  final Value<String?> ownerRemoteId;
  final Value<String?> remoteId;
  final Value<String> code;
  final Value<double> areaHa;
  final Value<double?> lat;
  final Value<double?> lng;
  final Value<String> contourJson;
  final Value<String> status;
  final Value<int> statusBg;
  final Value<int> statusInk;
  final Value<String> crops;
  final Value<String?> label;
  final Value<String> syncStatus;
  final Value<String> tenantId;
  final Value<DateTime> updatedAt;
  final Value<String> accountId;
  final Value<String> origin;
  final Value<int> rowid;
  const LocalPlotsCompanion({
    this.clientId = const Value.absent(),
    this.ownerClientId = const Value.absent(),
    this.ownerRemoteId = const Value.absent(),
    this.remoteId = const Value.absent(),
    this.code = const Value.absent(),
    this.areaHa = const Value.absent(),
    this.lat = const Value.absent(),
    this.lng = const Value.absent(),
    this.contourJson = const Value.absent(),
    this.status = const Value.absent(),
    this.statusBg = const Value.absent(),
    this.statusInk = const Value.absent(),
    this.crops = const Value.absent(),
    this.label = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.tenantId = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.accountId = const Value.absent(),
    this.origin = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPlotsCompanion.insert({
    required String clientId,
    required String ownerClientId,
    this.ownerRemoteId = const Value.absent(),
    this.remoteId = const Value.absent(),
    required String code,
    this.areaHa = const Value.absent(),
    this.lat = const Value.absent(),
    this.lng = const Value.absent(),
    this.contourJson = const Value.absent(),
    this.status = const Value.absent(),
    this.statusBg = const Value.absent(),
    this.statusInk = const Value.absent(),
    this.crops = const Value.absent(),
    this.label = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.tenantId = const Value.absent(),
    required DateTime updatedAt,
    this.accountId = const Value.absent(),
    this.origin = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : clientId = Value(clientId),
        ownerClientId = Value(ownerClientId),
        code = Value(code),
        updatedAt = Value(updatedAt);
  static Insertable<LocalPlot> custom({
    Expression<String>? clientId,
    Expression<String>? ownerClientId,
    Expression<String>? ownerRemoteId,
    Expression<String>? remoteId,
    Expression<String>? code,
    Expression<double>? areaHa,
    Expression<String>? lat,
    Expression<String>? lng,
    Expression<String>? contourJson,
    Expression<String>? status,
    Expression<int>? statusBg,
    Expression<int>? statusInk,
    Expression<String>? crops,
    Expression<String>? label,
    Expression<String>? syncStatus,
    Expression<String>? tenantId,
    Expression<DateTime>? updatedAt,
    Expression<String>? accountId,
    Expression<String>? origin,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (clientId != null) 'client_id': clientId,
      if (ownerClientId != null) 'owner_client_id': ownerClientId,
      if (ownerRemoteId != null) 'owner_remote_id': ownerRemoteId,
      if (remoteId != null) 'remote_id': remoteId,
      if (code != null) 'code': code,
      if (areaHa != null) 'area_ha': areaHa,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (contourJson != null) 'contour_json': contourJson,
      if (status != null) 'status': status,
      if (statusBg != null) 'status_bg': statusBg,
      if (statusInk != null) 'status_ink': statusInk,
      if (crops != null) 'crops': crops,
      if (label != null) 'label': label,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (tenantId != null) 'tenant_id': tenantId,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (accountId != null) 'account_id': accountId,
      if (origin != null) 'origin': origin,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPlotsCompanion copyWith(
      {Value<String>? clientId,
      Value<String>? ownerClientId,
      Value<String?>? ownerRemoteId,
      Value<String?>? remoteId,
      Value<String>? code,
      Value<double>? areaHa,
      Value<double?>? lat,
      Value<double?>? lng,
      Value<String>? contourJson,
      Value<String>? status,
      Value<int>? statusBg,
      Value<int>? statusInk,
      Value<String>? crops,
      Value<String?>? label,
      Value<String>? syncStatus,
      Value<String>? tenantId,
      Value<DateTime>? updatedAt,
      Value<String>? accountId,
      Value<String>? origin,
      Value<int>? rowid}) {
    return LocalPlotsCompanion(
      clientId: clientId ?? this.clientId,
      ownerClientId: ownerClientId ?? this.ownerClientId,
      ownerRemoteId: ownerRemoteId ?? this.ownerRemoteId,
      remoteId: remoteId ?? this.remoteId,
      code: code ?? this.code,
      areaHa: areaHa ?? this.areaHa,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      contourJson: contourJson ?? this.contourJson,
      status: status ?? this.status,
      statusBg: statusBg ?? this.statusBg,
      statusInk: statusInk ?? this.statusInk,
      crops: crops ?? this.crops,
      label: label ?? this.label,
      syncStatus: syncStatus ?? this.syncStatus,
      tenantId: tenantId ?? this.tenantId,
      updatedAt: updatedAt ?? this.updatedAt,
      accountId: accountId ?? this.accountId,
      origin: origin ?? this.origin,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (ownerClientId.present) {
      map['owner_client_id'] = Variable<String>(ownerClientId.value);
    }
    if (ownerRemoteId.present) {
      map['owner_remote_id'] = Variable<String>(ownerRemoteId.value);
    }
    if (remoteId.present) {
      map['remote_id'] = Variable<String>(remoteId.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (areaHa.present) {
      map['area_ha'] = Variable<double>(areaHa.value);
    }
    if (lat.present) {
      map['lat'] =
          Variable<String>($LocalPlotsTable.$converterlat.toSql(lat.value));
    }
    if (lng.present) {
      map['lng'] =
          Variable<String>($LocalPlotsTable.$converterlng.toSql(lng.value));
    }
    if (contourJson.present) {
      map['contour_json'] = Variable<String>(
          $LocalPlotsTable.$convertercontourJson.toSql(contourJson.value));
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (statusBg.present) {
      map['status_bg'] = Variable<int>(statusBg.value);
    }
    if (statusInk.present) {
      map['status_ink'] = Variable<int>(statusInk.value);
    }
    if (crops.present) {
      map['crops'] = Variable<String>(crops.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(
          $LocalPlotsTable.$converterlabeln.toSql(label.value));
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (tenantId.present) {
      map['tenant_id'] = Variable<String>(tenantId.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (origin.present) {
      map['origin'] = Variable<String>(origin.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPlotsCompanion(')
          ..write('clientId: $clientId, ')
          ..write('ownerClientId: $ownerClientId, ')
          ..write('ownerRemoteId: $ownerRemoteId, ')
          ..write('remoteId: $remoteId, ')
          ..write('code: $code, ')
          ..write('areaHa: $areaHa, ')
          ..write('lat: $lat, ')
          ..write('lng: $lng, ')
          ..write('contourJson: $contourJson, ')
          ..write('status: $status, ')
          ..write('statusBg: $statusBg, ')
          ..write('statusInk: $statusInk, ')
          ..write('crops: $crops, ')
          ..write('label: $label, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('tenantId: $tenantId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('accountId: $accountId, ')
          ..write('origin: $origin, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalCropPlansTable extends LocalCropPlans
    with TableInfo<$LocalCropPlansTable, LocalCropPlan> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalCropPlansTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _plotCodeMeta =
      const VerificationMeta('plotCode');
  @override
  late final GeneratedColumn<String> plotCode = GeneratedColumn<String>(
      'plot_code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _seasonMeta = const VerificationMeta('season');
  @override
  late final GeneratedColumn<int> season = GeneratedColumn<int>(
      'season', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _cropsJsonMeta =
      const VerificationMeta('cropsJson');
  @override
  late final GeneratedColumn<String> cropsJson = GeneratedColumn<String>(
      'crops_json', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('[]'));
  static const VerificationMeta _ownerClientIdMeta =
      const VerificationMeta('ownerClientId');
  @override
  late final GeneratedColumn<String> ownerClientId = GeneratedColumn<String>(
      'owner_client_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _syncStatusMeta =
      const VerificationMeta('syncStatus');
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
      'sync_status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('pending'));
  static const VerificationMeta _tenantIdMeta =
      const VerificationMeta('tenantId');
  @override
  late final GeneratedColumn<String> tenantId = GeneratedColumn<String>(
      'tenant_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  static const VerificationMeta _updatedAtMeta =
      const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
      'updated_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _accountIdMeta =
      const VerificationMeta('accountId');
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
      'account_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant(''));
  @override
  List<GeneratedColumn> get $columns => [
        plotCode,
        season,
        cropsJson,
        ownerClientId,
        syncStatus,
        tenantId,
        updatedAt,
        accountId
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_crop_plans';
  @override
  VerificationContext validateIntegrity(Insertable<LocalCropPlan> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('plot_code')) {
      context.handle(_plotCodeMeta,
          plotCode.isAcceptableOrUnknown(data['plot_code']!, _plotCodeMeta));
    } else if (isInserting) {
      context.missing(_plotCodeMeta);
    }
    if (data.containsKey('season')) {
      context.handle(_seasonMeta,
          season.isAcceptableOrUnknown(data['season']!, _seasonMeta));
    } else if (isInserting) {
      context.missing(_seasonMeta);
    }
    if (data.containsKey('crops_json')) {
      context.handle(_cropsJsonMeta,
          cropsJson.isAcceptableOrUnknown(data['crops_json']!, _cropsJsonMeta));
    }
    if (data.containsKey('owner_client_id')) {
      context.handle(
          _ownerClientIdMeta,
          ownerClientId.isAcceptableOrUnknown(
              data['owner_client_id']!, _ownerClientIdMeta));
    }
    if (data.containsKey('sync_status')) {
      context.handle(
          _syncStatusMeta,
          syncStatus.isAcceptableOrUnknown(
              data['sync_status']!, _syncStatusMeta));
    }
    if (data.containsKey('tenant_id')) {
      context.handle(_tenantIdMeta,
          tenantId.isAcceptableOrUnknown(data['tenant_id']!, _tenantIdMeta));
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta,
          updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(_accountIdMeta,
          accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey =>
      {plotCode, season, tenantId, accountId};
  @override
  LocalCropPlan map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalCropPlan(
      plotCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}plot_code'])!,
      season: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}season'])!,
      cropsJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}crops_json'])!,
      ownerClientId: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}owner_client_id'])!,
      syncStatus: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sync_status'])!,
      tenantId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}tenant_id'])!,
      updatedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}updated_at'])!,
      accountId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}account_id'])!,
    );
  }

  @override
  $LocalCropPlansTable createAlias(String alias) {
    return $LocalCropPlansTable(attachedDatabase, alias);
  }
}

class LocalCropPlan extends DataClass implements Insertable<LocalCropPlan> {
  final String plotCode;
  final int season;
  final String cropsJson;
  final String ownerClientId;

  /// pending | synced
  final String syncStatus;
  final String tenantId;
  final DateTime updatedAt;

  /// Compte producteur. Vide = technicien / legacy.
  final String accountId;
  const LocalCropPlan(
      {required this.plotCode,
      required this.season,
      required this.cropsJson,
      required this.ownerClientId,
      required this.syncStatus,
      required this.tenantId,
      required this.updatedAt,
      required this.accountId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['plot_code'] = Variable<String>(plotCode);
    map['season'] = Variable<int>(season);
    map['crops_json'] = Variable<String>(cropsJson);
    map['owner_client_id'] = Variable<String>(ownerClientId);
    map['sync_status'] = Variable<String>(syncStatus);
    map['tenant_id'] = Variable<String>(tenantId);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['account_id'] = Variable<String>(accountId);
    return map;
  }

  LocalCropPlansCompanion toCompanion(bool nullToAbsent) {
    return LocalCropPlansCompanion(
      plotCode: Value(plotCode),
      season: Value(season),
      cropsJson: Value(cropsJson),
      ownerClientId: Value(ownerClientId),
      syncStatus: Value(syncStatus),
      tenantId: Value(tenantId),
      updatedAt: Value(updatedAt),
      accountId: Value(accountId),
    );
  }

  factory LocalCropPlan.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalCropPlan(
      plotCode: serializer.fromJson<String>(json['plotCode']),
      season: serializer.fromJson<int>(json['season']),
      cropsJson: serializer.fromJson<String>(json['cropsJson']),
      ownerClientId: serializer.fromJson<String>(json['ownerClientId']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      tenantId: serializer.fromJson<String>(json['tenantId']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      accountId: serializer.fromJson<String>(json['accountId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'plotCode': serializer.toJson<String>(plotCode),
      'season': serializer.toJson<int>(season),
      'cropsJson': serializer.toJson<String>(cropsJson),
      'ownerClientId': serializer.toJson<String>(ownerClientId),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'tenantId': serializer.toJson<String>(tenantId),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'accountId': serializer.toJson<String>(accountId),
    };
  }

  LocalCropPlan copyWith(
          {String? plotCode,
          int? season,
          String? cropsJson,
          String? ownerClientId,
          String? syncStatus,
          String? tenantId,
          DateTime? updatedAt,
          String? accountId}) =>
      LocalCropPlan(
        plotCode: plotCode ?? this.plotCode,
        season: season ?? this.season,
        cropsJson: cropsJson ?? this.cropsJson,
        ownerClientId: ownerClientId ?? this.ownerClientId,
        syncStatus: syncStatus ?? this.syncStatus,
        tenantId: tenantId ?? this.tenantId,
        updatedAt: updatedAt ?? this.updatedAt,
        accountId: accountId ?? this.accountId,
      );
  LocalCropPlan copyWithCompanion(LocalCropPlansCompanion data) {
    return LocalCropPlan(
      plotCode: data.plotCode.present ? data.plotCode.value : this.plotCode,
      season: data.season.present ? data.season.value : this.season,
      cropsJson: data.cropsJson.present ? data.cropsJson.value : this.cropsJson,
      ownerClientId: data.ownerClientId.present
          ? data.ownerClientId.value
          : this.ownerClientId,
      syncStatus:
          data.syncStatus.present ? data.syncStatus.value : this.syncStatus,
      tenantId: data.tenantId.present ? data.tenantId.value : this.tenantId,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalCropPlan(')
          ..write('plotCode: $plotCode, ')
          ..write('season: $season, ')
          ..write('cropsJson: $cropsJson, ')
          ..write('ownerClientId: $ownerClientId, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('tenantId: $tenantId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('accountId: $accountId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(plotCode, season, cropsJson, ownerClientId,
      syncStatus, tenantId, updatedAt, accountId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalCropPlan &&
          other.plotCode == this.plotCode &&
          other.season == this.season &&
          other.cropsJson == this.cropsJson &&
          other.ownerClientId == this.ownerClientId &&
          other.syncStatus == this.syncStatus &&
          other.tenantId == this.tenantId &&
          other.updatedAt == this.updatedAt &&
          other.accountId == this.accountId);
}

class LocalCropPlansCompanion extends UpdateCompanion<LocalCropPlan> {
  final Value<String> plotCode;
  final Value<int> season;
  final Value<String> cropsJson;
  final Value<String> ownerClientId;
  final Value<String> syncStatus;
  final Value<String> tenantId;
  final Value<DateTime> updatedAt;
  final Value<String> accountId;
  final Value<int> rowid;
  const LocalCropPlansCompanion({
    this.plotCode = const Value.absent(),
    this.season = const Value.absent(),
    this.cropsJson = const Value.absent(),
    this.ownerClientId = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.tenantId = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.accountId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalCropPlansCompanion.insert({
    required String plotCode,
    required int season,
    this.cropsJson = const Value.absent(),
    this.ownerClientId = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.tenantId = const Value.absent(),
    required DateTime updatedAt,
    this.accountId = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : plotCode = Value(plotCode),
        season = Value(season),
        updatedAt = Value(updatedAt);
  static Insertable<LocalCropPlan> custom({
    Expression<String>? plotCode,
    Expression<int>? season,
    Expression<String>? cropsJson,
    Expression<String>? ownerClientId,
    Expression<String>? syncStatus,
    Expression<String>? tenantId,
    Expression<DateTime>? updatedAt,
    Expression<String>? accountId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (plotCode != null) 'plot_code': plotCode,
      if (season != null) 'season': season,
      if (cropsJson != null) 'crops_json': cropsJson,
      if (ownerClientId != null) 'owner_client_id': ownerClientId,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (tenantId != null) 'tenant_id': tenantId,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (accountId != null) 'account_id': accountId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalCropPlansCompanion copyWith(
      {Value<String>? plotCode,
      Value<int>? season,
      Value<String>? cropsJson,
      Value<String>? ownerClientId,
      Value<String>? syncStatus,
      Value<String>? tenantId,
      Value<DateTime>? updatedAt,
      Value<String>? accountId,
      Value<int>? rowid}) {
    return LocalCropPlansCompanion(
      plotCode: plotCode ?? this.plotCode,
      season: season ?? this.season,
      cropsJson: cropsJson ?? this.cropsJson,
      ownerClientId: ownerClientId ?? this.ownerClientId,
      syncStatus: syncStatus ?? this.syncStatus,
      tenantId: tenantId ?? this.tenantId,
      updatedAt: updatedAt ?? this.updatedAt,
      accountId: accountId ?? this.accountId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (plotCode.present) {
      map['plot_code'] = Variable<String>(plotCode.value);
    }
    if (season.present) {
      map['season'] = Variable<int>(season.value);
    }
    if (cropsJson.present) {
      map['crops_json'] = Variable<String>(cropsJson.value);
    }
    if (ownerClientId.present) {
      map['owner_client_id'] = Variable<String>(ownerClientId.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (tenantId.present) {
      map['tenant_id'] = Variable<String>(tenantId.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalCropPlansCompanion(')
          ..write('plotCode: $plotCode, ')
          ..write('season: $season, ')
          ..write('cropsJson: $cropsJson, ')
          ..write('ownerClientId: $ownerClientId, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('tenantId: $tenantId, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('accountId: $accountId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LocalProducersTable localProducers = $LocalProducersTable(this);
  late final $OutboxEntriesTable outboxEntries = $OutboxEntriesTable(this);
  late final $LocalCommerceTable localCommerce = $LocalCommerceTable(this);
  late final $LocalPlotsTable localPlots = $LocalPlotsTable(this);
  late final $LocalCropPlansTable localCropPlans = $LocalCropPlansTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        localProducers,
        outboxEntries,
        localCommerce,
        localPlots,
        localCropPlans
      ];
}

typedef $$LocalProducersTableCreateCompanionBuilder = LocalProducersCompanion
    Function({
  required String clientId,
  Value<String?> remoteId,
  required String code,
  required String firstName,
  required String lastName,
  Value<String> village,
  Value<String> phone,
  Value<String> sex,
  Value<String> org,
  Value<int> age,
  Value<bool> isNew,
  Value<bool> archived,
  required DateTime updatedAt,
  Value<String> tenantId,
  Value<int> rowid,
});
typedef $$LocalProducersTableUpdateCompanionBuilder = LocalProducersCompanion
    Function({
  Value<String> clientId,
  Value<String?> remoteId,
  Value<String> code,
  Value<String> firstName,
  Value<String> lastName,
  Value<String> village,
  Value<String> phone,
  Value<String> sex,
  Value<String> org,
  Value<int> age,
  Value<bool> isNew,
  Value<bool> archived,
  Value<DateTime> updatedAt,
  Value<String> tenantId,
  Value<int> rowid,
});

class $$LocalProducersTableFilterComposer
    extends Composer<_$AppDatabase, $LocalProducersTable> {
  $$LocalProducersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get clientId => $composableBuilder(
      column: $table.clientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get remoteId => $composableBuilder(
      column: $table.remoteId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get code => $composableBuilder(
      column: $table.code, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get firstName =>
      $composableBuilder(
          column: $table.firstName,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get lastName =>
      $composableBuilder(
          column: $table.lastName,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get village =>
      $composableBuilder(
          column: $table.village,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get phone =>
      $composableBuilder(
          column: $table.phone,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get sex => $composableBuilder(
      column: $table.sex, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get org => $composableBuilder(
      column: $table.org, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get age => $composableBuilder(
      column: $table.age, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isNew => $composableBuilder(
      column: $table.isNew, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get archived => $composableBuilder(
      column: $table.archived, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnFilters(column));
}

class $$LocalProducersTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalProducersTable> {
  $$LocalProducersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get clientId => $composableBuilder(
      column: $table.clientId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get remoteId => $composableBuilder(
      column: $table.remoteId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get code => $composableBuilder(
      column: $table.code, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get firstName => $composableBuilder(
      column: $table.firstName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastName => $composableBuilder(
      column: $table.lastName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get village => $composableBuilder(
      column: $table.village, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get phone => $composableBuilder(
      column: $table.phone, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get sex => $composableBuilder(
      column: $table.sex, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get org => $composableBuilder(
      column: $table.org, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get age => $composableBuilder(
      column: $table.age, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isNew => $composableBuilder(
      column: $table.isNew, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get archived => $composableBuilder(
      column: $table.archived, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnOrderings(column));
}

class $$LocalProducersTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalProducersTable> {
  $$LocalProducersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get remoteId =>
      $composableBuilder(column: $table.remoteId, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get firstName =>
      $composableBuilder(column: $table.firstName, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get lastName =>
      $composableBuilder(column: $table.lastName, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get village =>
      $composableBuilder(column: $table.village, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<String> get sex =>
      $composableBuilder(column: $table.sex, builder: (column) => column);

  GeneratedColumn<String> get org =>
      $composableBuilder(column: $table.org, builder: (column) => column);

  GeneratedColumn<int> get age =>
      $composableBuilder(column: $table.age, builder: (column) => column);

  GeneratedColumn<bool> get isNew =>
      $composableBuilder(column: $table.isNew, builder: (column) => column);

  GeneratedColumn<bool> get archived =>
      $composableBuilder(column: $table.archived, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get tenantId =>
      $composableBuilder(column: $table.tenantId, builder: (column) => column);
}

class $$LocalProducersTableTableManager extends RootTableManager<
    _$AppDatabase,
    $LocalProducersTable,
    LocalProducer,
    $$LocalProducersTableFilterComposer,
    $$LocalProducersTableOrderingComposer,
    $$LocalProducersTableAnnotationComposer,
    $$LocalProducersTableCreateCompanionBuilder,
    $$LocalProducersTableUpdateCompanionBuilder,
    (
      LocalProducer,
      BaseReferences<_$AppDatabase, $LocalProducersTable, LocalProducer>
    ),
    LocalProducer,
    PrefetchHooks Function()> {
  $$LocalProducersTableTableManager(
      _$AppDatabase db, $LocalProducersTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalProducersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalProducersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalProducersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> clientId = const Value.absent(),
            Value<String?> remoteId = const Value.absent(),
            Value<String> code = const Value.absent(),
            Value<String> firstName = const Value.absent(),
            Value<String> lastName = const Value.absent(),
            Value<String> village = const Value.absent(),
            Value<String> phone = const Value.absent(),
            Value<String> sex = const Value.absent(),
            Value<String> org = const Value.absent(),
            Value<int> age = const Value.absent(),
            Value<bool> isNew = const Value.absent(),
            Value<bool> archived = const Value.absent(),
            Value<DateTime> updatedAt = const Value.absent(),
            Value<String> tenantId = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LocalProducersCompanion(
            clientId: clientId,
            remoteId: remoteId,
            code: code,
            firstName: firstName,
            lastName: lastName,
            village: village,
            phone: phone,
            sex: sex,
            org: org,
            age: age,
            isNew: isNew,
            archived: archived,
            updatedAt: updatedAt,
            tenantId: tenantId,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String clientId,
            Value<String?> remoteId = const Value.absent(),
            required String code,
            required String firstName,
            required String lastName,
            Value<String> village = const Value.absent(),
            Value<String> phone = const Value.absent(),
            Value<String> sex = const Value.absent(),
            Value<String> org = const Value.absent(),
            Value<int> age = const Value.absent(),
            Value<bool> isNew = const Value.absent(),
            Value<bool> archived = const Value.absent(),
            required DateTime updatedAt,
            Value<String> tenantId = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LocalProducersCompanion.insert(
            clientId: clientId,
            remoteId: remoteId,
            code: code,
            firstName: firstName,
            lastName: lastName,
            village: village,
            phone: phone,
            sex: sex,
            org: org,
            age: age,
            isNew: isNew,
            archived: archived,
            updatedAt: updatedAt,
            tenantId: tenantId,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$LocalProducersTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $LocalProducersTable,
    LocalProducer,
    $$LocalProducersTableFilterComposer,
    $$LocalProducersTableOrderingComposer,
    $$LocalProducersTableAnnotationComposer,
    $$LocalProducersTableCreateCompanionBuilder,
    $$LocalProducersTableUpdateCompanionBuilder,
    (
      LocalProducer,
      BaseReferences<_$AppDatabase, $LocalProducersTable, LocalProducer>
    ),
    LocalProducer,
    PrefetchHooks Function()>;
typedef $$OutboxEntriesTableCreateCompanionBuilder = OutboxEntriesCompanion
    Function({
  Value<int> id,
  required String clientMutationId,
  required String entity,
  required String operation,
  required String payloadJson,
  Value<String> status,
  Value<String?> lastError,
  required DateTime createdAt,
  required DateTime updatedAt,
  Value<int> attempts,
  Value<DateTime?> nextAttemptAt,
  Value<String> accountId,
});
typedef $$OutboxEntriesTableUpdateCompanionBuilder = OutboxEntriesCompanion
    Function({
  Value<int> id,
  Value<String> clientMutationId,
  Value<String> entity,
  Value<String> operation,
  Value<String> payloadJson,
  Value<String> status,
  Value<String?> lastError,
  Value<DateTime> createdAt,
  Value<DateTime> updatedAt,
  Value<int> attempts,
  Value<DateTime?> nextAttemptAt,
  Value<String> accountId,
});

class $$OutboxEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $OutboxEntriesTable> {
  $$OutboxEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get clientMutationId => $composableBuilder(
      column: $table.clientMutationId,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get entity => $composableBuilder(
      column: $table.entity, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get operation => $composableBuilder(
      column: $table.operation, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get payloadJson =>
      $composableBuilder(
          column: $table.payloadJson,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastError => $composableBuilder(
      column: $table.lastError, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get attempts => $composableBuilder(
      column: $table.attempts, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get nextAttemptAt => $composableBuilder(
      column: $table.nextAttemptAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get accountId => $composableBuilder(
      column: $table.accountId, builder: (column) => ColumnFilters(column));
}

class $$OutboxEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $OutboxEntriesTable> {
  $$OutboxEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get clientMutationId => $composableBuilder(
      column: $table.clientMutationId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get entity => $composableBuilder(
      column: $table.entity, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get operation => $composableBuilder(
      column: $table.operation, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastError => $composableBuilder(
      column: $table.lastError, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get attempts => $composableBuilder(
      column: $table.attempts, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get nextAttemptAt => $composableBuilder(
      column: $table.nextAttemptAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get accountId => $composableBuilder(
      column: $table.accountId, builder: (column) => ColumnOrderings(column));
}

class $$OutboxEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $OutboxEntriesTable> {
  $$OutboxEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get clientMutationId => $composableBuilder(
      column: $table.clientMutationId, builder: (column) => column);

  GeneratedColumn<String> get entity =>
      $composableBuilder(column: $table.entity, builder: (column) => column);

  GeneratedColumn<String> get operation =>
      $composableBuilder(column: $table.operation, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get payloadJson =>
      $composableBuilder(
          column: $table.payloadJson, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<DateTime> get nextAttemptAt => $composableBuilder(
      column: $table.nextAttemptAt, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);
}

class $$OutboxEntriesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $OutboxEntriesTable,
    OutboxEntry,
    $$OutboxEntriesTableFilterComposer,
    $$OutboxEntriesTableOrderingComposer,
    $$OutboxEntriesTableAnnotationComposer,
    $$OutboxEntriesTableCreateCompanionBuilder,
    $$OutboxEntriesTableUpdateCompanionBuilder,
    (
      OutboxEntry,
      BaseReferences<_$AppDatabase, $OutboxEntriesTable, OutboxEntry>
    ),
    OutboxEntry,
    PrefetchHooks Function()> {
  $$OutboxEntriesTableTableManager(_$AppDatabase db, $OutboxEntriesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String> clientMutationId = const Value.absent(),
            Value<String> entity = const Value.absent(),
            Value<String> operation = const Value.absent(),
            Value<String> payloadJson = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<String?> lastError = const Value.absent(),
            Value<DateTime> createdAt = const Value.absent(),
            Value<DateTime> updatedAt = const Value.absent(),
            Value<int> attempts = const Value.absent(),
            Value<DateTime?> nextAttemptAt = const Value.absent(),
            Value<String> accountId = const Value.absent(),
          }) =>
              OutboxEntriesCompanion(
            id: id,
            clientMutationId: clientMutationId,
            entity: entity,
            operation: operation,
            payloadJson: payloadJson,
            status: status,
            lastError: lastError,
            createdAt: createdAt,
            updatedAt: updatedAt,
            attempts: attempts,
            nextAttemptAt: nextAttemptAt,
            accountId: accountId,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required String clientMutationId,
            required String entity,
            required String operation,
            required String payloadJson,
            Value<String> status = const Value.absent(),
            Value<String?> lastError = const Value.absent(),
            required DateTime createdAt,
            required DateTime updatedAt,
            Value<int> attempts = const Value.absent(),
            Value<DateTime?> nextAttemptAt = const Value.absent(),
            Value<String> accountId = const Value.absent(),
          }) =>
              OutboxEntriesCompanion.insert(
            id: id,
            clientMutationId: clientMutationId,
            entity: entity,
            operation: operation,
            payloadJson: payloadJson,
            status: status,
            lastError: lastError,
            createdAt: createdAt,
            updatedAt: updatedAt,
            attempts: attempts,
            nextAttemptAt: nextAttemptAt,
            accountId: accountId,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$OutboxEntriesTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $OutboxEntriesTable,
    OutboxEntry,
    $$OutboxEntriesTableFilterComposer,
    $$OutboxEntriesTableOrderingComposer,
    $$OutboxEntriesTableAnnotationComposer,
    $$OutboxEntriesTableCreateCompanionBuilder,
    $$OutboxEntriesTableUpdateCompanionBuilder,
    (
      OutboxEntry,
      BaseReferences<_$AppDatabase, $OutboxEntriesTable, OutboxEntry>
    ),
    OutboxEntry,
    PrefetchHooks Function()>;
typedef $$LocalCommerceTableCreateCompanionBuilder = LocalCommerceCompanion
    Function({
  Value<int> id,
  required String kind,
  required String label,
  required String producerName,
  Value<String> producerCode,
  Value<double> amount,
  Value<double> qty,
  Value<String> unit,
  Value<String> category,
  required DateTime at,
  Value<String> tenantId,
});
typedef $$LocalCommerceTableUpdateCompanionBuilder = LocalCommerceCompanion
    Function({
  Value<int> id,
  Value<String> kind,
  Value<String> label,
  Value<String> producerName,
  Value<String> producerCode,
  Value<double> amount,
  Value<double> qty,
  Value<String> unit,
  Value<String> category,
  Value<DateTime> at,
  Value<String> tenantId,
});

class $$LocalCommerceTableFilterComposer
    extends Composer<_$AppDatabase, $LocalCommerceTable> {
  $$LocalCommerceTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get label =>
      $composableBuilder(
          column: $table.label,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get producerName =>
      $composableBuilder(
          column: $table.producerName,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get producerCode => $composableBuilder(
      column: $table.producerCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get amount => $composableBuilder(
      column: $table.amount, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get qty => $composableBuilder(
      column: $table.qty, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get unit => $composableBuilder(
      column: $table.unit, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get category => $composableBuilder(
      column: $table.category, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get at => $composableBuilder(
      column: $table.at, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnFilters(column));
}

class $$LocalCommerceTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalCommerceTable> {
  $$LocalCommerceTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get kind => $composableBuilder(
      column: $table.kind, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get label => $composableBuilder(
      column: $table.label, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get producerName => $composableBuilder(
      column: $table.producerName,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get producerCode => $composableBuilder(
      column: $table.producerCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get amount => $composableBuilder(
      column: $table.amount, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get qty => $composableBuilder(
      column: $table.qty, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get unit => $composableBuilder(
      column: $table.unit, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get category => $composableBuilder(
      column: $table.category, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get at => $composableBuilder(
      column: $table.at, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnOrderings(column));
}

class $$LocalCommerceTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalCommerceTable> {
  $$LocalCommerceTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get producerName =>
      $composableBuilder(
          column: $table.producerName, builder: (column) => column);

  GeneratedColumn<String> get producerCode => $composableBuilder(
      column: $table.producerCode, builder: (column) => column);

  GeneratedColumn<double> get amount =>
      $composableBuilder(column: $table.amount, builder: (column) => column);

  GeneratedColumn<double> get qty =>
      $composableBuilder(column: $table.qty, builder: (column) => column);

  GeneratedColumn<String> get unit =>
      $composableBuilder(column: $table.unit, builder: (column) => column);

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<DateTime> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  GeneratedColumn<String> get tenantId =>
      $composableBuilder(column: $table.tenantId, builder: (column) => column);
}

class $$LocalCommerceTableTableManager extends RootTableManager<
    _$AppDatabase,
    $LocalCommerceTable,
    LocalCommerceData,
    $$LocalCommerceTableFilterComposer,
    $$LocalCommerceTableOrderingComposer,
    $$LocalCommerceTableAnnotationComposer,
    $$LocalCommerceTableCreateCompanionBuilder,
    $$LocalCommerceTableUpdateCompanionBuilder,
    (
      LocalCommerceData,
      BaseReferences<_$AppDatabase, $LocalCommerceTable, LocalCommerceData>
    ),
    LocalCommerceData,
    PrefetchHooks Function()> {
  $$LocalCommerceTableTableManager(_$AppDatabase db, $LocalCommerceTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalCommerceTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalCommerceTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalCommerceTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String> kind = const Value.absent(),
            Value<String> label = const Value.absent(),
            Value<String> producerName = const Value.absent(),
            Value<String> producerCode = const Value.absent(),
            Value<double> amount = const Value.absent(),
            Value<double> qty = const Value.absent(),
            Value<String> unit = const Value.absent(),
            Value<String> category = const Value.absent(),
            Value<DateTime> at = const Value.absent(),
            Value<String> tenantId = const Value.absent(),
          }) =>
              LocalCommerceCompanion(
            id: id,
            kind: kind,
            label: label,
            producerName: producerName,
            producerCode: producerCode,
            amount: amount,
            qty: qty,
            unit: unit,
            category: category,
            at: at,
            tenantId: tenantId,
          ),
          createCompanionCallback: ({
            Value<int> id = const Value.absent(),
            required String kind,
            required String label,
            required String producerName,
            Value<String> producerCode = const Value.absent(),
            Value<double> amount = const Value.absent(),
            Value<double> qty = const Value.absent(),
            Value<String> unit = const Value.absent(),
            Value<String> category = const Value.absent(),
            required DateTime at,
            Value<String> tenantId = const Value.absent(),
          }) =>
              LocalCommerceCompanion.insert(
            id: id,
            kind: kind,
            label: label,
            producerName: producerName,
            producerCode: producerCode,
            amount: amount,
            qty: qty,
            unit: unit,
            category: category,
            at: at,
            tenantId: tenantId,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$LocalCommerceTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $LocalCommerceTable,
    LocalCommerceData,
    $$LocalCommerceTableFilterComposer,
    $$LocalCommerceTableOrderingComposer,
    $$LocalCommerceTableAnnotationComposer,
    $$LocalCommerceTableCreateCompanionBuilder,
    $$LocalCommerceTableUpdateCompanionBuilder,
    (
      LocalCommerceData,
      BaseReferences<_$AppDatabase, $LocalCommerceTable, LocalCommerceData>
    ),
    LocalCommerceData,
    PrefetchHooks Function()>;
typedef $$LocalPlotsTableCreateCompanionBuilder = LocalPlotsCompanion Function({
  required String clientId,
  required String ownerClientId,
  Value<String?> ownerRemoteId,
  Value<String?> remoteId,
  required String code,
  Value<double> areaHa,
  Value<double?> lat,
  Value<double?> lng,
  Value<String> contourJson,
  Value<String> status,
  Value<int> statusBg,
  Value<int> statusInk,
  Value<String> crops,
  Value<String?> label,
  Value<String> syncStatus,
  Value<String> tenantId,
  required DateTime updatedAt,
  Value<String> accountId,
  Value<String> origin,
  Value<int> rowid,
});
typedef $$LocalPlotsTableUpdateCompanionBuilder = LocalPlotsCompanion Function({
  Value<String> clientId,
  Value<String> ownerClientId,
  Value<String?> ownerRemoteId,
  Value<String?> remoteId,
  Value<String> code,
  Value<double> areaHa,
  Value<double?> lat,
  Value<double?> lng,
  Value<String> contourJson,
  Value<String> status,
  Value<int> statusBg,
  Value<int> statusInk,
  Value<String> crops,
  Value<String?> label,
  Value<String> syncStatus,
  Value<String> tenantId,
  Value<DateTime> updatedAt,
  Value<String> accountId,
  Value<String> origin,
  Value<int> rowid,
});

class $$LocalPlotsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalPlotsTable> {
  $$LocalPlotsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get clientId => $composableBuilder(
      column: $table.clientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ownerClientId => $composableBuilder(
      column: $table.ownerClientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ownerRemoteId => $composableBuilder(
      column: $table.ownerRemoteId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get remoteId => $composableBuilder(
      column: $table.remoteId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get code => $composableBuilder(
      column: $table.code, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get areaHa => $composableBuilder(
      column: $table.areaHa, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<double?, double, String> get lat =>
      $composableBuilder(
          column: $table.lat,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnWithTypeConverterFilters<double?, double, String> get lng =>
      $composableBuilder(
          column: $table.lng,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnWithTypeConverterFilters<String, String, String> get contourJson =>
      $composableBuilder(
          column: $table.contourJson,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get statusBg => $composableBuilder(
      column: $table.statusBg, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get statusInk => $composableBuilder(
      column: $table.statusInk, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get crops => $composableBuilder(
      column: $table.crops, builder: (column) => ColumnFilters(column));

  ColumnWithTypeConverterFilters<String?, String, String> get label =>
      $composableBuilder(
          column: $table.label,
          builder: (column) => ColumnWithTypeConverterFilters(column));

  ColumnFilters<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get accountId => $composableBuilder(
      column: $table.accountId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get origin => $composableBuilder(
      column: $table.origin, builder: (column) => ColumnFilters(column));
}

class $$LocalPlotsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalPlotsTable> {
  $$LocalPlotsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get clientId => $composableBuilder(
      column: $table.clientId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ownerClientId => $composableBuilder(
      column: $table.ownerClientId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ownerRemoteId => $composableBuilder(
      column: $table.ownerRemoteId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get remoteId => $composableBuilder(
      column: $table.remoteId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get code => $composableBuilder(
      column: $table.code, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get areaHa => $composableBuilder(
      column: $table.areaHa, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lat => $composableBuilder(
      column: $table.lat, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lng => $composableBuilder(
      column: $table.lng, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get contourJson => $composableBuilder(
      column: $table.contourJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get status => $composableBuilder(
      column: $table.status, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get statusBg => $composableBuilder(
      column: $table.statusBg, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get statusInk => $composableBuilder(
      column: $table.statusInk, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get crops => $composableBuilder(
      column: $table.crops, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get label => $composableBuilder(
      column: $table.label, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get accountId => $composableBuilder(
      column: $table.accountId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get origin => $composableBuilder(
      column: $table.origin, builder: (column) => ColumnOrderings(column));
}

class $$LocalPlotsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalPlotsTable> {
  $$LocalPlotsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get ownerClientId => $composableBuilder(
      column: $table.ownerClientId, builder: (column) => column);

  GeneratedColumn<String> get ownerRemoteId => $composableBuilder(
      column: $table.ownerRemoteId, builder: (column) => column);

  GeneratedColumn<String> get remoteId =>
      $composableBuilder(column: $table.remoteId, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<double> get areaHa =>
      $composableBuilder(column: $table.areaHa, builder: (column) => column);

  GeneratedColumnWithTypeConverter<double?, String> get lat =>
      $composableBuilder(column: $table.lat, builder: (column) => column);

  GeneratedColumnWithTypeConverter<double?, String> get lng =>
      $composableBuilder(column: $table.lng, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String, String> get contourJson =>
      $composableBuilder(
          column: $table.contourJson, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get statusBg =>
      $composableBuilder(column: $table.statusBg, builder: (column) => column);

  GeneratedColumn<int> get statusInk =>
      $composableBuilder(column: $table.statusInk, builder: (column) => column);

  GeneratedColumn<String> get crops =>
      $composableBuilder(column: $table.crops, builder: (column) => column);

  GeneratedColumnWithTypeConverter<String?, String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => column);

  GeneratedColumn<String> get tenantId =>
      $composableBuilder(column: $table.tenantId, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get origin =>
      $composableBuilder(column: $table.origin, builder: (column) => column);
}

class $$LocalPlotsTableTableManager extends RootTableManager<
    _$AppDatabase,
    $LocalPlotsTable,
    LocalPlot,
    $$LocalPlotsTableFilterComposer,
    $$LocalPlotsTableOrderingComposer,
    $$LocalPlotsTableAnnotationComposer,
    $$LocalPlotsTableCreateCompanionBuilder,
    $$LocalPlotsTableUpdateCompanionBuilder,
    (LocalPlot, BaseReferences<_$AppDatabase, $LocalPlotsTable, LocalPlot>),
    LocalPlot,
    PrefetchHooks Function()> {
  $$LocalPlotsTableTableManager(_$AppDatabase db, $LocalPlotsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalPlotsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalPlotsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalPlotsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> clientId = const Value.absent(),
            Value<String> ownerClientId = const Value.absent(),
            Value<String?> ownerRemoteId = const Value.absent(),
            Value<String?> remoteId = const Value.absent(),
            Value<String> code = const Value.absent(),
            Value<double> areaHa = const Value.absent(),
            Value<double?> lat = const Value.absent(),
            Value<double?> lng = const Value.absent(),
            Value<String> contourJson = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<int> statusBg = const Value.absent(),
            Value<int> statusInk = const Value.absent(),
            Value<String> crops = const Value.absent(),
            Value<String?> label = const Value.absent(),
            Value<String> syncStatus = const Value.absent(),
            Value<String> tenantId = const Value.absent(),
            Value<DateTime> updatedAt = const Value.absent(),
            Value<String> accountId = const Value.absent(),
            Value<String> origin = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LocalPlotsCompanion(
            clientId: clientId,
            ownerClientId: ownerClientId,
            ownerRemoteId: ownerRemoteId,
            remoteId: remoteId,
            code: code,
            areaHa: areaHa,
            lat: lat,
            lng: lng,
            contourJson: contourJson,
            status: status,
            statusBg: statusBg,
            statusInk: statusInk,
            crops: crops,
            label: label,
            syncStatus: syncStatus,
            tenantId: tenantId,
            updatedAt: updatedAt,
            accountId: accountId,
            origin: origin,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String clientId,
            required String ownerClientId,
            Value<String?> ownerRemoteId = const Value.absent(),
            Value<String?> remoteId = const Value.absent(),
            required String code,
            Value<double> areaHa = const Value.absent(),
            Value<double?> lat = const Value.absent(),
            Value<double?> lng = const Value.absent(),
            Value<String> contourJson = const Value.absent(),
            Value<String> status = const Value.absent(),
            Value<int> statusBg = const Value.absent(),
            Value<int> statusInk = const Value.absent(),
            Value<String> crops = const Value.absent(),
            Value<String?> label = const Value.absent(),
            Value<String> syncStatus = const Value.absent(),
            Value<String> tenantId = const Value.absent(),
            required DateTime updatedAt,
            Value<String> accountId = const Value.absent(),
            Value<String> origin = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LocalPlotsCompanion.insert(
            clientId: clientId,
            ownerClientId: ownerClientId,
            ownerRemoteId: ownerRemoteId,
            remoteId: remoteId,
            code: code,
            areaHa: areaHa,
            lat: lat,
            lng: lng,
            contourJson: contourJson,
            status: status,
            statusBg: statusBg,
            statusInk: statusInk,
            crops: crops,
            label: label,
            syncStatus: syncStatus,
            tenantId: tenantId,
            updatedAt: updatedAt,
            accountId: accountId,
            origin: origin,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$LocalPlotsTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $LocalPlotsTable,
    LocalPlot,
    $$LocalPlotsTableFilterComposer,
    $$LocalPlotsTableOrderingComposer,
    $$LocalPlotsTableAnnotationComposer,
    $$LocalPlotsTableCreateCompanionBuilder,
    $$LocalPlotsTableUpdateCompanionBuilder,
    (LocalPlot, BaseReferences<_$AppDatabase, $LocalPlotsTable, LocalPlot>),
    LocalPlot,
    PrefetchHooks Function()>;
typedef $$LocalCropPlansTableCreateCompanionBuilder = LocalCropPlansCompanion
    Function({
  required String plotCode,
  required int season,
  Value<String> cropsJson,
  Value<String> ownerClientId,
  Value<String> syncStatus,
  Value<String> tenantId,
  required DateTime updatedAt,
  Value<String> accountId,
  Value<int> rowid,
});
typedef $$LocalCropPlansTableUpdateCompanionBuilder = LocalCropPlansCompanion
    Function({
  Value<String> plotCode,
  Value<int> season,
  Value<String> cropsJson,
  Value<String> ownerClientId,
  Value<String> syncStatus,
  Value<String> tenantId,
  Value<DateTime> updatedAt,
  Value<String> accountId,
  Value<int> rowid,
});

class $$LocalCropPlansTableFilterComposer
    extends Composer<_$AppDatabase, $LocalCropPlansTable> {
  $$LocalCropPlansTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get plotCode => $composableBuilder(
      column: $table.plotCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get season => $composableBuilder(
      column: $table.season, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get cropsJson => $composableBuilder(
      column: $table.cropsJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get ownerClientId => $composableBuilder(
      column: $table.ownerClientId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get accountId => $composableBuilder(
      column: $table.accountId, builder: (column) => ColumnFilters(column));
}

class $$LocalCropPlansTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalCropPlansTable> {
  $$LocalCropPlansTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get plotCode => $composableBuilder(
      column: $table.plotCode, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get season => $composableBuilder(
      column: $table.season, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get cropsJson => $composableBuilder(
      column: $table.cropsJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get ownerClientId => $composableBuilder(
      column: $table.ownerClientId,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get tenantId => $composableBuilder(
      column: $table.tenantId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
      column: $table.updatedAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get accountId => $composableBuilder(
      column: $table.accountId, builder: (column) => ColumnOrderings(column));
}

class $$LocalCropPlansTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalCropPlansTable> {
  $$LocalCropPlansTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get plotCode =>
      $composableBuilder(column: $table.plotCode, builder: (column) => column);

  GeneratedColumn<int> get season =>
      $composableBuilder(column: $table.season, builder: (column) => column);

  GeneratedColumn<String> get cropsJson =>
      $composableBuilder(column: $table.cropsJson, builder: (column) => column);

  GeneratedColumn<String> get ownerClientId => $composableBuilder(
      column: $table.ownerClientId, builder: (column) => column);

  GeneratedColumn<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => column);

  GeneratedColumn<String> get tenantId =>
      $composableBuilder(column: $table.tenantId, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);
}

class $$LocalCropPlansTableTableManager extends RootTableManager<
    _$AppDatabase,
    $LocalCropPlansTable,
    LocalCropPlan,
    $$LocalCropPlansTableFilterComposer,
    $$LocalCropPlansTableOrderingComposer,
    $$LocalCropPlansTableAnnotationComposer,
    $$LocalCropPlansTableCreateCompanionBuilder,
    $$LocalCropPlansTableUpdateCompanionBuilder,
    (
      LocalCropPlan,
      BaseReferences<_$AppDatabase, $LocalCropPlansTable, LocalCropPlan>
    ),
    LocalCropPlan,
    PrefetchHooks Function()> {
  $$LocalCropPlansTableTableManager(
      _$AppDatabase db, $LocalCropPlansTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalCropPlansTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalCropPlansTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalCropPlansTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> plotCode = const Value.absent(),
            Value<int> season = const Value.absent(),
            Value<String> cropsJson = const Value.absent(),
            Value<String> ownerClientId = const Value.absent(),
            Value<String> syncStatus = const Value.absent(),
            Value<String> tenantId = const Value.absent(),
            Value<DateTime> updatedAt = const Value.absent(),
            Value<String> accountId = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LocalCropPlansCompanion(
            plotCode: plotCode,
            season: season,
            cropsJson: cropsJson,
            ownerClientId: ownerClientId,
            syncStatus: syncStatus,
            tenantId: tenantId,
            updatedAt: updatedAt,
            accountId: accountId,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String plotCode,
            required int season,
            Value<String> cropsJson = const Value.absent(),
            Value<String> ownerClientId = const Value.absent(),
            Value<String> syncStatus = const Value.absent(),
            Value<String> tenantId = const Value.absent(),
            required DateTime updatedAt,
            Value<String> accountId = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              LocalCropPlansCompanion.insert(
            plotCode: plotCode,
            season: season,
            cropsJson: cropsJson,
            ownerClientId: ownerClientId,
            syncStatus: syncStatus,
            tenantId: tenantId,
            updatedAt: updatedAt,
            accountId: accountId,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$LocalCropPlansTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $LocalCropPlansTable,
    LocalCropPlan,
    $$LocalCropPlansTableFilterComposer,
    $$LocalCropPlansTableOrderingComposer,
    $$LocalCropPlansTableAnnotationComposer,
    $$LocalCropPlansTableCreateCompanionBuilder,
    $$LocalCropPlansTableUpdateCompanionBuilder,
    (
      LocalCropPlan,
      BaseReferences<_$AppDatabase, $LocalCropPlansTable, LocalCropPlan>
    ),
    LocalCropPlan,
    PrefetchHooks Function()>;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LocalProducersTableTableManager get localProducers =>
      $$LocalProducersTableTableManager(_db, _db.localProducers);
  $$OutboxEntriesTableTableManager get outboxEntries =>
      $$OutboxEntriesTableTableManager(_db, _db.outboxEntries);
  $$LocalCommerceTableTableManager get localCommerce =>
      $$LocalCommerceTableTableManager(_db, _db.localCommerce);
  $$LocalPlotsTableTableManager get localPlots =>
      $$LocalPlotsTableTableManager(_db, _db.localPlots);
  $$LocalCropPlansTableTableManager get localCropPlans =>
      $$LocalCropPlansTableTableManager(_db, _db.localCropPlans);
}
