import 'event_ring_buffer.dart';

/// Lifecycle phase of an active workout session on `WorkoutDetailScreen`.
enum SessionPhase {
  idle,
  loading,
  starting,
  active,
  finishing,
  cancelling,
}

/// Canonical per-set key for completion toggle queues.
String setCompletionKey(int instanceId, int setId) => '$instanceId:$setId';

/// Coalesced set-field update payload queued while a sync for [editorKey]
/// is already in-flight.
class QueuedSetFieldUpdate {
  const QueuedSetFieldUpdate({
    required this.editorKey,
    required this.instanceId,
    required this.setIndex,
    this.reps,
    this.weight,
    this.rpe,
    this.reloadAfter = false,
  });

  final String editorKey;
  final int? instanceId;
  final int setIndex;
  final int? reps;
  final double? weight;
  final double? rpe;
  final bool reloadAfter;

  /// Coalesces [newer] on top of this queued update so rapid edits to
  /// different fields (e.g. weight then reps) are both preserved.
  QueuedSetFieldUpdate merge(QueuedSetFieldUpdate newer) {
    return QueuedSetFieldUpdate(
      editorKey: newer.editorKey,
      instanceId: newer.instanceId ?? instanceId,
      setIndex: newer.setIndex,
      reps: newer.reps ?? reps,
      weight: newer.weight ?? weight,
      rpe: newer.rpe ?? rpe,
      reloadAfter: reloadAfter || newer.reloadAfter,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is QueuedSetFieldUpdate &&
            other.editorKey == editorKey &&
            other.instanceId == instanceId &&
            other.setIndex == setIndex &&
            other.reps == reps &&
            other.weight == weight &&
            other.rpe == rpe &&
            other.reloadAfter == reloadAfter);
  }

  @override
  int get hashCode => Object.hash(
        editorKey,
        instanceId,
        setIndex,
        reps,
        weight,
        rpe,
        reloadAfter,
      );

  @override
  String toString() =>
      'QueuedSetFieldUpdate(key=$editorKey, inst=$instanceId, idx=$setIndex, '
      'reps=$reps, weight=$weight, rpe=$rpe, reloadAfter=$reloadAfter)';
}

/// Immutable state for workout execution lifecycle, optimistic per-set
/// completion queues, and per-set field sync coalescing.
class WorkoutExecutionState {
  const WorkoutExecutionState({
    required this.phase,
    required this.activeSessionId,
    required this.tickerGeneration,
    required this.completedByInstance,
    required this.inFlightToggles,
    required this.queuedToggles,
    required this.inFlightSetSyncs,
    required this.queuedSetSyncs,
  });

  factory WorkoutExecutionState.initial() => const WorkoutExecutionState(
        phase: SessionPhase.idle,
        activeSessionId: null,
        tickerGeneration: 0,
        completedByInstance: <int, Set<int>>{},
        inFlightToggles: <String>{},
        queuedToggles: <String, bool>{},
        inFlightSetSyncs: <String>{},
        queuedSetSyncs: <String, QueuedSetFieldUpdate>{},
      );

  static const Object _noValue = Object();

  final SessionPhase phase;
  final int? activeSessionId;
  final int tickerGeneration;
  final Map<int, Set<int>> completedByInstance;
  final Set<String> inFlightToggles;
  final Map<String, bool> queuedToggles;
  final Set<String> inFlightSetSyncs;
  final Map<String, QueuedSetFieldUpdate> queuedSetSyncs;

  bool get isSessionActive =>
      phase == SessionPhase.active && activeSessionId != null;

  bool get isTickerRunning => isSessionActive;

  bool get isSessionTransitioning =>
      phase == SessionPhase.starting ||
      phase == SessionPhase.finishing ||
      phase == SessionPhase.cancelling;

  bool isSetCompleted(int instanceId, int setId) =>
      completedByInstance[instanceId]?.contains(setId) ?? false;

