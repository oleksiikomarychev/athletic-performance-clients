// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'exercise_definition.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

T _$identity<T>(T value) => value;

final _privateConstructorUsedError = UnsupportedError(
  'It seems like you constructed your class using `MyClass._()`. This constructor is only meant to be used by freezed and you are not supposed to need it nor use it.\nPlease check the documentation here for more information: https://github.com/rrousselGit/freezed#adding-getters-and-methods-to-our-models',
);

ExerciseDefinition _$ExerciseDefinitionFromJson(Map<String, dynamic> json) {
  return _ExerciseDefinition.fromJson(json);
}

/// @nodoc
mixin _$ExerciseDefinition {
  int? get id => throw _privateConstructorUsedError;
  String get name => throw _privateConstructorUsedError;
  @JsonKey(name: 'muscle_group')
  String? get muscleGroup => throw _privateConstructorUsedError;
  String? get equipment => throw _privateConstructorUsedError;
  @JsonKey(name: 'target_muscles')
  List<String>? get targetMuscles => throw _privateConstructorUsedError;
  @JsonKey(name: 'synergist_muscles')
  List<String>? get synergistMuscles => throw _privateConstructorUsedError;
  @JsonKey(name: 'movement_type')
  String? get movementType => throw _privateConstructorUsedError;
  @JsonKey(name: 'region')
  String? get region => throw _privateConstructorUsedError;
  @JsonKey(name: 'root_exercise_id')
  int? get rootExerciseId => throw _privateConstructorUsedError;
  @JsonKey(name: 'image_url')
  String? get imageUrl => throw _privateConstructorUsedError;
  @JsonKey(name: 'gif_url')
  String? get gifUrl => throw _privateConstructorUsedError;
  double? get oneRepMax => throw _privateConstructorUsedError;
  @JsonKey(name: 'name_i18n')
  Map<String, String>? get nameI18n => throw _privateConstructorUsedError;
  List<String>? get aliases => throw _privateConstructorUsedError;
  @JsonKey(name: 'equipment_detail')
  String? get equipmentDetail => throw _privateConstructorUsedError;
  @JsonKey(name: 'catalog_tier')
  String? get catalogTier => throw _privateConstructorUsedError;
  String? get attribution => throw _privateConstructorUsedError;
  Map<String, String>? get instructions => throw _privateConstructorUsedError;
  @JsonKey(name: 'instruction_steps')
  Map<String, List<String>>? get instructionSteps =>
      throw _privateConstructorUsedError;
  @JsonKey(name: 'external_source')
  String? get externalSource => throw _privateConstructorUsedError;
  @JsonKey(name: 'external_id')
  String? get externalId => throw _privateConstructorUsedError;
  @JsonKey(name: 'media_id')
  String? get mediaId => throw _privateConstructorUsedError;

  /// Serializes this ExerciseDefinition to a JSON map.
  Map<String, dynamic> toJson() => throw _privateConstructorUsedError;

  /// Create a copy of ExerciseDefinition
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $ExerciseDefinitionCopyWith<ExerciseDefinition> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $ExerciseDefinitionCopyWith<$Res> {
  factory $ExerciseDefinitionCopyWith(
    ExerciseDefinition value,
    $Res Function(ExerciseDefinition) then,
  ) = _$ExerciseDefinitionCopyWithImpl<$Res, ExerciseDefinition>;
  @useResult
  $Res call({
    int? id,
    String name,
    @JsonKey(name: 'muscle_group') String? muscleGroup,
    String? equipment,
    @JsonKey(name: 'target_muscles') List<String>? targetMuscles,
    @JsonKey(name: 'synergist_muscles') List<String>? synergistMuscles,
    @JsonKey(name: 'movement_type') String? movementType,
    @JsonKey(name: 'region') String? region,
    @JsonKey(name: 'root_exercise_id') int? rootExerciseId,
    @JsonKey(name: 'image_url') String? imageUrl,
    @JsonKey(name: 'gif_url') String? gifUrl,
    double? oneRepMax,
    @JsonKey(name: 'name_i18n') Map<String, String>? nameI18n,
    List<String>? aliases,
    @JsonKey(name: 'equipment_detail') String? equipmentDetail,
    @JsonKey(name: 'catalog_tier') String? catalogTier,
    String? attribution,
    Map<String, String>? instructions,
    @JsonKey(name: 'instruction_steps')
    Map<String, List<String>>? instructionSteps,
    @JsonKey(name: 'external_source') String? externalSource,
    @JsonKey(name: 'external_id') String? externalId,
    @JsonKey(name: 'media_id') String? mediaId,
  });
}

/// @nodoc
class _$ExerciseDefinitionCopyWithImpl<$Res, $Val extends ExerciseDefinition>
    implements $ExerciseDefinitionCopyWith<$Res> {
  _$ExerciseDefinitionCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of ExerciseDefinition
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = freezed,
    Object? name = null,
    Object? muscleGroup = freezed,
    Object? equipment = freezed,
    Object? targetMuscles = freezed,
    Object? synergistMuscles = freezed,
    Object? movementType = freezed,
    Object? region = freezed,
    Object? rootExerciseId = freezed,
    Object? imageUrl = freezed,
    Object? gifUrl = freezed,
    Object? oneRepMax = freezed,
    Object? nameI18n = freezed,
    Object? aliases = freezed,
    Object? equipmentDetail = freezed,
    Object? catalogTier = freezed,
    Object? attribution = freezed,
    Object? instructions = freezed,
    Object? instructionSteps = freezed,
    Object? externalSource = freezed,
    Object? externalId = freezed,
    Object? mediaId = freezed,
  }) {
    return _then(
      _value.copyWith(
            id: freezed == id
                ? _value.id
                : id // ignore: cast_nullable_to_non_nullable
                      as int?,
            name: null == name
                ? _value.name
                : name // ignore: cast_nullable_to_non_nullable
                      as String,
            muscleGroup: freezed == muscleGroup
                ? _value.muscleGroup
                : muscleGroup // ignore: cast_nullable_to_non_nullable
                      as String?,
            equipment: freezed == equipment
                ? _value.equipment
                : equipment // ignore: cast_nullable_to_non_nullable
                      as String?,
            targetMuscles: freezed == targetMuscles
                ? _value.targetMuscles
                : targetMuscles // ignore: cast_nullable_to_non_nullable
                      as List<String>?,
            synergistMuscles: freezed == synergistMuscles
                ? _value.synergistMuscles
                : synergistMuscles // ignore: cast_nullable_to_non_nullable
                      as List<String>?,
            movementType: freezed == movementType
                ? _value.movementType
                : movementType // ignore: cast_nullable_to_non_nullable
                      as String?,
            region: freezed == region
                ? _value.region
                : region // ignore: cast_nullable_to_non_nullable
                      as String?,
            rootExerciseId: freezed == rootExerciseId
                ? _value.rootExerciseId
                : rootExerciseId // ignore: cast_nullable_to_non_nullable
                      as int?,
            imageUrl: freezed == imageUrl
                ? _value.imageUrl
                : imageUrl // ignore: cast_nullable_to_non_nullable
                      as String?,
            gifUrl: freezed == gifUrl
                ? _value.gifUrl
                : gifUrl // ignore: cast_nullable_to_non_nullable
                      as String?,
            oneRepMax: freezed == oneRepMax
                ? _value.oneRepMax
                : oneRepMax // ignore: cast_nullable_to_non_nullable
                      as double?,
            nameI18n: freezed == nameI18n
                ? _value.nameI18n
                : nameI18n // ignore: cast_nullable_to_non_nullable
                      as Map<String, String>?,
            aliases: freezed == aliases
                ? _value.aliases
                : aliases // ignore: cast_nullable_to_non_nullable
                      as List<String>?,
            equipmentDetail: freezed == equipmentDetail
                ? _value.equipmentDetail
                : equipmentDetail // ignore: cast_nullable_to_non_nullable
                      as String?,
            catalogTier: freezed == catalogTier
                ? _value.catalogTier
                : catalogTier // ignore: cast_nullable_to_non_nullable
                      as String?,
            attribution: freezed == attribution
                ? _value.attribution
                : attribution // ignore: cast_nullable_to_non_nullable
                      as String?,
            instructions: freezed == instructions
                ? _value.instructions
                : instructions // ignore: cast_nullable_to_non_nullable
                      as Map<String, String>?,
            instructionSteps: freezed == instructionSteps
                ? _value.instructionSteps
                : instructionSteps // ignore: cast_nullable_to_non_nullable
                      as Map<String, List<String>>?,
            externalSource: freezed == externalSource
                ? _value.externalSource
                : externalSource // ignore: cast_nullable_to_non_nullable
                      as String?,
            externalId: freezed == externalId
                ? _value.externalId
                : externalId // ignore: cast_nullable_to_non_nullable
                      as String?,
            mediaId: freezed == mediaId
                ? _value.mediaId
                : mediaId // ignore: cast_nullable_to_non_nullable
                      as String?,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$ExerciseDefinitionImplCopyWith<$Res>
    implements $ExerciseDefinitionCopyWith<$Res> {
  factory _$$ExerciseDefinitionImplCopyWith(
    _$ExerciseDefinitionImpl value,
    $Res Function(_$ExerciseDefinitionImpl) then,
  ) = __$$ExerciseDefinitionImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    int? id,
    String name,
    @JsonKey(name: 'muscle_group') String? muscleGroup,
    String? equipment,
    @JsonKey(name: 'target_muscles') List<String>? targetMuscles,
    @JsonKey(name: 'synergist_muscles') List<String>? synergistMuscles,
    @JsonKey(name: 'movement_type') String? movementType,
    @JsonKey(name: 'region') String? region,
    @JsonKey(name: 'root_exercise_id') int? rootExerciseId,
    @JsonKey(name: 'image_url') String? imageUrl,
    @JsonKey(name: 'gif_url') String? gifUrl,
    double? oneRepMax,
    @JsonKey(name: 'name_i18n') Map<String, String>? nameI18n,
    List<String>? aliases,
    @JsonKey(name: 'equipment_detail') String? equipmentDetail,
    @JsonKey(name: 'catalog_tier') String? catalogTier,
    String? attribution,
    Map<String, String>? instructions,
    @JsonKey(name: 'instruction_steps')
    Map<String, List<String>>? instructionSteps,
    @JsonKey(name: 'external_source') String? externalSource,
    @JsonKey(name: 'external_id') String? externalId,
    @JsonKey(name: 'media_id') String? mediaId,
  });
}

/// @nodoc
class __$$ExerciseDefinitionImplCopyWithImpl<$Res>
    extends _$ExerciseDefinitionCopyWithImpl<$Res, _$ExerciseDefinitionImpl>
    implements _$$ExerciseDefinitionImplCopyWith<$Res> {
  __$$ExerciseDefinitionImplCopyWithImpl(
    _$ExerciseDefinitionImpl _value,
    $Res Function(_$ExerciseDefinitionImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of ExerciseDefinition
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = freezed,
    Object? name = null,
    Object? muscleGroup = freezed,
    Object? equipment = freezed,
    Object? targetMuscles = freezed,
    Object? synergistMuscles = freezed,
    Object? movementType = freezed,
    Object? region = freezed,
    Object? rootExerciseId = freezed,
    Object? imageUrl = freezed,
    Object? gifUrl = freezed,
    Object? oneRepMax = freezed,
    Object? nameI18n = freezed,
    Object? aliases = freezed,
    Object? equipmentDetail = freezed,
    Object? catalogTier = freezed,
    Object? attribution = freezed,
    Object? instructions = freezed,
    Object? instructionSteps = freezed,
    Object? externalSource = freezed,
    Object? externalId = freezed,
    Object? mediaId = freezed,
  }) {
    return _then(
      _$ExerciseDefinitionImpl(
        id: freezed == id
            ? _value.id
            : id // ignore: cast_nullable_to_non_nullable
                  as int?,
        name: null == name
            ? _value.name
            : name // ignore: cast_nullable_to_non_nullable
                  as String,
        muscleGroup: freezed == muscleGroup
            ? _value.muscleGroup
            : muscleGroup // ignore: cast_nullable_to_non_nullable
                  as String?,
        equipment: freezed == equipment
            ? _value.equipment
            : equipment // ignore: cast_nullable_to_non_nullable
                  as String?,
        targetMuscles: freezed == targetMuscles
            ? _value._targetMuscles
            : targetMuscles // ignore: cast_nullable_to_non_nullable
                  as List<String>?,
        synergistMuscles: freezed == synergistMuscles
            ? _value._synergistMuscles
            : synergistMuscles // ignore: cast_nullable_to_non_nullable
                  as List<String>?,
        movementType: freezed == movementType
            ? _value.movementType
            : movementType // ignore: cast_nullable_to_non_nullable
                  as String?,
        region: freezed == region
            ? _value.region
            : region // ignore: cast_nullable_to_non_nullable
                  as String?,
        rootExerciseId: freezed == rootExerciseId
            ? _value.rootExerciseId
            : rootExerciseId // ignore: cast_nullable_to_non_nullable
                  as int?,
        imageUrl: freezed == imageUrl
            ? _value.imageUrl
            : imageUrl // ignore: cast_nullable_to_non_nullable
                  as String?,
        gifUrl: freezed == gifUrl
            ? _value.gifUrl
            : gifUrl // ignore: cast_nullable_to_non_nullable
                  as String?,
        oneRepMax: freezed == oneRepMax
            ? _value.oneRepMax
            : oneRepMax // ignore: cast_nullable_to_non_nullable
                  as double?,
        nameI18n: freezed == nameI18n
            ? _value._nameI18n
            : nameI18n // ignore: cast_nullable_to_non_nullable
                  as Map<String, String>?,
        aliases: freezed == aliases
            ? _value._aliases
            : aliases // ignore: cast_nullable_to_non_nullable
                  as List<String>?,
        equipmentDetail: freezed == equipmentDetail
            ? _value.equipmentDetail
            : equipmentDetail // ignore: cast_nullable_to_non_nullable
                  as String?,
        catalogTier: freezed == catalogTier
            ? _value.catalogTier
            : catalogTier // ignore: cast_nullable_to_non_nullable
                  as String?,
        attribution: freezed == attribution
            ? _value.attribution
            : attribution // ignore: cast_nullable_to_non_nullable
                  as String?,
        instructions: freezed == instructions
            ? _value._instructions
            : instructions // ignore: cast_nullable_to_non_nullable
                  as Map<String, String>?,
        instructionSteps: freezed == instructionSteps
            ? _value._instructionSteps
            : instructionSteps // ignore: cast_nullable_to_non_nullable
                  as Map<String, List<String>>?,
        externalSource: freezed == externalSource
            ? _value.externalSource
            : externalSource // ignore: cast_nullable_to_non_nullable
                  as String?,
        externalId: freezed == externalId
            ? _value.externalId
            : externalId // ignore: cast_nullable_to_non_nullable
                  as String?,
        mediaId: freezed == mediaId
            ? _value.mediaId
            : mediaId // ignore: cast_nullable_to_non_nullable
                  as String?,
      ),
    );
  }
}

/// @nodoc
@JsonSerializable()
class _$ExerciseDefinitionImpl extends _ExerciseDefinition {
  const _$ExerciseDefinitionImpl({
    this.id,
    required this.name,
    @JsonKey(name: 'muscle_group') this.muscleGroup,
    this.equipment,
    @JsonKey(name: 'target_muscles') final List<String>? targetMuscles,
    @JsonKey(name: 'synergist_muscles') final List<String>? synergistMuscles,
    @JsonKey(name: 'movement_type') this.movementType,
    @JsonKey(name: 'region') this.region,
    @JsonKey(name: 'root_exercise_id') this.rootExerciseId,
    @JsonKey(name: 'image_url') this.imageUrl,
    @JsonKey(name: 'gif_url') this.gifUrl,
    this.oneRepMax,
    @JsonKey(name: 'name_i18n') final Map<String, String>? nameI18n,
    final List<String>? aliases,
    @JsonKey(name: 'equipment_detail') this.equipmentDetail,
    @JsonKey(name: 'catalog_tier') this.catalogTier,
    this.attribution,
    final Map<String, String>? instructions,
    @JsonKey(name: 'instruction_steps')
    final Map<String, List<String>>? instructionSteps,
    @JsonKey(name: 'external_source') this.externalSource,
    @JsonKey(name: 'external_id') this.externalId,
    @JsonKey(name: 'media_id') this.mediaId,
  }) : _targetMuscles = targetMuscles,
       _synergistMuscles = synergistMuscles,
       _nameI18n = nameI18n,
       _aliases = aliases,
       _instructions = instructions,
       _instructionSteps = instructionSteps,
       super._();

  factory _$ExerciseDefinitionImpl.fromJson(Map<String, dynamic> json) =>
      _$$ExerciseDefinitionImplFromJson(json);

  @override
  final int? id;
  @override
  final String name;
  @override
  @JsonKey(name: 'muscle_group')
  final String? muscleGroup;
  @override
  final String? equipment;
  final List<String>? _targetMuscles;
  @override
  @JsonKey(name: 'target_muscles')
  List<String>? get targetMuscles {
    final value = _targetMuscles;
    if (value == null) return null;
    if (_targetMuscles is EqualUnmodifiableListView) return _targetMuscles;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(value);
  }

  final List<String>? _synergistMuscles;
  @override
  @JsonKey(name: 'synergist_muscles')
  List<String>? get synergistMuscles {
    final value = _synergistMuscles;
    if (value == null) return null;
    if (_synergistMuscles is EqualUnmodifiableListView)
      return _synergistMuscles;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(value);
  }

  @override
  @JsonKey(name: 'movement_type')
  final String? movementType;
  @override
  @JsonKey(name: 'region')
  final String? region;
  @override
  @JsonKey(name: 'root_exercise_id')
  final int? rootExerciseId;
  @override
  @JsonKey(name: 'image_url')
  final String? imageUrl;
  @override
  @JsonKey(name: 'gif_url')
  final String? gifUrl;
  @override
  final double? oneRepMax;
  final Map<String, String>? _nameI18n;
  @override
  @JsonKey(name: 'name_i18n')
  Map<String, String>? get nameI18n {
    final value = _nameI18n;
    if (value == null) return null;
    if (_nameI18n is EqualUnmodifiableMapView) return _nameI18n;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableMapView(value);
  }

  final List<String>? _aliases;
  @override
  List<String>? get aliases {
    final value = _aliases;
    if (value == null) return null;
    if (_aliases is EqualUnmodifiableListView) return _aliases;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(value);
  }

  @override
  @JsonKey(name: 'equipment_detail')
  final String? equipmentDetail;
  @override
  @JsonKey(name: 'catalog_tier')
  final String? catalogTier;
  @override
  final String? attribution;
  final Map<String, String>? _instructions;
  @override
  Map<String, String>? get instructions {
    final value = _instructions;
    if (value == null) return null;
    if (_instructions is EqualUnmodifiableMapView) return _instructions;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableMapView(value);
  }

  final Map<String, List<String>>? _instructionSteps;
  @override
  @JsonKey(name: 'instruction_steps')
  Map<String, List<String>>? get instructionSteps {
    final value = _instructionSteps;
    if (value == null) return null;
    if (_instructionSteps is EqualUnmodifiableMapView) return _instructionSteps;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableMapView(value);
  }

  @override
  @JsonKey(name: 'external_source')
  final String? externalSource;
  @override
  @JsonKey(name: 'external_id')
  final String? externalId;
  @override
  @JsonKey(name: 'media_id')
  final String? mediaId;

  @override
  String toString() {
    return 'ExerciseDefinition(id: $id, name: $name, muscleGroup: $muscleGroup, equipment: $equipment, targetMuscles: $targetMuscles, synergistMuscles: $synergistMuscles, movementType: $movementType, region: $region, rootExerciseId: $rootExerciseId, imageUrl: $imageUrl, gifUrl: $gifUrl, oneRepMax: $oneRepMax, nameI18n: $nameI18n, aliases: $aliases, equipmentDetail: $equipmentDetail, catalogTier: $catalogTier, attribution: $attribution, instructions: $instructions, instructionSteps: $instructionSteps, externalSource: $externalSource, externalId: $externalId, mediaId: $mediaId)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$ExerciseDefinitionImpl &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.muscleGroup, muscleGroup) ||
                other.muscleGroup == muscleGroup) &&
            (identical(other.equipment, equipment) ||
                other.equipment == equipment) &&
            const DeepCollectionEquality().equals(
              other._targetMuscles,
              _targetMuscles,
            ) &&
            const DeepCollectionEquality().equals(
              other._synergistMuscles,
              _synergistMuscles,
            ) &&
            (identical(other.movementType, movementType) ||
                other.movementType == movementType) &&
            (identical(other.region, region) || other.region == region) &&
            (identical(other.rootExerciseId, rootExerciseId) ||
                other.rootExerciseId == rootExerciseId) &&
            (identical(other.imageUrl, imageUrl) ||
                other.imageUrl == imageUrl) &&
            (identical(other.gifUrl, gifUrl) || other.gifUrl == gifUrl) &&
            (identical(other.oneRepMax, oneRepMax) ||
                other.oneRepMax == oneRepMax) &&
            const DeepCollectionEquality().equals(other._nameI18n, _nameI18n) &&
            const DeepCollectionEquality().equals(other._aliases, _aliases) &&
            (identical(other.equipmentDetail, equipmentDetail) ||
                other.equipmentDetail == equipmentDetail) &&
            (identical(other.catalogTier, catalogTier) ||
                other.catalogTier == catalogTier) &&
            (identical(other.attribution, attribution) ||
                other.attribution == attribution) &&
            const DeepCollectionEquality().equals(
              other._instructions,
              _instructions,
            ) &&
            const DeepCollectionEquality().equals(
              other._instructionSteps,
              _instructionSteps,
            ) &&
            (identical(other.externalSource, externalSource) ||
                other.externalSource == externalSource) &&
            (identical(other.externalId, externalId) ||
                other.externalId == externalId) &&
            (identical(other.mediaId, mediaId) || other.mediaId == mediaId));
  }

  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  int get hashCode => Object.hashAll([
    runtimeType,
    id,
    name,
    muscleGroup,
    equipment,
    const DeepCollectionEquality().hash(_targetMuscles),
    const DeepCollectionEquality().hash(_synergistMuscles),
    movementType,
    region,
    rootExerciseId,
    imageUrl,
    gifUrl,
    oneRepMax,
    const DeepCollectionEquality().hash(_nameI18n),
    const DeepCollectionEquality().hash(_aliases),
    equipmentDetail,
    catalogTier,
    attribution,
    const DeepCollectionEquality().hash(_instructions),
    const DeepCollectionEquality().hash(_instructionSteps),
    externalSource,
    externalId,
    mediaId,
  ]);

  /// Create a copy of ExerciseDefinition
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$ExerciseDefinitionImplCopyWith<_$ExerciseDefinitionImpl> get copyWith =>
      __$$ExerciseDefinitionImplCopyWithImpl<_$ExerciseDefinitionImpl>(
        this,
        _$identity,
      );

  @override
  Map<String, dynamic> toJson() {
    return _$$ExerciseDefinitionImplToJson(this);
  }
}

