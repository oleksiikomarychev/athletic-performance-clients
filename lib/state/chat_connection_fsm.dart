import 'event_ring_buffer.dart';

/// Connection lifecycle state for the AI chat WebSocket.
enum ChatConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

/// Encoded outbound WebSocket frame queued when the socket is not yet connected.
class OutboundChatFrame {
  const OutboundChatFrame({
    required this.type,
    required this.encodedPayload,
  });

  final String type;
  final String encodedPayload;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is OutboundChatFrame &&
            other.type == type &&
            other.encodedPayload == encodedPayload);
  }

  @override
  int get hashCode => Object.hash(type, encodedPayload);

  @override
  String toString() =>
      'OutboundChatFrame(type=$type, bytes=${encodedPayload.length})';
}

/// Immutable state for the AI chat WebSocket connection FSM.
class ChatConnectionFsmState {
  const ChatConnectionFsmState({
    required this.connectionState,
    required this.manuallyClosed,
    required this.currentBackoff,
    required this.initialBackoff,
    required this.maxBackoff,
    required this.maxOutboxSize,
    required this.pendingContext,
    required this.sessionId,
    required this.outbox,
  });

  factory ChatConnectionFsmState.initial({
    Duration initialBackoff = const Duration(seconds: 1),
    Duration maxBackoff = const Duration(seconds: 30),
    int maxOutboxSize = 50,
  }) =>
      ChatConnectionFsmState(
        connectionState: ChatConnectionState.disconnected,
        manuallyClosed: false,
        currentBackoff: initialBackoff,
        initialBackoff: initialBackoff,
        maxBackoff: maxBackoff,
        maxOutboxSize: maxOutboxSize,
        pendingContext: null,
        sessionId: null,
        outbox: const <OutboundChatFrame>[],
      );

  static const Object _noValue = Object();

  final ChatConnectionState connectionState;
  final bool manuallyClosed;
  final Duration currentBackoff;
  final Duration initialBackoff;
  final Duration maxBackoff;
  final int maxOutboxSize;
  final Map<String, dynamic>? pendingContext;
  final String? sessionId;
  final List<OutboundChatFrame> outbox;

  ChatConnectionFsmState copyWith({
    ChatConnectionState? connectionState,
    bool? manuallyClosed,
    Duration? currentBackoff,
    Object? pendingContext = _noValue,
    Object? sessionId = _noValue,
    List<OutboundChatFrame>? outbox,
  }) {
    return ChatConnectionFsmState(
      connectionState: connectionState ?? this.connectionState,
      manuallyClosed: manuallyClosed ?? this.manuallyClosed,
      currentBackoff: currentBackoff ?? this.currentBackoff,
      initialBackoff: initialBackoff,
      maxBackoff: maxBackoff,
      maxOutboxSize: maxOutboxSize,
      pendingContext: identical(pendingContext, _noValue)
          ? this.pendingContext
          : pendingContext as Map<String, dynamic>?,
      sessionId: identical(sessionId, _noValue)
          ? this.sessionId
          : sessionId as String?,
      outbox: outbox ?? this.outbox,
    );
  }
}

/// Sealed input events for [reduceChatConnection].
sealed class ChatConnectionFsmEvent {
  const ChatConnectionFsmEvent();
}

final class ConnectRequested extends ChatConnectionFsmEvent {
  const ConnectRequested();

  @override
  String toString() => 'ConnectRequested()';
}

final class DisconnectRequested extends ChatConnectionFsmEvent {
  const DisconnectRequested({this.graceful = true});

  final bool graceful;

  @override
  String toString() => 'DisconnectRequested(graceful=$graceful)';
}

final class RetryRequested extends ChatConnectionFsmEvent {
  const RetryRequested();

  @override
  String toString() => 'RetryRequested()';
}

final class SocketOpened extends ChatConnectionFsmEvent {
  const SocketOpened();

  @override
  String toString() => 'SocketOpened()';
}

final class SocketOpenFailed extends ChatConnectionFsmEvent {
  const SocketOpenFailed(this.error);

