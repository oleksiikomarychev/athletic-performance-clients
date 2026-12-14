import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/state/event_ring_buffer.dart';
import 'package:workout_app/state/workout_execution_fsm.dart';

void main() {
  group('EventRingBuffer', () {
    test('records events in chronological order and wraps around cleanly', () {
      var tick = 0;
      final buffer = EventRingBuffer<String>(
        capacity: 3,
        clock: () => DateTime.utc(2026, 12, 14, 0, 0, ++tick),
      );

      expect(buffer.isEmpty, isTrue);
      expect(buffer.snapshot(), isEmpty);

      buffer.record('e1');
      buffer.record('e2');
      expect(buffer.length, 2);
      expect(buffer.totalRecorded, 2);
      expect(buffer.isFull, isFalse);
      expect(buffer.snapshot().map((r) => r.event), ['e1', 'e2']);

      buffer.record('e3');
      expect(buffer.isFull, isTrue);
      expect(buffer.snapshot().map((r) => r.event), ['e1', 'e2', 'e3']);

      // Wrap around: e1 and e2 are overwritten, order remains chronological.
      buffer.record('e4');
      buffer.record('e5');
      expect(buffer.length, 3);
      expect(buffer.totalRecorded, 5);
      final snap = buffer.snapshot();
      expect(snap.map((r) => r.event), ['e3', 'e4', 'e5']);
      expect(snap.map((r) => r.sequence), [3, 4, 5]);

      final dump = buffer.debugDump(label: 'TestFSM');
      expect(dump, contains('TestFSM (retained=3/3, total=5)'));
      expect(dump, contains('#3 '));
      expect(dump, contains('e5'));

      buffer.clear();
      expect(buffer.isEmpty, isTrue);
      expect(buffer.totalRecorded, 0);
      expect(buffer.snapshot(), isEmpty);
    });
  });

  group('WorkoutExecutionFSM', () {
    test('models session lifecycle and ticker generation fencing', () {
      final machine = WorkoutExecutionMachine();
      expect(machine.state.phase, SessionPhase.idle);
      expect(machine.state.isSessionActive, isFalse);

      // Tick while idle is ignored.
      expect(machine.dispatch(const SessionTickerTickEvent(0)), isEmpty);

      // Start -> Loading -> Active
      machine.dispatch(const SessionStartRequested());
      expect(machine.state.phase, SessionPhase.starting);

      machine.dispatch(const SessionLoadRequested());
      expect(machine.state.phase, SessionPhase.loading);

      final loadedEffects = machine.dispatch(
        const SessionLoaded(sessionId: 42, isActive: true),
      );
      expect(machine.state.phase, SessionPhase.active);
      expect(machine.state.activeSessionId, 42);
      final gen1 = machine.state.tickerGeneration;
      expect(gen1, 1);
      expect(loadedEffects, [StartSessionTickerEffect(gen1)]);

      // Matching generation tick emits UpdateElapsedEffect.
      expect(
        machine.dispatch(SessionTickerTickEvent(gen1)),
        [UpdateElapsedEffect(gen1)],
      );

      // Stale generation tick is ignored.
      expect(machine.dispatch(SessionTickerTickEvent(gen1 - 1)), isEmpty);

      // Finish bumps generation and stops ticker.
      final finishEffects = machine.dispatch(
        const SessionFinishRequested(cancelled: false),
      );
      expect(machine.state.phase, SessionPhase.finishing);
      expect(finishEffects, [const StopSessionTickerEffect()]);
      expect(machine.state.tickerGeneration, greaterThan(gen1));

      // Old generation tick is ignored during finishing.
      expect(machine.dispatch(SessionTickerTickEvent(gen1)), isEmpty);

      // Finish failure restores active session with a fresh ticker generation.
      final failEffects = machine.dispatch(
        const SessionFinishFailed(
          error: 'network',
          wasActive: true,
          activeSessionId: 42,
        ),
      );
      final gen3 = machine.state.tickerGeneration;
      expect(machine.state.phase, SessionPhase.active);
      expect(failEffects, [StartSessionTickerEffect(gen3)]);
      expect(machine.dispatch(SessionTickerTickEvent(gen1)), isEmpty);
      expect(
        machine.dispatch(SessionTickerTickEvent(gen3)),
        [UpdateElapsedEffect(gen3)],
      );

      // WorkoutSwitched resets everything and stops ticker.
      final switchEffects = machine.dispatch(const WorkoutSwitched());
      expect(machine.state.phase, SessionPhase.idle);
      expect(machine.state.activeSessionId, isNull);
      expect(switchEffects, [const StopSessionTickerEffect()]);
      expect(machine.dispatch(SessionTickerTickEvent(gen3)), isEmpty);
    });

    test('rapid toggles on two different sets are neither dropped nor clobbered', () {
      final machine = WorkoutExecutionMachine();
      machine.dispatch(const SessionLoaded(sessionId: 99, isActive: true));

      // Rapidly tap Set 1 (inst 10, set 1) and Set 2 (inst 10, set 2).
      final effects1 = machine.dispatch(
        const ToggleSetCompletionRequested(instanceId: 10, setId: 1),
      );
      final effects2 = machine.dispatch(
        const ToggleSetCompletionRequested(instanceId: 10, setId: 2),
      );

      // Both are immediately completed optimistically and both emit effects.
      expect(machine.state.isSetCompleted(10, 1), isTrue);
      expect(machine.state.isSetCompleted(10, 2), isTrue);
      expect(
        effects1,
        [
          const PersistSetCompletionEffect(
            sessionId: 99,
            instanceId: 10,
            setId: 1,
            completed: true,
            autoStartRestIfEnabled: true,
          ),
        ],
      );
      expect(
        effects2,
        [
          const PersistSetCompletionEffect(
            sessionId: 99,
            instanceId: 10,
            setId: 2,
            completed: true,
            autoStartRestIfEnabled: true,
          ),
        ],
      );

      // Server responds for Set 1 BEFORE Set 2 finishes (server only knows Set 1).
      machine.dispatch(
        const ToggleSetCompletionSucceeded(
          instanceId: 10,
          setId: 1,
          completed: true,
          serverCompletedByInstance: {
            10: {1},
          },
        ),
      );

      // Set 2's optimistic state must be preserved while still in-flight!
      expect(machine.state.isSetCompleted(10, 1), isTrue);
      expect(machine.state.isSetCompleted(10, 2), isTrue);
      expect(machine.state.isToggleInFlight(10, 1), isFalse);
      expect(machine.state.isToggleInFlight(10, 2), isTrue);

      // Server responds for Set 2.
      machine.dispatch(
        const ToggleSetCompletionSucceeded(
          instanceId: 10,
          setId: 2,
          completed: true,
          serverCompletedByInstance: {
            10: {1, 2},
          },
        ),
      );
      expect(machine.state.isSetCompleted(10, 1), isTrue);
      expect(machine.state.isSetCompleted(10, 2), isTrue);
      expect(machine.state.inFlightToggles, isEmpty);
    });

    test('rapid double-tap on the same set queues desired state and flushes on finish', () {
      final machine = WorkoutExecutionMachine();
      machine.dispatch(const SessionLoaded(sessionId: 7, isActive: true));

      // First tap: false -> true (in-flight).
      final firstEffects = machine.dispatch(
        const ToggleSetCompletionRequested(instanceId: 5, setId: 101),
      );
      expect(machine.state.isSetCompleted(5, 101), isTrue);
      expect(firstEffects, hasLength(1));

      // Second tap while first is in-flight: true -> false (queued, no extra network call yet).
      final secondEffects = machine.dispatch(
        const ToggleSetCompletionRequested(instanceId: 5, setId: 101),
      );
      expect(machine.state.isSetCompleted(5, 101), isFalse);
      expect(secondEffects, isEmpty);
      expect(machine.state.queuedToggles[setCompletionKey(5, 101)], isFalse);

      // First request completes -> automatically emits follow-up for false!
      final followUp = machine.dispatch(
        const ToggleSetCompletionSucceeded(
          instanceId: 5,
          setId: 101,
          completed: true,
          serverCompletedByInstance: {
            5: {101},
          },
        ),
      );
      expect(machine.state.isSetCompleted(5, 101), isFalse);
      expect(
        followUp,
        [
          const PersistSetCompletionEffect(
            sessionId: 7,
            instanceId: 5,
            setId: 101,
            completed: false,
            autoStartRestIfEnabled: false,
          ),
        ],
      );

      // Second request completes -> clean idle queue.
      final finalEffects = machine.dispatch(
        const ToggleSetCompletionSucceeded(
          instanceId: 5,
          setId: 101,
          completed: false,
          serverCompletedByInstance: {},
        ),
      );
      expect(finalEffects, isEmpty);
      expect(machine.state.isSetCompleted(5, 101), isFalse);
      expect(machine.state.inFlightToggles, isEmpty);
      expect(machine.state.queuedToggles, isEmpty);
    });

    test('rolls back cleanly and pauses rest timer on failure when no queued toggle exists', () {
      final machine = WorkoutExecutionMachine();
      machine.dispatch(const SessionLoaded(sessionId: 11, isActive: true));

      machine.dispatch(
        const ToggleSetCompletionRequested(instanceId: 3, setId: 8),
      );
      expect(machine.state.isSetCompleted(3, 8), isTrue);

      final failEffects = machine.dispatch(
        const ToggleSetCompletionFailed(
          instanceId: 3,
          setId: 8,
          attemptedCompleted: true,
          error: '500 Server Error',
          autoStartedRest: true,
        ),
      );
      expect(machine.state.isSetCompleted(3, 8), isFalse);
      expect(machine.state.inFlightToggles, isEmpty);
      expect(failEffects, [
        const PauseRestTimerEffect(),
        const ShowToggleErrorEffect(
          instanceId: 3,
          setId: 8,
          error: '500 Server Error',
        ),
      ]);
    });

    test('dispatches queued toggle instead of rolling back when failure occurs with newer tap', () {
      final machine = WorkoutExecutionMachine();
      machine.dispatch(const SessionLoaded(sessionId: 11, isActive: true));

      machine.dispatch(
        const ToggleSetCompletionRequested(instanceId: 3, setId: 8),
      );
      // User unchecks while first request is in-flight.
      machine.dispatch(
        const ToggleSetCompletionRequested(instanceId: 3, setId: 8),
      );
      expect(machine.state.isSetCompleted(3, 8), isFalse);

      final effects = machine.dispatch(
        const ToggleSetCompletionFailed(
          instanceId: 3,
          setId: 8,
          attemptedCompleted: true,
          error: 'timeout',
          autoStartedRest: true,
        ),
      );
      expect(machine.state.isSetCompleted(3, 8), isFalse);
      expect(effects, [
        const PersistSetCompletionEffect(
          sessionId: 11,
          instanceId: 3,
          setId: 8,
          completed: false,
          autoStartRestIfEnabled: false,
        ),
      ]);
    });

    test('coalesces rapid set-field edits while in-flight and flushes on finish', () {
      final machine = WorkoutExecutionMachine();

      const update1 = QueuedSetFieldUpdate(
        editorKey: '10-1',
        instanceId: 10,
        setIndex: 0,
        weight: 100.0,
      );
      final e1 = machine.dispatch(const SetFieldSyncRequested(update1));
      expect(e1, [const SyncSetFieldEffect(update1)]);
      expect(machine.state.isSetSyncInFlight('10-1'), isTrue);

      // Two rapid edits while in-flight: first weight=105, then reps=6.
      const update2 = QueuedSetFieldUpdate(
        editorKey: '10-1',
        instanceId: 10,
        setIndex: 0,
        weight: 105.0,
      );
      const update3 = QueuedSetFieldUpdate(
        editorKey: '10-1',
        instanceId: 10,
        setIndex: 0,
        reps: 6,
        reloadAfter: true,
      );
      expect(machine.dispatch(const SetFieldSyncRequested(update2)), isEmpty);
      expect(machine.dispatch(const SetFieldSyncRequested(update3)), isEmpty);

      // When first sync finishes, a single coalesced SyncSetFieldEffect is emitted.
      final followUp = machine.dispatch(
        const SetFieldSyncFinished(editorKey: '10-1', succeeded: true),
      );
      expect(followUp, [
        const SyncSetFieldEffect(
          QueuedSetFieldUpdate(
            editorKey: '10-1',
            instanceId: 10,
            setIndex: 0,
            reps: 6,
            weight: 105.0,
            reloadAfter: true,
          ),
        ),
      ]);
      expect(machine.state.isSetSyncInFlight('10-1'), isTrue);
      expect(machine.state.queuedSetSyncs, isEmpty);

      // Second sync finishes -> completely idle.
      final done = machine.dispatch(
        const SetFieldSyncFinished(editorKey: '10-1', succeeded: true),
      );
      expect(done, isEmpty);
      expect(machine.state.isSetSyncInFlight('10-1'), isFalse);
    });

    test('deterministic replay from eventLogSnapshot reproduces identical state', () {
      final machine = WorkoutExecutionMachine();
      final events = <WorkoutExecutionEvent>[
        const SessionLoadRequested(),
        const SessionLoaded(
          sessionId: 55,
          isActive: true,
          completedByInstance: {
            1: {10},
          },
        ),
        const ToggleSetCompletionRequested(instanceId: 1, setId: 11),
        const ToggleSetCompletionRequested(instanceId: 2, setId: 20),
        const CompletedSetIdMigrated(instanceId: 1, oldSetId: 10, newSetId: 100),
        const ToggleSetCompletionSucceeded(
          instanceId: 1,
          setId: 11,
          completed: true,
        ),
        const SetFieldSyncRequested(
          QueuedSetFieldUpdate(
            editorKey: '1-100',
            instanceId: 1,
            setIndex: 0,
            weight: 120.0,
          ),
        ),
      ];

      for (final e in events) {
        machine.dispatch(e);
      }

      var replayed = WorkoutExecutionState.initial();
      for (final recorded in machine.eventLogSnapshot) {
        replayed = reduceWorkoutExecution(replayed, recorded.event).state;
      }

      expect(replayed.phase, machine.state.phase);
      expect(replayed.activeSessionId, machine.state.activeSessionId);
      expect(replayed.tickerGeneration, machine.state.tickerGeneration);
      expect(replayed.completedByInstance, machine.state.completedByInstance);
      expect(replayed.inFlightToggles, machine.state.inFlightToggles);
      expect(replayed.inFlightSetSyncs, machine.state.inFlightSetSyncs);
    });
  });
}