  bool isToggleInFlight(int instanceId, int setId) =>
      inFlightToggles.contains(setCompletionKey(instanceId, setId));

  bool isSetSyncInFlight(String editorKey) =>
      inFlightSetSyncs.contains(editorKey);

  WorkoutExecutionState copyWith({
    SessionPhase? phase,
    Object? activeSessionId = _noValue,
    int? tickerGeneration,
    Map<int, Set<int>>? completedByInstance,
    Set<String>? inFlightToggles,
    Map<String, bool>? queuedToggles,
    Set<String>? inFlightSetSyncs,
    Map<String, QueuedSetFieldUpdate>? queuedSetSyncs,
  }) {
    return WorkoutExecutionState(
      phase: phase ?? this.phase,
      activeSessionId: identical(activeSessionId, _noValue)
          ? this.activeSessionId
          : activeSessionId as int?,
      tickerGeneration: tickerGeneration ?? this.tickerGeneration,
      completedByInstance: completedByInstance ?? this.completedByInstance,
      inFlightToggles: inFlightToggles ?? this.inFlightToggles,
      queuedToggles: queuedToggles ?? this.queuedToggles,
      inFlightSetSyncs: inFlightSetSyncs ?? this.inFlightSetSyncs,
      queuedSetSyncs: queuedSetSyncs ?? this.queuedSetSyncs,
    );
  }
}

/// Sealed input events for [reduceWorkoutExecution].
sealed class WorkoutExecutionEvent {
  const WorkoutExecutionEvent();
}

final class SessionLoadRequested extends WorkoutExecutionEvent {
  const SessionLoadRequested();

  @override
  String toString() => 'SessionLoadRequested()';
}

final class SessionLoaded extends WorkoutExecutionEvent {
  const SessionLoaded({
    required this.sessionId,
    required this.isActive,
    this.completedByInstance,
  });

  final int? sessionId;
  final bool isActive;
  final Map<int, Set<int>>? completedByInstance;

  @override
  String toString() =>
      'SessionLoaded(sessionId=$sessionId, isActive=$isActive)';
}

final class SessionLoadFailed extends WorkoutExecutionEvent {
  const SessionLoadFailed(this.error);

  final String error;

  @override
  String toString() => 'SessionLoadFailed($error)';
}

final class SessionStartRequested extends WorkoutExecutionEvent {
  const SessionStartRequested();

  @override
  String toString() => 'SessionStartRequested()';
}

final class SessionStartFailed extends WorkoutExecutionEvent {
  const SessionStartFailed(this.error);

  final String error;

  @override
  String toString() => 'SessionStartFailed($error)';
}

final class SessionFinishRequested extends WorkoutExecutionEvent {
  const SessionFinishRequested({required this.cancelled});

  final bool cancelled;

  @override
  String toString() => 'SessionFinishRequested(cancelled=$cancelled)';
}

final class SessionFinishFailed extends WorkoutExecutionEvent {
  const SessionFinishFailed({
    required this.error,
    required this.wasActive,
    required this.activeSessionId,
  });

  final String error;
  final bool wasActive;
  final int? activeSessionId;

  @override
  String toString() =>
      'SessionFinishFailed(wasActive=$wasActive, sessionId=$activeSessionId, error=$error)';
}

final class SessionTickerTickEvent extends WorkoutExecutionEvent {
  const SessionTickerTickEvent(this.generation);

  final int generation;

  @override
  String toString() => 'SessionTickerTickEvent(gen=$generation)';
}

final class SessionEndedExternally extends WorkoutExecutionEvent {
  const SessionEndedExternally();

  @override
  String toString() => 'SessionEndedExternally()';
}

final class WorkoutSwitched extends WorkoutExecutionEvent {
  const WorkoutSwitched();

  @override
  String toString() => 'WorkoutSwitched()';
}

final class SessionProgressSynced extends WorkoutExecutionEvent {
  const SessionProgressSynced(
    this.completedByInstance, {
    this.preservePendingOptimistic = true,
  });