  final String error;

  @override
  String toString() => 'SocketOpenFailed($error)';
}

final class SessionEstablished extends ChatConnectionFsmEvent {
  const SessionEstablished(this.sessionId);

  final String sessionId;

  @override
  String toString() => 'SessionEstablished($sessionId)';
}

final class SocketClosed extends ChatConnectionFsmEvent {
  const SocketClosed();

  @override
  String toString() => 'SocketClosed()';
}

final class SocketErrorOccurred extends ChatConnectionFsmEvent {
  const SocketErrorOccurred(this.error);

  final String error;

  @override
  String toString() => 'SocketErrorOccurred($error)';
}

final class HeartbeatTimeoutOccurred extends ChatConnectionFsmEvent {
  const HeartbeatTimeoutOccurred();

  @override
  String toString() => 'HeartbeatTimeoutOccurred()';
}

final class ReconnectTimerFired extends ChatConnectionFsmEvent {
  const ReconnectTimerFired();

  @override
  String toString() => 'ReconnectTimerFired()';
}

final class ContextUpdated extends ChatConnectionFsmEvent {
  const ContextUpdated(this.context);

  final Map<String, dynamic> context;

  @override
  String toString() => 'ContextUpdated(keys=${context.keys.length})';
}

final class SendFrameRequested extends ChatConnectionFsmEvent {
  const SendFrameRequested(this.frame);

  final OutboundChatFrame frame;

  @override
  String toString() => 'SendFrameRequested(${frame.type})';
}

final class FrameSendFailed extends ChatConnectionFsmEvent {
  const FrameSendFailed({
    required this.frame,
    required this.error,
    this.requeue = true,
  });

  final OutboundChatFrame frame;
  final String error;
  final bool requeue;

  @override
  String toString() =>
      'FrameSendFailed(type=${frame.type}, requeue=$requeue, error=$error)';
}

/// Sealed side effects emitted by [reduceChatConnection].
sealed class ChatConnectionEffect {
  const ChatConnectionEffect();
}

final class OpenSocketEffect extends ChatConnectionEffect {
  const OpenSocketEffect();

  @override
  bool operator ==(Object other) => other is OpenSocketEffect;

  @override
  int get hashCode => (OpenSocketEffect).hashCode;

  @override
  String toString() => 'OpenSocketEffect()';
}

final class CloseSocketEffect extends ChatConnectionEffect {
  const CloseSocketEffect({required this.graceful});

  final bool graceful;

  @override
  bool operator ==(Object other) =>
      other is CloseSocketEffect && other.graceful == graceful;

  @override
  int get hashCode => graceful.hashCode;

  @override
  String toString() => 'CloseSocketEffect(graceful=$graceful)';
}

final class StartHeartbeatEffect extends ChatConnectionEffect {
  const StartHeartbeatEffect();

  @override
  bool operator ==(Object other) => other is StartHeartbeatEffect;

  @override
  int get hashCode => (StartHeartbeatEffect).hashCode;

  @override
  String toString() => 'StartHeartbeatEffect()';
}

final class CancelHeartbeatEffect extends ChatConnectionEffect {
  const CancelHeartbeatEffect();

  @override
  bool operator ==(Object other) => other is CancelHeartbeatEffect;

  @override
  int get hashCode => (CancelHeartbeatEffect).hashCode;

  @override
  String toString() => 'CancelHeartbeatEffect()';
}

final class ScheduleReconnectEffect extends ChatConnectionEffect {
  const ScheduleReconnectEffect(this.delay);

  final Duration delay;

  @override
  bool operator ==(Object other) =>
      other is ScheduleReconnectEffect && other.delay == delay;

  @override
  int get hashCode => delay.hashCode;

  @override
  String toString() => 'ScheduleReconnectEffect(${delay.inMilliseconds}ms)';
}

final class CancelReconnectEffect extends ChatConnectionEffect {
  const CancelReconnectEffect();