abstract class _ExerciseDefinition extends ExerciseDefinition {
  const factory _ExerciseDefinition({
    final int? id,
    required final String name,
    @JsonKey(name: 'muscle_group') final String? muscleGroup,
    final String? equipment,
    @JsonKey(name: 'target_muscles') final List<String>? targetMuscles,
    @JsonKey(name: 'synergist_muscles') final List<String>? synergistMuscles,
    @JsonKey(name: 'movement_type') final String? movementType,
    @JsonKey(name: 'region') final String? region,
    @JsonKey(name: 'root_exercise_id') final int? rootExerciseId,
    @JsonKey(name: 'image_url') final String? imageUrl,
    @JsonKey(name: 'gif_url') final String? gifUrl,
    final double? oneRepMax,
    @JsonKey(name: 'name_i18n') final Map<String, String>? nameI18n,
    final List<String>? aliases,
    @JsonKey(name: 'equipment_detail') final String? equipmentDetail,
    @JsonKey(name: 'catalog_tier') final String? catalogTier,
    final String? attribution,
    final Map<String, String>? instructions,
    @JsonKey(name: 'instruction_steps')
    final Map<String, List<String>>? instructionSteps,
    @JsonKey(name: 'external_source') final String? externalSource,
    @JsonKey(name: 'external_id') final String? externalId,
    @JsonKey(name: 'media_id') final String? mediaId,
  }) = _$ExerciseDefinitionImpl;
  const _ExerciseDefinition._() : super._();