  final Map<int, Set<int>> completedByInstance;
  final bool preservePendingOptimistic;

  @override
  String toString() =>
      'SessionProgressSynced(instances=${completedByInstance.length}, '
      'preservePending=$preservePendingOptimistic)';
}

final class ToggleSetCompletionRequested extends WorkoutExecutionEvent {
  const ToggleSetCompletionRequested({
    required this.instanceId,
    required this.setId,
    this.desiredOverride,
  });

  final int instanceId;
  final int setId;
  final bool? desiredOverride;

  @override
  String toString() =>
      'ToggleSetCompletionRequested(inst=$instanceId, set=$setId, desired=$desiredOverride)';
}

final class ToggleSetCompletionSucceeded extends WorkoutExecutionEvent {
  const ToggleSetCompletionSucceeded({
    required this.instanceId,
    required this.setId,
    required this.completed,
    this.serverCompletedByInstance,
  });

  final int instanceId;
  final int setId;
  final bool completed;
  final Map<int, Set<int>>? serverCompletedByInstance;

  @override
  String toString() =>
      'ToggleSetCompletionSucceeded(inst=$instanceId, set=$setId, completed=$completed)';
}

final class ToggleSetCompletionFailed extends WorkoutExecutionEvent {
  const ToggleSetCompletionFailed({
    required this.instanceId,
    required this.setId,
    required this.attemptedCompleted,
    required this.error,
    this.autoStartedRest = false,
  });

  final int instanceId;
  final int setId;
  final bool attemptedCompleted;
  final String error;
  final bool autoStartedRest;

  @override
  String toString() =>
      'ToggleSetCompletionFailed(inst=$instanceId, set=$setId, '
      'attempted=$attemptedCompleted, error=$error)';
}

final class CompletedSetIdMigrated extends WorkoutExecutionEvent {
  const CompletedSetIdMigrated({
    required this.instanceId,
    required this.oldSetId,
    required this.newSetId,
  });

  final int instanceId;
  final int oldSetId;
  final int newSetId;

  @override
  String toString() =>
      'CompletedSetIdMigrated(inst=$instanceId, $oldSetId->$newSetId)';
}

final class SetFieldSyncRequested extends WorkoutExecutionEvent {
  const SetFieldSyncRequested(this.update);

  final QueuedSetFieldUpdate update;

  @override
  String toString() => 'SetFieldSyncRequested($update)';
}

final class SetFieldSyncFinished extends WorkoutExecutionEvent {
  const SetFieldSyncFinished({
    required this.editorKey,
    required this.succeeded,
    this.error,
  });

  final String editorKey;
  final bool succeeded;
  final String? error;

  @override
  String toString() =>
      'SetFieldSyncFinished(key=$editorKey, succeeded=$succeeded)';
}

/// Sealed side effects emitted by [reduceWorkoutExecution].
sealed class WorkoutExecutionEffect {
  const WorkoutExecutionEffect();
}

final class StartSessionTickerEffect extends WorkoutExecutionEffect {
  const StartSessionTickerEffect(this.generation);

  final int generation;

  @override
  bool operator ==(Object other) =>
      other is StartSessionTickerEffect && other.generation == generation;

  @override
  int get hashCode => generation.hashCode;

  @override
  String toString() => 'StartSessionTickerEffect(gen=$generation)';
}

final class StopSessionTickerEffect extends WorkoutExecutionEffect {
  const StopSessionTickerEffect();

  @override
  bool operator ==(Object other) => other is StopSessionTickerEffect;

  @override
  int get hashCode => (StopSessionTickerEffect).hashCode;

  @override
  String toString() => 'StopSessionTickerEffect()';
}

final class UpdateElapsedEffect extends WorkoutExecutionEffect {
  const UpdateElapsedEffect(this.generation);

  final int generation;

  @override
  bool operator ==(Object other) =>
      other is UpdateElapsedEffect && other.generation == generation;