  @override
  bool operator ==(Object other) => other is CancelReconnectEffect;

  @override
  int get hashCode => (CancelReconnectEffect).hashCode;

  @override
  String toString() => 'CancelReconnectEffect()';
}

final class SendContextEffect extends ChatConnectionEffect {
  const SendContextEffect(this.context);

  final Map<String, dynamic> context;

  @override
  bool operator ==(Object other) =>
      other is SendContextEffect && identical(other.context, context);

  @override
  int get hashCode => context.hashCode;

  @override
  String toString() => 'SendContextEffect(keys=${context.keys.length})';
}

final class SendRawFrameEffect extends ChatConnectionEffect {
  const SendRawFrameEffect(this.frame);

  final OutboundChatFrame frame;

  @override
  bool operator ==(Object other) =>
      other is SendRawFrameEffect && other.frame == frame;

  @override
  int get hashCode => frame.hashCode;

  @override
  String toString() => 'SendRawFrameEffect(${frame.type})';
}

final class EmitChatErrorEffect extends ChatConnectionEffect {
  const EmitChatErrorEffect(this.message);

  final String message;

  @override
  bool operator ==(Object other) =>
      other is EmitChatErrorEffect && other.message == message;

  @override
  int get hashCode => message.hashCode;

  @override
  String toString() => 'EmitChatErrorEffect($message)';
}

/// Pair returned by the pure reducer [reduceChatConnection].
class ChatConnectionTransition {
  const ChatConnectionTransition(
    this.state, [
    this.effects = const <ChatConnectionEffect>[],
  ]);

  final ChatConnectionFsmState state;
  final List<ChatConnectionEffect> effects;
}

Duration _nextBackoff(ChatConnectionFsmState state) {
  final doubledMs = state.currentBackoff.inMilliseconds * 2;
  final minMs = state.initialBackoff.inMilliseconds;
  final maxMs = state.maxBackoff.inMilliseconds;
  final clamped =
      doubledMs < minMs ? minMs : (doubledMs > maxMs ? maxMs : doubledMs);
  return Duration(milliseconds: clamped);
}

List<OutboundChatFrame> _appendBounded(
  List<OutboundChatFrame> current,
  OutboundChatFrame frame,
  int maxSize,
) {
  if (maxSize <= 0) return const <OutboundChatFrame>[];
  final next = List<OutboundChatFrame>.from(current)..add(frame);
  if (next.length > maxSize) {
    next.removeRange(0, next.length - maxSize);
  }
  return List<OutboundChatFrame>.unmodifiable(next);
}

