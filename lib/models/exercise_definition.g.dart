// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'exercise_definition.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_$ExerciseDefinitionImpl _$$ExerciseDefinitionImplFromJson(
  Map<String, dynamic> json,
) => _$ExerciseDefinitionImpl(
  id: (json['id'] as num?)?.toInt(),
  name: json['name'] as String,
  muscleGroup: json['muscle_group'] as String?,
  equipment: json['equipment'] as String?,
  targetMuscles: (json['target_muscles'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  synergistMuscles: (json['synergist_muscles'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  movementType: json['movement_type'] as String?,
  region: json['region'] as String?,
  rootExerciseId: (json['root_exercise_id'] as num?)?.toInt(),
  imageUrl: json['image_url'] as String?,
  gifUrl: json['gif_url'] as String?,
  oneRepMax: (json['oneRepMax'] as num?)?.toDouble(),
  nameI18n: (json['name_i18n'] as Map<String, dynamic>?)?.map(
    (k, e) => MapEntry(k, e as String),
  ),
  aliases: (json['aliases'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  equipmentDetail: json['equipment_detail'] as String?,
  catalogTier: json['catalog_tier'] as String?,
  attribution: json['attribution'] as String?,
  instructions: (json['instructions'] as Map<String, dynamic>?)?.map(
    (k, e) => MapEntry(k, e as String),
  ),
  instructionSteps: (json['instruction_steps'] as Map<String, dynamic>?)?.map(
    (k, e) =>
        MapEntry(k, (e as List<dynamic>).map((e) => e as String).toList()),
  ),
  externalSource: json['external_source'] as String?,
  externalId: json['external_id'] as String?,
  mediaId: json['media_id'] as String?,
);

Map<String, dynamic> _$$ExerciseDefinitionImplToJson(
  _$ExerciseDefinitionImpl instance,
) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'muscle_group': instance.muscleGroup,
  'equipment': instance.equipment,
  'target_muscles': instance.targetMuscles,
  'synergist_muscles': instance.synergistMuscles,
  'movement_type': instance.movementType,
  'region': instance.region,
  'root_exercise_id': instance.rootExerciseId,
  'image_url': instance.imageUrl,
  'gif_url': instance.gifUrl,
  'oneRepMax': instance.oneRepMax,
  'name_i18n': instance.nameI18n,
  'aliases': instance.aliases,
  'equipment_detail': instance.equipmentDetail,
  'catalog_tier': instance.catalogTier,
  'attribution': instance.attribution,
  'instructions': instance.instructions,
  'instruction_steps': instance.instructionSteps,
  'external_source': instance.externalSource,
  'external_id': instance.externalId,
  'media_id': instance.mediaId,
};