  @override
  int get hashCode => generation.hashCode;

  @override
  String toString() => 'UpdateElapsedEffect(gen=$generation)';
}

final class PersistSetCompletionEffect extends WorkoutExecutionEffect {
  const PersistSetCompletionEffect({
    required this.sessionId,
    required this.instanceId,
    required this.setId,
    required this.completed,
    this.autoStartRestIfEnabled = false,
  });

  final int sessionId;
  final int instanceId;
  final int setId;
  final bool completed;
  final bool autoStartRestIfEnabled;

  @override
  bool operator ==(Object other) =>
      other is PersistSetCompletionEffect &&
      other.sessionId == sessionId &&
      other.instanceId == instanceId &&
      other.setId == setId &&
      other.completed == completed &&
      other.autoStartRestIfEnabled == autoStartRestIfEnabled;

  @override
  int get hashCode => Object.hash(
        sessionId,
        instanceId,
        setId,
        completed,
        autoStartRestIfEnabled,
      );

  @override
  String toString() =>
      'PersistSetCompletionEffect(session=$sessionId, inst=$instanceId, '
      'set=$setId, completed=$completed)';
}

final class PauseRestTimerEffect extends WorkoutExecutionEffect {
  const PauseRestTimerEffect();

  @override
  bool operator ==(Object other) => other is PauseRestTimerEffect;

  @override
  int get hashCode => (PauseRestTimerEffect).hashCode;

  @override
  String toString() => 'PauseRestTimerEffect()';
}

final class ShowToggleErrorEffect extends WorkoutExecutionEffect {
  const ShowToggleErrorEffect({
    required this.instanceId,
    required this.setId,
    required this.error,
  });

  final int instanceId;
  final int setId;
  final String error;

  @override
  bool operator ==(Object other) =>
      other is ShowToggleErrorEffect &&
      other.instanceId == instanceId &&
      other.setId == setId &&
      other.error == error;

  @override
  int get hashCode => Object.hash(instanceId, setId, error);

  @override
  String toString() =>
      'ShowToggleErrorEffect(inst=$instanceId, set=$setId, error=$error)';
}

final class SyncSetFieldEffect extends WorkoutExecutionEffect {
  const SyncSetFieldEffect(this.update);

  final QueuedSetFieldUpdate update;

  @override
  bool operator ==(Object other) =>
      other is SyncSetFieldEffect && other.update == update;

  @override
  int get hashCode => update.hashCode;

  @override
  String toString() => 'SyncSetFieldEffect($update)';
}

/// Pair returned by the pure reducer [reduceWorkoutExecution].
class WorkoutExecutionTransition {
  const WorkoutExecutionTransition(
    this.state, [
    this.effects = const <WorkoutExecutionEffect>[],
  ]);

  final WorkoutExecutionState state;
  final List<WorkoutExecutionEffect> effects;
}

Map<int, Set<int>> _cloneCompletedMap(Map<int, Set<int>> source) {
  final result = <int, Set<int>>{};
  source.forEach((instId, setIds) {
    if (setIds.isNotEmpty) {
      result[instId] = Set<int>.unmodifiable(setIds);
    }
  });
  return Map<int, Set<int>>.unmodifiable(result);
}

Map<int, Set<int>> _withSetCompletion(
  Map<int, Set<int>> current,
  int instanceId,
  int setId,
  bool completed,
) {
  final mutable = <int, Set<int>>{
    for (final entry in current.entries) entry.key: Set<int>.from(entry.value),
  };
  final sets = mutable[instanceId] ?? <int>{};
  if (completed) {
    sets.add(setId);
    mutable[instanceId] = sets;
  } else {
    sets.remove(setId);
    if (sets.isEmpty) {
      mutable.remove(instanceId);
    } else {
      mutable[instanceId] = sets;
    }
  }
  return _cloneCompletedMap(mutable);
}