/// Pure, deterministic reducer: `(State, Event) -> (NewState, List<Effect>)`.
ChatConnectionTransition reduceChatConnection(
  ChatConnectionFsmState state,
  ChatConnectionFsmEvent event,
) {
  switch (event) {
    case ConnectRequested():
      if (state.connectionState == ChatConnectionState.connecting ||
          state.connectionState == ChatConnectionState.connected) {
        return ChatConnectionTransition(state);
      }
      return ChatConnectionTransition(
        state.copyWith(
          manuallyClosed: false,
          connectionState: ChatConnectionState.connecting,
        ),
        const <ChatConnectionEffect>[
          CancelReconnectEffect(),
          OpenSocketEffect(),
        ],
      );

    case DisconnectRequested(:final graceful):
      return ChatConnectionTransition(
        state.copyWith(
          manuallyClosed: true,
          connectionState: ChatConnectionState.disconnected,
        ),
        <ChatConnectionEffect>[
          const CancelHeartbeatEffect(),
          const CancelReconnectEffect(),
          CloseSocketEffect(graceful: graceful),
        ],
      );

    case RetryRequested():
      return ChatConnectionTransition(
        state.copyWith(
          manuallyClosed: false,
          currentBackoff: state.initialBackoff,
          connectionState: ChatConnectionState.connecting,
        ),
        const <ChatConnectionEffect>[
          CancelHeartbeatEffect(),
          CancelReconnectEffect(),
          CloseSocketEffect(graceful: false),
          OpenSocketEffect(),
        ],
      );

    case SocketOpened():
      if (state.manuallyClosed) {
        return ChatConnectionTransition(
          state.copyWith(connectionState: ChatConnectionState.disconnected),
          const <ChatConnectionEffect>[CloseSocketEffect(graceful: false)],
        );
      }
      final effects = <ChatConnectionEffect>[
        const CancelReconnectEffect(),
        const StartHeartbeatEffect(),
      ];
      if (state.pendingContext != null) {
        effects.add(SendContextEffect(state.pendingContext!));
      }
      for (final frame in state.outbox) {
        effects.add(SendRawFrameEffect(frame));
      }
      return ChatConnectionTransition(
        state.copyWith(
          connectionState: ChatConnectionState.connected,
          currentBackoff: state.initialBackoff,
          outbox: const <OutboundChatFrame>[],
        ),
        effects,
      );

    case SessionEstablished(:final sessionId):
      if (state.connectionState == ChatConnectionState.connected &&
          state.outbox.isNotEmpty) {
        final effects = <ChatConnectionEffect>[
          for (final frame in state.outbox) SendRawFrameEffect(frame),
        ];
        return ChatConnectionTransition(
          state.copyWith(
            sessionId: sessionId,
            outbox: const <OutboundChatFrame>[],
          ),
          effects,
        );
      }
      return ChatConnectionTransition(state.copyWith(sessionId: sessionId));

    case SocketOpenFailed(:final error):
      if (state.manuallyClosed) {
        return ChatConnectionTransition(
          state.copyWith(connectionState: ChatConnectionState.disconnected),
          const <ChatConnectionEffect>[
            CancelHeartbeatEffect(),
            CancelReconnectEffect(),
          ],
        );
      }
      final delay = state.currentBackoff;
      return ChatConnectionTransition(
        state.copyWith(
          connectionState: ChatConnectionState.reconnecting,
          currentBackoff: _nextBackoff(state),
        ),
        <ChatConnectionEffect>[
          EmitChatErrorEffect(error),
          const CancelHeartbeatEffect(),
          ScheduleReconnectEffect(delay),
        ],
      );

    case SocketClosed():
      if (state.manuallyClosed) {
        return ChatConnectionTransition(
          state.copyWith(connectionState: ChatConnectionState.disconnected),
          const <ChatConnectionEffect>[
            CancelHeartbeatEffect(),
            CancelReconnectEffect(),
          ],
        );
      }
      final delay = state.currentBackoff;
      return ChatConnectionTransition(
        state.copyWith(
          connectionState: ChatConnectionState.reconnecting,
          currentBackoff: _nextBackoff(state),
        ),
        <ChatConnectionEffect>[
          const CancelHeartbeatEffect(),
          ScheduleReconnectEffect(delay),
        ],
      );

    case SocketErrorOccurred(:final error):
      if (state.manuallyClosed) {
        return ChatConnectionTransition(
          state.copyWith(connectionState: ChatConnectionState.disconnected),
          const <ChatConnectionEffect>[
            CancelHeartbeatEffect(),
            CancelReconnectEffect(),
          ],
        );
      }
      final delay = state.currentBackoff;
      return ChatConnectionTransition(
        state.copyWith(
          connectionState: ChatConnectionState.reconnecting,
          currentBackoff: _nextBackoff(state),
        ),
        <ChatConnectionEffect>[
          EmitChatErrorEffect(error),
          const CancelHeartbeatEffect(),
          ScheduleReconnectEffect(delay),
        ],
      );

    case HeartbeatTimeoutOccurred():
      if (state.manuallyClosed) {
        return ChatConnectionTransition(state);
      }
      final delay = state.currentBackoff;
      return ChatConnectionTransition(
        state.copyWith(
          connectionState: ChatConnectionState.reconnecting,
          currentBackoff: _nextBackoff(state),
        ),
        <ChatConnectionEffect>[
          const CancelHeartbeatEffect(),
          const CloseSocketEffect(graceful: false),
          ScheduleReconnectEffect(delay),
        ],
      );

    case ReconnectTimerFired():
      if (state.manuallyClosed ||
          state.connectionState == ChatConnectionState.connected ||
          state.connectionState == ChatConnectionState.connecting) {
        return ChatConnectionTransition(state);
      }
      return ChatConnectionTransition(
        state.copyWith(connectionState: ChatConnectionState.connecting),
        const <ChatConnectionEffect>[OpenSocketEffect()],
      );

    case ContextUpdated(:final context):
      final nextState = state.copyWith(pendingContext: context);
      if (state.connectionState == ChatConnectionState.connected) {
        return ChatConnectionTransition(
          nextState,
          <ChatConnectionEffect>[SendContextEffect(context)],
        );
      }
      return ChatConnectionTransition(nextState);

    case SendFrameRequested(:final frame):
      if (state.connectionState == ChatConnectionState.connected) {
        return ChatConnectionTransition(
          state,
          <ChatConnectionEffect>[SendRawFrameEffect(frame)],
        );
      }
      final nextOutbox =
          _appendBounded(state.outbox, frame, state.maxOutboxSize);
      if (!state.manuallyClosed &&
          (state.connectionState == ChatConnectionState.disconnected ||
              state.connectionState == ChatConnectionState.error)) {
        return ChatConnectionTransition(
          state.copyWith(
            connectionState: ChatConnectionState.connecting,
            outbox: nextOutbox,
          ),
          const <ChatConnectionEffect>[
            CancelReconnectEffect(),
            OpenSocketEffect(),
          ],
        );
      }
      return ChatConnectionTransition(state.copyWith(outbox: nextOutbox));

    case FrameSendFailed(:final frame, :final error, :final requeue):
      final nextOutbox = requeue
          ? _appendBounded(state.outbox, frame, state.maxOutboxSize)
          : state.outbox;
      if (state.manuallyClosed) {
        return ChatConnectionTransition(
          state.copyWith(
            connectionState: ChatConnectionState.disconnected,
            outbox: nextOutbox,
          ),
          <ChatConnectionEffect>[
            EmitChatErrorEffect(error),
            const CancelHeartbeatEffect(),
            const CancelReconnectEffect(),
          ],
        );
      }
      final delay = state.currentBackoff;
      return ChatConnectionTransition(
        state.copyWith(
          connectionState: ChatConnectionState.reconnecting,
          currentBackoff: _nextBackoff(state),
          outbox: nextOutbox,
        ),
        <ChatConnectionEffect>[
          EmitChatErrorEffect(error),
          const CancelHeartbeatEffect(),
          ScheduleReconnectEffect(delay),
        ],
      );
  }
}