  factory _ExerciseDefinition.fromJson(Map<String, dynamic> json) =
      _$ExerciseDefinitionImpl.fromJson;

  @override
  int? get id;
  @override
  String get name;
  @override
  @JsonKey(name: 'muscle_group')
  String? get muscleGroup;
  @override
  String? get equipment;
  @override
  @JsonKey(name: 'target_muscles')
  List<String>? get targetMuscles;
  @override
  @JsonKey(name: 'synergist_muscles')
  List<String>? get synergistMuscles;
  @override
  @JsonKey(name: 'movement_type')
  String? get movementType;
  @override
  @JsonKey(name: 'region')
  String? get region;
  @override
  @JsonKey(name: 'root_exercise_id')
  int? get rootExerciseId;
  @override
  @JsonKey(name: 'image_url')
  String? get imageUrl;
  @override
  @JsonKey(name: 'gif_url')
  String? get gifUrl;
  @override
  double? get oneRepMax;
  @override
  @JsonKey(name: 'name_i18n')
  Map<String, String>? get nameI18n;
  @override
  List<String>? get aliases;
  @override
  @JsonKey(name: 'equipment_detail')
  String? get equipmentDetail;
  @override
  @JsonKey(name: 'catalog_tier')
  String? get catalogTier;
  @override
  String? get attribution;
  @override
  Map<String, String>? get instructions;
  @override
  @JsonKey(name: 'instruction_steps')
  Map<String, List<String>>? get instructionSteps;
  @override
  @JsonKey(name: 'external_source')
  String? get externalSource;
  @override
  @JsonKey(name: 'external_id')
  String? get externalId;
  @override
  @JsonKey(name: 'media_id')
  String? get mediaId;

  /// Create a copy of ExerciseDefinition
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$ExerciseDefinitionImplCopyWith<_$ExerciseDefinitionImpl> get copyWith =>
      throw _privateConstructorUsedError;
}