Map<int, Set<int>> _mergeServerProgressPreservingPending({
  required Map<int, Set<int>> serverCompleted,
  required Map<int, Set<int>> localCompleted,
  required Set<String> pendingKeys,
}) {
  if (pendingKeys.isEmpty) {
    return _cloneCompletedMap(serverCompleted);
  }
  final merged = <int, Set<int>>{
    for (final entry in serverCompleted.entries)
      entry.key: Set<int>.from(entry.value),
  };
  for (final key in pendingKeys) {
    final sep = key.indexOf(':');
    if (sep <= 0) continue;
    final instId = int.tryParse(key.substring(0, sep));
    final setId = int.tryParse(key.substring(sep + 1));
    if (instId == null || setId == null) continue;
    final localDesired = localCompleted[instId]?.contains(setId) ?? false;
    final sets = merged[instId] ?? <int>{};
    if (localDesired) {
      sets.add(setId);
      merged[instId] = sets;
    } else {
      sets.remove(setId);
      if (sets.isEmpty) {
        merged.remove(instId);
      } else {
        merged[instId] = sets;
      }
    }
  }
  return _cloneCompletedMap(merged);
}

/// Pure, deterministic reducer: `(State, Event) -> (NewState, List<Effect>)`.
WorkoutExecutionTransition reduceWorkoutExecution(
  WorkoutExecutionState state,
  WorkoutExecutionEvent event,
) {
  switch (event) {
    case SessionLoadRequested():
      return WorkoutExecutionTransition(
        state.copyWith(phase: SessionPhase.loading),
      );

    case SessionLoaded(:final sessionId, :final isActive, :final completedByInstance):
      final nextGen = state.tickerGeneration + 1;
      if (isActive && sessionId != null) {
        final sameSession = state.activeSessionId == sessionId;
        final nextInFlight =
            sameSession ? state.inFlightToggles : const <String>{};
        final nextQueued =
            sameSession ? state.queuedToggles : const <String, bool>{};
        final pendingKeys = <String>{...nextInFlight, ...nextQueued.keys};
        final nextCompleted = completedByInstance == null
            ? (sameSession ? state.completedByInstance : const <int, Set<int>>{})
            : _mergeServerProgressPreservingPending(
                serverCompleted: completedByInstance,
                localCompleted: state.completedByInstance,
                pendingKeys: pendingKeys,
              );
        return WorkoutExecutionTransition(
          state.copyWith(
            phase: SessionPhase.active,
            activeSessionId: sessionId,
            tickerGeneration: nextGen,
            completedByInstance: nextCompleted,
            inFlightToggles: nextInFlight,
            queuedToggles: nextQueued,
          ),
          <WorkoutExecutionEffect>[StartSessionTickerEffect(nextGen)],
        );
      } else {
        final nextCompleted = completedByInstance == null
            ? const <int, Set<int>>{}
            : _cloneCompletedMap(completedByInstance);
        return WorkoutExecutionTransition(
          state.copyWith(
            phase: SessionPhase.idle,
            activeSessionId: null,
            tickerGeneration: nextGen,
            completedByInstance: nextCompleted,
            inFlightToggles: const <String>{},
            queuedToggles: const <String, bool>{},
          ),
          const <WorkoutExecutionEffect>[StopSessionTickerEffect()],
        );
      }

    case SessionLoadFailed():
      if (state.phase != SessionPhase.loading) {
        return WorkoutExecutionTransition(state);
      }
      final fallbackPhase = state.activeSessionId != null
          ? SessionPhase.active
          : SessionPhase.idle;
      return WorkoutExecutionTransition(state.copyWith(phase: fallbackPhase));

    case SessionStartRequested():
      return WorkoutExecutionTransition(
        state.copyWith(phase: SessionPhase.starting),
      );

    case SessionStartFailed():
      return WorkoutExecutionTransition(
        state.copyWith(phase: SessionPhase.idle),
      );

    case SessionFinishRequested(:final cancelled):
      final nextGen = state.tickerGeneration + 1;
      return WorkoutExecutionTransition(
        state.copyWith(
          phase: cancelled ? SessionPhase.cancelling : SessionPhase.finishing,
          tickerGeneration: nextGen,
        ),
        const <WorkoutExecutionEffect>[StopSessionTickerEffect()],
      );

    case SessionFinishFailed(:final wasActive, :final activeSessionId):
      if (wasActive && activeSessionId != null) {
        final nextGen = state.tickerGeneration + 1;
        return WorkoutExecutionTransition(
          state.copyWith(
            phase: SessionPhase.active,
            activeSessionId: activeSessionId,
            tickerGeneration: nextGen,
          ),
          <WorkoutExecutionEffect>[StartSessionTickerEffect(nextGen)],
        );
      }
      return WorkoutExecutionTransition(
        state.copyWith(phase: SessionPhase.idle, activeSessionId: null),
      );

    case SessionTickerTickEvent(:final generation):
      if (state.phase != SessionPhase.active ||
          state.activeSessionId == null ||
          generation != state.tickerGeneration) {
        return WorkoutExecutionTransition(state);
      }
      return WorkoutExecutionTransition(
        state,
        <WorkoutExecutionEffect>[UpdateElapsedEffect(generation)],
      );

    case SessionEndedExternally():
      final nextGen = state.tickerGeneration + 1;
      return WorkoutExecutionTransition(
        state.copyWith(
          phase: SessionPhase.idle,
          activeSessionId: null,
          tickerGeneration: nextGen,
        ),
        const <WorkoutExecutionEffect>[StopSessionTickerEffect()],
      );

    case WorkoutSwitched():
      final nextGen = state.tickerGeneration + 1;
      return WorkoutExecutionTransition(
        WorkoutExecutionState(
          phase: SessionPhase.idle,
          activeSessionId: null,
          tickerGeneration: nextGen,
          completedByInstance: const <int, Set<int>>{},
          inFlightToggles: const <String>{},
          queuedToggles: const <String, bool>{},
          inFlightSetSyncs: const <String>{},
          queuedSetSyncs: const <String, QueuedSetFieldUpdate>{},
        ),
        const <WorkoutExecutionEffect>[StopSessionTickerEffect()],
      );

    case SessionProgressSynced(
        :final completedByInstance,
        :final preservePendingOptimistic,
      ):
      final pendingKeys = preservePendingOptimistic
          ? <String>{...state.inFlightToggles, ...state.queuedToggles.keys}
          : const <String>{};
      final nextCompleted = _mergeServerProgressPreservingPending(
        serverCompleted: completedByInstance,
        localCompleted: state.completedByInstance,
        pendingKeys: pendingKeys,
      );
      return WorkoutExecutionTransition(
        state.copyWith(completedByInstance: nextCompleted),
      );

    case ToggleSetCompletionRequested(
        :final instanceId,
        :final setId,
        :final desiredOverride,
      ):
      if (!state.isSessionActive) {
        return WorkoutExecutionTransition(state);
      }
      final key = setCompletionKey(instanceId, setId);
      final desired = desiredOverride ?? !state.isSetCompleted(instanceId, setId);
      final nextCompleted = _withSetCompletion(
        state.completedByInstance,
        instanceId,
        setId,
        desired,
      );

      if (state.inFlightToggles.contains(key)) {
        final nextQueued = Map<String, bool>.from(state.queuedToggles)
          ..[key] = desired;
        return WorkoutExecutionTransition(
          state.copyWith(
            completedByInstance: nextCompleted,
            queuedToggles: Map<String, bool>.unmodifiable(nextQueued),
          ),
        );
      }

      final nextInFlight = Set<String>.from(state.inFlightToggles)..add(key);
      return WorkoutExecutionTransition(
        state.copyWith(
          completedByInstance: nextCompleted,
          inFlightToggles: Set<String>.unmodifiable(nextInFlight),
        ),
        <WorkoutExecutionEffect>[
          PersistSetCompletionEffect(
            sessionId: state.activeSessionId!,
            instanceId: instanceId,
            setId: setId,
            completed: desired,
            autoStartRestIfEnabled: desired,
          ),
        ],
      );

    case ToggleSetCompletionSucceeded(
        :final instanceId,
        :final setId,
        :final completed,
        :final serverCompletedByInstance,
      ):
      final key = setCompletionKey(instanceId, setId);
      final nextInFlight = Set<String>.from(state.inFlightToggles)..remove(key);
      final nextQueued = Map<String, bool>.from(state.queuedToggles);
      final effects = <WorkoutExecutionEffect>[];

      bool? followUpDesired;
      if (nextQueued.containsKey(key)) {
        final queuedDesired = nextQueued.remove(key)!;
        if (queuedDesired != completed && state.isSessionActive) {
          followUpDesired = queuedDesired;
          nextInFlight.add(key);
          effects.add(
            PersistSetCompletionEffect(
              sessionId: state.activeSessionId!,
              instanceId: instanceId,
              setId: setId,
              completed: queuedDesired,
              autoStartRestIfEnabled: queuedDesired,
            ),
          );
        }
      }

      final pendingKeys = <String>{...nextInFlight, ...nextQueued.keys};
      var nextCompleted = serverCompletedByInstance == null
          ? state.completedByInstance
          : _mergeServerProgressPreservingPending(
              serverCompleted: serverCompletedByInstance,
              localCompleted: state.completedByInstance,
              pendingKeys: pendingKeys,
            );

      if (followUpDesired != null) {
        nextCompleted = _withSetCompletion(
          nextCompleted,
          instanceId,
          setId,
          followUpDesired,
        );
      }

      return WorkoutExecutionTransition(
        state.copyWith(
          completedByInstance: nextCompleted,
          inFlightToggles: Set<String>.unmodifiable(nextInFlight),
          queuedToggles: Map<String, bool>.unmodifiable(nextQueued),
        ),
        effects,
      );

    case ToggleSetCompletionFailed(
        :final instanceId,
        :final setId,
        :final attemptedCompleted,
        :final error,
        :final autoStartedRest,
      ):
      final key = setCompletionKey(instanceId, setId);
      final nextInFlight = Set<String>.from(state.inFlightToggles)..remove(key);
      final nextQueued = Map<String, bool>.from(state.queuedToggles);
      final effects = <WorkoutExecutionEffect>[];

      if (nextQueued.containsKey(key)) {
        final queuedDesired = nextQueued.remove(key)!;
        final nextCompleted = _withSetCompletion(
          state.completedByInstance,
          instanceId,
          setId,
          queuedDesired,
        );
        if (state.isSessionActive) {
          nextInFlight.add(key);
          effects.add(
            PersistSetCompletionEffect(
              sessionId: state.activeSessionId!,
              instanceId: instanceId,
              setId: setId,
              completed: queuedDesired,
              autoStartRestIfEnabled: queuedDesired,
            ),
          );
        }
        return WorkoutExecutionTransition(
          state.copyWith(
            completedByInstance: nextCompleted,
            inFlightToggles: Set<String>.unmodifiable(nextInFlight),
            queuedToggles: Map<String, bool>.unmodifiable(nextQueued),
          ),
          effects,
        );
      }

      // No newer queued toggle — roll back cleanly to the opposite state.
      final rolledBack = _withSetCompletion(
        state.completedByInstance,
        instanceId,
        setId,
        !attemptedCompleted,
      );
      if (autoStartedRest) {
        effects.add(const PauseRestTimerEffect());
      }
      effects.add(
        ShowToggleErrorEffect(
          instanceId: instanceId,
          setId: setId,
          error: error,
        ),
      );
      return WorkoutExecutionTransition(
        state.copyWith(
          completedByInstance: rolledBack,
          inFlightToggles: Set<String>.unmodifiable(nextInFlight),
          queuedToggles: Map<String, bool>.unmodifiable(nextQueued),
        ),
        effects,
      );

    case CompletedSetIdMigrated(:final instanceId, :final oldSetId, :final newSetId):
      final existing = state.completedByInstance[instanceId];
      if (existing == null || !existing.contains(oldSetId)) {
        return WorkoutExecutionTransition(state);
      }
      final mutable = <int, Set<int>>{
        for (final entry in state.completedByInstance.entries)
          entry.key: Set<int>.from(entry.value),
      };
      mutable[instanceId] = (Set<int>.from(existing)
        ..remove(oldSetId)
        ..add(newSetId));
      return WorkoutExecutionTransition(
        state.copyWith(completedByInstance: _cloneCompletedMap(mutable)),
      );

    case SetFieldSyncRequested(:final update):
      final key = update.editorKey;
      if (state.inFlightSetSyncs.contains(key)) {
        final existingQueued = state.queuedSetSyncs[key];
        final merged =
            existingQueued == null ? update : existingQueued.merge(update);
        final nextQueued =
            Map<String, QueuedSetFieldUpdate>.from(state.queuedSetSyncs)
              ..[key] = merged;
        return WorkoutExecutionTransition(
          state.copyWith(
            queuedSetSyncs:
                Map<String, QueuedSetFieldUpdate>.unmodifiable(nextQueued),
          ),
        );
      }
      final nextInFlight = Set<String>.from(state.inFlightSetSyncs)..add(key);
      return WorkoutExecutionTransition(
        state.copyWith(
          inFlightSetSyncs: Set<String>.unmodifiable(nextInFlight),
        ),
        <WorkoutExecutionEffect>[SyncSetFieldEffect(update)],
      );

    case SetFieldSyncFinished(:final editorKey):
      final nextInFlight = Set<String>.from(state.inFlightSetSyncs)
        ..remove(editorKey);
      final nextQueued =
          Map<String, QueuedSetFieldUpdate>.from(state.queuedSetSyncs);
      final queued = nextQueued.remove(editorKey);
      if (queued != null) {
        nextInFlight.add(editorKey);
        return WorkoutExecutionTransition(
          state.copyWith(
            inFlightSetSyncs: Set<String>.unmodifiable(nextInFlight),
            queuedSetSyncs:
                Map<String, QueuedSetFieldUpdate>.unmodifiable(nextQueued),
          ),
          <WorkoutExecutionEffect>[SyncSetFieldEffect(queued)],
        );
      }
      return WorkoutExecutionTransition(
        state.copyWith(
          inFlightSetSyncs: Set<String>.unmodifiable(nextInFlight),
          queuedSetSyncs:
              Map<String, QueuedSetFieldUpdate>.unmodifiable(nextQueued),
        ),
      );
  }
}

/// Stateful wrapper around [reduceWorkoutExecution] with a bounded
/// [EventRingBuffer] for deterministic replay and diagnostics.
class WorkoutExecutionMachine {
  WorkoutExecutionMachine({
    WorkoutExecutionState? initialState,
    int eventLogCapacity = 64,
    DateTime Function()? clock,
  })  : _state = initialState ?? WorkoutExecutionState.initial(),
        eventLog = EventRingBuffer<WorkoutExecutionEvent>(
          capacity: eventLogCapacity,
          clock: clock,
        );

  WorkoutExecutionState _state;
  final EventRingBuffer<WorkoutExecutionEvent> eventLog;

  WorkoutExecutionState get state => _state;

  List<RecordedEvent<WorkoutExecutionEvent>> get eventLogSnapshot =>
      eventLog.snapshot();

  List<WorkoutExecutionEffect> dispatch(WorkoutExecutionEvent event) {
    eventLog.record(event);
    final transition = reduceWorkoutExecution(_state, event);
    _state = transition.state;
    return transition.effects;
  }
}