/// Stateful wrapper around [reduceChatConnection] with a bounded
/// [EventRingBuffer] for deterministic replay and diagnostics.
class ChatConnectionMachine {
  ChatConnectionMachine({
    Duration initialBackoff = const Duration(seconds: 1),
    Duration maxBackoff = const Duration(seconds: 30),
    int maxOutboxSize = 50,
    int eventLogCapacity = 64,
    DateTime Function()? clock,
  })  : _state = ChatConnectionFsmState.initial(
          initialBackoff: initialBackoff,
          maxBackoff: maxBackoff,
          maxOutboxSize: maxOutboxSize,
        ),
        eventLog = EventRingBuffer<ChatConnectionFsmEvent>(
          capacity: eventLogCapacity,
          clock: clock,
        );

  ChatConnectionFsmState _state;
  final EventRingBuffer<ChatConnectionFsmEvent> eventLog;

  ChatConnectionFsmState get state => _state;

  List<RecordedEvent<ChatConnectionFsmEvent>> get eventLogSnapshot =>
      eventLog.snapshot();

  List<ChatConnectionEffect> dispatch(ChatConnectionFsmEvent event) {
    eventLog.record(event);
    final transition = reduceChatConnection(_state, event);
    _state = transition.state;
    return transition.effects;
  }
}
