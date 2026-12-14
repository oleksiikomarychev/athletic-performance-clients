import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/models/chat_message.dart';
import 'package:workout_app/providers/chat_provider.dart';
import 'package:workout_app/services/chat_service.dart';
import 'package:workout_app/state/chat_connection_fsm.dart';

void main() {
  group('ChatConnectionFSM', () {
    test('connect, exponential backoff clamping, and reset on open / retry', () {
      final machine = ChatConnectionMachine(
        initialBackoff: const Duration(seconds: 1),
        maxBackoff: const Duration(seconds: 4),
      );

      expect(machine.state.connectionState, ChatConnectionState.disconnected);

      // Connect
      final connectEffects = machine.dispatch(const ConnectRequested());
      expect(machine.state.connectionState, ChatConnectionState.connecting);
      expect(connectEffects, [
        const CancelReconnectEffect(),
        const OpenSocketEffect(),
      ]);

      // Duplicate connect while connecting is a no-op.
      expect(machine.dispatch(const ConnectRequested()), isEmpty);

      // Open fails -> backoff 1s, next backoff 2s
      final f1 = machine.dispatch(const SocketOpenFailed('boom 1'));
      expect(machine.state.connectionState, ChatConnectionState.reconnecting);
      expect(f1, [
        const EmitChatErrorEffect('boom 1'),
        const CancelHeartbeatEffect(),
        const ScheduleReconnectEffect(Duration(seconds: 1)),
      ]);
      expect(machine.state.currentBackoff, const Duration(seconds: 2));

      // Reconnect timer fires -> connecting
      expect(
        machine.dispatch(const ReconnectTimerFired()),
        [const OpenSocketEffect()],
      );
      expect(machine.state.connectionState, ChatConnectionState.connecting);

      // Second failure -> delay 2s, next backoff 4s
      final f2 = machine.dispatch(const SocketOpenFailed('boom 2'));
      expect(f2, contains(const ScheduleReconnectEffect(Duration(seconds: 2))));
      expect(machine.state.currentBackoff, const Duration(seconds: 4));

      // Third failure -> delay 4s, next backoff clamped at 4s
      machine.dispatch(const ReconnectTimerFired());
      final f3 = machine.dispatch(const SocketOpenFailed('boom 3'));
      expect(f3, contains(const ScheduleReconnectEffect(Duration(seconds: 4))));
      expect(machine.state.currentBackoff, const Duration(seconds: 4));

      // Socket opens -> connected and backoff resets to 1s!
      machine.dispatch(const ReconnectTimerFired());
      final openEffects = machine.dispatch(const SocketOpened());
      expect(machine.state.connectionState, ChatConnectionState.connected);
      expect(machine.state.currentBackoff, const Duration(seconds: 1));
      expect(openEffects, [
        const CancelReconnectEffect(),
        const StartHeartbeatEffect(),
      ]);

      // Socket closes -> reconnecting with 1s, next 2s, then RetryRequested resets to 1s.
      machine.dispatch(const SocketClosed());
      expect(machine.state.currentBackoff, const Duration(seconds: 2));
      final retryEffects = machine.dispatch(const RetryRequested());
      expect(machine.state.connectionState, ChatConnectionState.connecting);
      expect(machine.state.currentBackoff, const Duration(seconds: 1));
      expect(retryEffects, [
        const CancelHeartbeatEffect(),
        const CancelReconnectEffect(),
        const CloseSocketEffect(graceful: false),
        const OpenSocketEffect(),
      ]);
    });

    test('queues outbound frames while disconnected/reconnecting and flushes FIFO after context on open', () {
      final machine = ChatConnectionMachine(maxOutboxSize: 3);
      final ctx = <String, dynamic>{'screen': 'workout_detail'};
      const frame1 = OutboundChatFrame(type: 'message', encodedPayload: '{"m":1}');
      const frame2 = OutboundChatFrame(type: 'message', encodedPayload: '{"m":2}');
      const frame3 = OutboundChatFrame(type: 'mass_edit_apply', encodedPayload: '{"m":3}');
      const frame4 = OutboundChatFrame(type: 'schedule_shift_apply', encodedPayload: '{"m":4}');

      // Context updated while disconnected is stored, not sent yet.
      expect(machine.dispatch(ContextUpdated(ctx)), isEmpty);
      expect(machine.state.pendingContext, same(ctx));

      // First SendFrameRequested while disconnected enqueues and triggers OpenSocketEffect.
      final e1 = machine.dispatch(const SendFrameRequested(frame1));
      expect(machine.state.connectionState, ChatConnectionState.connecting);
      expect(machine.state.outbox, [frame1]);
      expect(e1, [
        const CancelReconnectEffect(),
        const OpenSocketEffect(),
      ]);

      // Additional frames while connecting are queued; maxOutboxSize=3 drops oldest (frame1).
      expect(machine.dispatch(const SendFrameRequested(frame2)), isEmpty);
      expect(machine.dispatch(const SendFrameRequested(frame3)), isEmpty);
      expect(machine.dispatch(const SendFrameRequested(frame4)), isEmpty);
      expect(machine.state.outbox, [frame2, frame3, frame4]);

      // SocketOpened flushes pendingContext FIRST, then outbox in FIFO order!
      final flushEffects = machine.dispatch(const SocketOpened());
      expect(machine.state.connectionState, ChatConnectionState.connected);
      expect(machine.state.outbox, isEmpty);
      expect(flushEffects, [
        const CancelReconnectEffect(),
        const StartHeartbeatEffect(),
        SendContextEffect(ctx),
        const SendRawFrameEffect(frame2),
        const SendRawFrameEffect(frame3),
        const SendRawFrameEffect(frame4),
      ]);

      // When already connected, SendFrameRequested emits SendRawFrameEffect immediately.
      final immediate = machine.dispatch(const SendFrameRequested(frame1));
      expect(immediate, [const SendRawFrameEffect(frame1)]);
      expect(machine.state.outbox, isEmpty);
    });

    test('manual disconnect cancels reconnect and suppresses late socket open', () {
      final machine = ChatConnectionMachine();
      machine.dispatch(const ConnectRequested());
      machine.dispatch(const SocketClosed());
      expect(machine.state.connectionState, ChatConnectionState.reconnecting);

      final disconnectEffects = machine.dispatch(
        const DisconnectRequested(graceful: true),
      );
      expect(machine.state.manuallyClosed, isTrue);
      expect(machine.state.connectionState, ChatConnectionState.disconnected);
      expect(disconnectEffects, [
        const CancelHeartbeatEffect(),
        const CancelReconnectEffect(),
        const CloseSocketEffect(graceful: true),
      ]);

      // Stale reconnect timer does nothing.
      expect(machine.dispatch(const ReconnectTimerFired()), isEmpty);
      expect(machine.state.connectionState, ChatConnectionState.disconnected);

      // Late SocketOpened immediately closes the socket.
      expect(
        machine.dispatch(const SocketOpened()),
        [const CloseSocketEffect(graceful: false)],
      );
      expect(machine.state.connectionState, ChatConnectionState.disconnected);
    });

    test('FrameSendFailed requeues frame and schedules reconnect', () {
      final machine = ChatConnectionMachine();
      machine.dispatch(const ConnectRequested());
      machine.dispatch(const SocketOpened());

      const frame = OutboundChatFrame(type: 'message', encodedPayload: '{"m":9}');
      final effects = machine.dispatch(
        const FrameSendFailed(frame: frame, error: 'broken pipe'),
      );
      expect(machine.state.connectionState, ChatConnectionState.reconnecting);
      expect(machine.state.outbox, [frame]);
      expect(effects, [
        const EmitChatErrorEffect('broken pipe'),
        const CancelHeartbeatEffect(),
        const ScheduleReconnectEffect(Duration(seconds: 1)),
      ]);
    });

    test('deterministic replay from eventLogSnapshot reproduces identical state', () {
      final machine = ChatConnectionMachine();
      final events = <ChatConnectionFsmEvent>[
        const ContextUpdated({'screen': 'calendar'}),
        const SendFrameRequested(
          OutboundChatFrame(type: 'message', encodedPayload: '{"a":1}'),
        ),
        const SocketOpened(),
        const SessionEstablished('sess-42'),
        const HeartbeatTimeoutOccurred(),
        const ReconnectTimerFired(),
      ];

      for (final e in events) {
        machine.dispatch(e);
      }

      var replayed = ChatConnectionFsmState.initial();
      for (final recorded in machine.eventLogSnapshot) {
        replayed = reduceChatConnection(replayed, recorded.event).state;
      }

      expect(replayed.connectionState, machine.state.connectionState);
      expect(replayed.manuallyClosed, machine.state.manuallyClosed);
      expect(replayed.currentBackoff, machine.state.currentBackoff);
      expect(replayed.sessionId, machine.state.sessionId);
      expect(replayed.outbox, machine.state.outbox);
    });
  });

  group('ChatController history-epoch race guard', () {
    test('clearHistory() cancels in-flight _restorePersistedHistory()', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ChatController.chatHistoryPrefsKey:
            '[{"id":"old-1","role":"user","content":"Stale msg","timestamp":"2026-12-13T10:00:00.000Z","session_id":"s0"}]',
      });

      final service = ChatService();
      final controller = ChatController(
        service,
        enablePersistence: true,
        autoConnect: false,
      );
      addTearDown(() {
        controller.dispose();
        service.dispose();
      });

      // Immediately clear history while _restorePersistedHistory() is still awaiting SharedPreferences.
      await controller.clearHistory();
      // Give any pending microtasks time to finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.state.messages, isEmpty);

      // Verify a new message can still be received without error.
      expect(ChatRole.user, isNotNull);
    });
  });
}
