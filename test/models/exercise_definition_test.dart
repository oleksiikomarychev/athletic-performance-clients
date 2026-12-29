import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/models/exercise_definition.dart';

void main() {
  group('ExerciseDefinition JSON serialization', () {
    final fullJson = <String, dynamic>{
      'id': 42,
      'name': 'Barbell Back Squat',
      'muscle_group': 'Legs',
      'equipment': 'Barbell',
      'target_muscles': ['Quadriceps', 'Glutes'],
      'synergist_muscles': ['Hamstrings', 'Lower Back'],
      'movement_type': 'compound',
      'region': 'lower',
      'root_exercise_id': 7,
      'image_url': '/api/v1/exercises/media/42/preview.png',
      'gif_url': '/api/v1/exercises/media/42/anim.gif',
      'oneRepMax': 140.0,
      'name_i18n': {
        'en': 'Barbell Back Squat',
        'uk': 'Присідання зі штангою на спині',
      },
      'aliases': ['Back Squat', 'High Bar Squat'],
      'equipment_detail': 'Olympic Barbell & Squat Rack',
      'catalog_tier': 'core',
      'attribution': 'CC-BY-SA 4.0 Open Exercise DB',
      'instructions': {
        'en': 'Keep your chest up and brace your core.',
        'uk': 'Тримайте груди прямо та напружуйте кор.',
      },
      'instruction_steps': {
        'en': ['Unrack the bar', 'Descend to parallel', 'Drive up'],
        'uk': ['Зніміть штангу', 'Присядьте до паралелі', 'Встаньте вгору'],
      },
      'external_source': 'exercisedb',
      'external_id': 'ext-0042',
      'media_id': 'media-42',
    };

    test('fromJson parses all 10 new metadata fields accurately', () {
      final ex = ExerciseDefinition.fromJson(fullJson);

      expect(ex.id, 42);
      expect(ex.name, 'Barbell Back Squat');
      expect(ex.rootExerciseId, 7);
      expect(ex.nameI18n, fullJson['name_i18n']);
      expect(ex.aliases, ['Back Squat', 'High Bar Squat']);
      expect(ex.equipmentDetail, 'Olympic Barbell & Squat Rack');
      expect(ex.catalogTier, 'core');
      expect(ex.attribution, 'CC-BY-SA 4.0 Open Exercise DB');
      expect(ex.instructions, fullJson['instructions']);
      expect(ex.instructionSteps, fullJson['instruction_steps']);
      expect(ex.externalSource, 'exercisedb');
      expect(ex.externalId, 'ext-0042');
      expect(ex.mediaId, 'media-42');
    });

    test('toJson round-trip preserves all 10 new metadata fields for PUT payloads', () {
      final parsed = ExerciseDefinition.fromJson(fullJson);
      final encoded = parsed.toJson();

      expect(encoded['name_i18n'], fullJson['name_i18n']);
      expect(encoded['aliases'], fullJson['aliases']);
      expect(encoded['equipment_detail'], fullJson['equipment_detail']);
      expect(encoded['catalog_tier'], fullJson['catalog_tier']);
      expect(encoded['attribution'], fullJson['attribution']);
      expect(encoded['instructions'], fullJson['instructions']);
      expect(encoded['instruction_steps'], fullJson['instruction_steps']);
      expect(encoded['external_source'], fullJson['external_source']);
      expect(encoded['external_id'], fullJson['external_id']);
      expect(encoded['media_id'], fullJson['media_id']);

      final reparsed = ExerciseDefinition.fromJson(encoded);
      expect(reparsed, equals(parsed));
    });

    test('fromJson tolerates missing optional metadata fields', () {
      final minimal = ExerciseDefinition.fromJson({
        'id': 1,
        'name': 'Pull Up',
        'muscle_group': 'Back',
      });

      expect(minimal.nameI18n, isNull);
      expect(minimal.aliases, isNull);
      expect(minimal.equipmentDetail, isNull);
      expect(minimal.catalogTier, isNull);
      expect(minimal.attribution, isNull);
      expect(minimal.instructions, isNull);
      expect(minimal.instructionSteps, isNull);
      expect(minimal.externalSource, isNull);
      expect(minimal.externalId, isNull);
      expect(minimal.mediaId, isNull);
    });
  });

  group('ExerciseDefinition localization helpers', () {
    test('localizedName prefers requested locale, falls back to en, then name', () {
      const both = ExerciseDefinition(
        name: 'Fallback Name',
        nameI18n: {'en': 'English Squat', 'uk': 'Українські присідання'},
      );
      expect(both.localizedName(const Locale('uk')), 'Українські присідання');
      expect(both.localizedName(const Locale('en')), 'English Squat');
      expect(both.localizedName(const Locale('de')), 'English Squat');

      const blankUk = ExerciseDefinition(
        name: 'Fallback Name',
        nameI18n: {'en': 'English Squat', 'uk': '   '},
      );
      expect(blankUk.localizedName(const Locale('uk')), 'English Squat');

      const noI18n = ExerciseDefinition(
        name: 'Raw Name',
        nameI18n: {'en': ''},
      );
      expect(noI18n.localizedName(const Locale('uk')), 'Raw Name');
      expect(noI18n.localizedName(const Locale('en')), 'Raw Name');
    });

    test('localizedInstructions prefers requested locale, falls back to en, then null', () {
      const both = ExerciseDefinition(
        name: 'Squat',
        instructions: {
          'en': 'Keep spine neutral.',
          'uk': 'Тримайте спину нейтрально.',
        },
      );
      expect(
        both.localizedInstructions(const Locale('uk')),
        'Тримайте спину нейтрально.',
      );
      expect(
        both.localizedInstructions(const Locale('en')),
        'Keep spine neutral.',
      );
      expect(
        both.localizedInstructions(const Locale('pl')),
        'Keep spine neutral.',
      );

      const blankUk = ExerciseDefinition(
        name: 'Squat',
        instructions: {'en': 'English text', 'uk': '  '},
      );
      expect(blankUk.localizedInstructions(const Locale('uk')), 'English text');

      const none = ExerciseDefinition(
        name: 'Squat',
        instructions: {'en': '  '},
      );
      expect(none.localizedInstructions(const Locale('uk')), isNull);
      expect(none.localizedInstructions(const Locale('en')), isNull);
    });

    test('localizedSteps filters blanks and falls back from locale -> en -> []', () {
      const both = ExerciseDefinition(
        name: 'Squat',
        instructionSteps: {
          'en': ['Step 1 EN', '   ', 'Step 2 EN'],
          'uk': ['Крок 1 UK', '', 'Крок 2 UK'],
        },
      );
      expect(
        both.localizedSteps(const Locale('uk')),
        ['Крок 1 UK', 'Крок 2 UK'],
      );
      expect(
        both.localizedSteps(const Locale('en')),
        ['Step 1 EN', 'Step 2 EN'],
      );
      expect(
        both.localizedSteps(const Locale('fr')),
        ['Step 1 EN', 'Step 2 EN'],
      );

      const onlyBlankUk = ExerciseDefinition(
        name: 'Squat',
        instructionSteps: {
          'en': ['Only EN step'],
          'uk': ['   ', ''],
        },
      );
      expect(onlyBlankUk.localizedSteps(const Locale('uk')), ['Only EN step']);

      const empty = ExerciseDefinition(
        name: 'Squat',
        instructionSteps: {'en': []},
      );
      expect(empty.localizedSteps(const Locale('uk')), isEmpty);
    });
  });

  group('ExerciseDefinition display & tier getters', () {
    test('displayEquipment prefers non-blank equipmentDetail over equipment', () {
      const withDetail = ExerciseDefinition(
        name: 'Bench Press',
        equipment: 'Barbell',
        equipmentDetail: 'Competition Power Bar',
      );
      expect(withDetail.displayEquipment, 'Competition Power Bar');

      const blankDetail = ExerciseDefinition(
        name: 'Bench Press',
        equipment: 'Barbell',
        equipmentDetail: '   ',
      );
      expect(blankDetail.displayEquipment, 'Barbell');

      const neither = ExerciseDefinition(
        name: 'Air Squat',
        equipment: '',
        equipmentDetail: ' ',
      );
      expect(neither.displayEquipment, isNull);
    });

    test('isCoreTier and isCustomTier handle casing and null default', () {
      const core = ExerciseDefinition(name: 'Squat', catalogTier: 'core');
      expect(core.isCoreTier, isTrue);
      expect(core.isCustomTier, isFalse);

      const coreUpper = ExerciseDefinition(name: 'Squat', catalogTier: 'CORE');
      expect(coreUpper.isCoreTier, isTrue);
      expect(coreUpper.isCustomTier, isFalse);

      const custom = ExerciseDefinition(name: 'My Move', catalogTier: 'custom');
      expect(custom.isCoreTier, isFalse);
      expect(custom.isCustomTier, isTrue);

      const customUpper = ExerciseDefinition(name: 'My Move', catalogTier: 'CUSTOM');
      expect(customUpper.isCoreTier, isFalse);
      expect(customUpper.isCustomTier, isTrue);

      const extended = ExerciseDefinition(name: 'Niche', catalogTier: 'extended');
      expect(extended.isCoreTier, isFalse);
      expect(extended.isCustomTier, isFalse);

      const omitted = ExerciseDefinition(name: 'Legacy');
      expect(omitted.isCoreTier, isFalse);
      expect(omitted.isCustomTier, isFalse);
    });
  });
}
