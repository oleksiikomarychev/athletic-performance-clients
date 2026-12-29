import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/exercise_service.dart';
import 'package:workout_app/services/workout_service.dart';

class PreviewContextData {
  final Map<int, String> workoutNames;
  final Map<int, String> exerciseNames;
  const PreviewContextData({required this.workoutNames, required this.exerciseNames});
}

final _exerciseServiceProvider = Provider<ExerciseService>((ref) => ExerciseService(ApiClient()));
final _workoutServiceProvider = Provider<WorkoutService>((ref) => WorkoutService(apiClient: ApiClient()));

final previewContextProvider = FutureProvider.family<PreviewContextData, int>((ref, appliedPlanId) async {
  final exSvc = ref.watch(_exerciseServiceProvider);
  final woSvc = ref.watch(_workoutServiceProvider);


  final workouts = await woSvc.getWorkoutsByAppliedPlan(appliedPlanId);
  final workoutMap = <int, String>{
    for (final w in workouts)
      if (w.id != null) w.id!: w.name
  };

  final uniqueIds = <int>{};
  for (final w in workouts) {
    for (final inst in w.exerciseInstances) {
      uniqueIds.add(inst.exerciseListId);
    }
  }

  if (uniqueIds.isEmpty) {
    for (final w in workouts) {
      final wid = w.id;
      if (wid == null) continue;
      try {
        final detailed = await woSvc.getWorkoutWithDetails(wid);
        for (final inst in detailed.exerciseInstances) {
          uniqueIds.add(inst.exerciseListId);
        }
      } catch (_) {}
    }
  }

  final defs = uniqueIds.isNotEmpty
      ? await exSvc.getExercisesByIds(uniqueIds.toList())
      : await exSvc.getExerciseDefinitions(
          catalogTiers: const ['core'],
          limit: 500,
        );
  final exerciseMap = <int, String>{
    for (final d in defs)
      if (d.id != null) d.id!: d.name
  };

  return PreviewContextData(workoutNames: workoutMap, exerciseNames: exerciseMap);
});


typedef OriginalSetsMap = Map<int, Map<int?, Map<int?, Map<String, dynamic>>>>;

final workoutOriginalSetsProvider = FutureProvider.family<OriginalSetsMap, List<int>>((ref, workoutIds) async {
  final woSvc = ref.watch(_workoutServiceProvider);
  final out = <int, Map<int?, Map<int?, Map<String, dynamic>>>>{};
  for (final wid in workoutIds) {
    try {
      final w = await woSvc.getWorkoutWithDetails(wid);
      final mapEx = <int?, Map<int?, Map<String, dynamic>>>{};
      final instances = w.exerciseInstances;
      for (final inst in instances) {
        final exId = inst.exerciseListId;
        final sets = inst.sets;
        final mapSet = <int?, Map<String, dynamic>>{};
        for (final s in sets) {
          final sid = s.id;
          mapSet[sid] = {
            'rpe': s.effort,
            'volume': s.reps,
            'weight': s.weight,
          };
        }
        mapEx[exId] = mapSet;
      }
      out[wid] = mapEx;
    } catch (_) {

    }
  }
  return out;
});
