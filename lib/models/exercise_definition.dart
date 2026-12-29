import 'dart:ui' show Locale;

import 'package:freezed_annotation/freezed_annotation.dart';

part 'exercise_definition.freezed.dart';
part 'exercise_definition.g.dart';

@freezed
class ExerciseDefinition with _$ExerciseDefinition {
  const ExerciseDefinition._();

  const factory ExerciseDefinition({
    int? id,
    required String name,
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
  }) = _ExerciseDefinition;

  factory ExerciseDefinition.fromJson(Map<String, dynamic> json) =>
      _$ExerciseDefinitionFromJson(json);

  String localizedName(Locale locale) {
    final localized = nameI18n?[locale.languageCode]?.trim();
    if (localized != null && localized.isNotEmpty) {
      return localized;
    }
    final english = nameI18n?['en']?.trim();
    if (english != null && english.isNotEmpty) {
      return english;
    }
    return name;
  }

  String? localizedInstructions(Locale locale) {
    final localized = instructions?[locale.languageCode]?.trim();
    if (localized != null && localized.isNotEmpty) {
      return localized;
    }
    final english = instructions?['en']?.trim();
    if (english != null && english.isNotEmpty) {
      return english;
    }
    return null;
  }

  List<String> localizedSteps(Locale locale) {
    final localized = instructionSteps?[locale.languageCode]
        ?.map((step) => step.trim())
        .where((step) => step.isNotEmpty)
        .toList();
    if (localized != null && localized.isNotEmpty) {
      return localized;
    }
    final english = instructionSteps?['en']
        ?.map((step) => step.trim())
        .where((step) => step.isNotEmpty)
        .toList();
    if (english != null && english.isNotEmpty) {
      return english;
    }
    return const [];
  }

  String? get displayEquipment {
    final detail = equipmentDetail?.trim();
    if (detail != null && detail.isNotEmpty) {
      return detail;
    }
    final base = equipment?.trim();
    if (base != null && base.isNotEmpty) {
      return base;
    }
    return null;
  }

  bool get isCoreTier => (catalogTier ?? 'extended').toLowerCase() == 'core';

  bool get isCustomTier => (catalogTier ?? '').toLowerCase() == 'custom';
}
