import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status_codes;

import '../config/chat_config.dart';
import '../models/chat_message.dart';
import '../state/chat_connection_fsm.dart';
import '../state/event_ring_buffer.dart';

export '../state/chat_connection_fsm.dart' show ChatConnectionState;

sealed class ChatEvent {
  const ChatEvent();
}

class SessionStartedEvent extends ChatEvent {
  const SessionStartedEvent(this.sessionId);

  final String sessionId;
}

class MessageReceivedEvent extends ChatEvent {
  const MessageReceivedEvent(this.message);

  final ChatMessage message;
}

class ConversationDoneEvent extends ChatEvent {
  const ConversationDoneEvent(this.sessionId);

  final String sessionId;
}

class ErrorEvent extends ChatEvent {
  const ErrorEvent(this.message, {this.errorCode});

  final String message;
  final String? errorCode;

  bool get isAiQuotaExceeded => errorCode == 'AI_QUOTA_EXCEEDED';
  bool get isAiFairUseExceeded => errorCode == 'AI_FAIR_USE_LIMIT_EXCEEDED';
}

class TypingEvent extends ChatEvent {
  const TypingEvent(this.isTyping);

  final bool isTyping;
}







class MassEditResultEvent extends ChatEvent {
  const MassEditResultEvent(this.payload);

  final Map<String, dynamic> payload;
}

class ChatService {
  ChatService({
    Duration heartbeatInterval = const Duration(seconds: 30),
    Duration inactivityTimeout = const Duration(seconds: 45),
    Duration initialBackoff = const Duration(seconds: 1),
    Duration maxBackoff = const Duration(seconds: 30),
    int maxOutboxSize = 50,
    int eventLogCapacity = 64,
  })  : _heartbeatInterval = heartbeatInterval,
        _inactivityTimeout = inactivityTimeout,
        _fsm = ChatConnectionMachine(
          initialBackoff: initialBackoff,
          maxBackoff: maxBackoff,
          maxOutboxSize: maxOutboxSize,
          eventLogCapacity: eventLogCapacity,
        );

  final Duration _heartbeatInterval;
  final Duration _inactivityTimeout;
  final ChatConnectionMachine _fsm;

  final StreamController<ChatEvent> _eventController =
      StreamController<ChatEvent>.broadcast();
  final StreamController<ChatConnectionState> _connectionController =
      StreamController<ChatConnectionState>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription? _channelSubscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  DateTime _lastMessageReceived = DateTime.now();
  bool _isDisposed = false;

  Stream<ChatEvent> get events => _eventController.stream;
  Stream<ChatConnectionState> get connectionStream =>
      _connectionController.stream;
  ChatConnectionState get connectionState => _fsm.state.connectionState;
  String? get sessionId => _fsm.state.sessionId;
  int get outboxLength => _fsm.state.outbox.length;
  List<RecordedEvent<ChatConnectionFsmEvent>> get eventLogSnapshot =>
      _fsm.eventLogSnapshot;
  String debugDumpEventLog() =>
      _fsm.eventLog.debugDump(label: 'ChatConnectionFSM');

  Future<void> connect() async {
    await _dispatch(const ConnectRequested());
  }

  Future<void> disconnect({bool graceful = true}) async {
    await _dispatch(DisconnectRequested(graceful: graceful));
  }

  Future<void> retry() async {
    await _dispatch(const RetryRequested());
  }

  Future<void> sendMessage(String content) async {
    final payload = jsonEncode({
      'type': 'message',
      'content': content,
    });

    if (!_eventController.isClosed) {
      _eventController.add(
        MessageReceivedEvent(
          ChatMessage(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            role: ChatRole.user,
            content: content,
            timestamp: DateTime.now().toUtc(),
            sessionId: sessionId ?? '',
          ),
        ),
      );
    }

    await _dispatch(
      SendFrameRequested(
        OutboundChatFrame(type: 'message', encodedPayload: payload),
      ),
    );
  }

  Future<void> sendMassEditApply(Map<String, dynamic> payload) async {
    final body = <String, dynamic>{
      'type': 'mass_edit_apply',
      'variant': payload['variant'] ?? 'applied_plan',
      'applied_plan_id': payload['applied_plan_id'],
      'mass_edit_command': payload['mass_edit_command'],
    };

    await _dispatch(
      SendFrameRequested(
        OutboundChatFrame(
          type: 'mass_edit_apply',
          encodedPayload: jsonEncode(body),
        ),
      ),
    );
  }

  Future<void> sendScheduleShiftApply(Map<String, dynamic> payload) async {
    final body = <String, dynamic>{
      'type': 'schedule_shift_apply',
      'variant': payload['variant'] ?? 'applied_schedule_shift',
      'applied_plan_id': payload['applied_plan_id'],
      'schedule_shift_command': payload['schedule_shift_command'],
    };

    await _dispatch(
      SendFrameRequested(
        OutboundChatFrame(
          type: 'schedule_shift_apply',
          encodedPayload: jsonEncode(body),
        ),
      ),
    );
  }

  Future<void> sendContext(Map<String, dynamic> context) async {
    await _dispatch(ContextUpdated(context));
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _fsm.dispatch(const DisconnectRequested(graceful: false));
    _cancelHeartbeat();
    _cancelReconnectTimer();
    _channelSubscription?.cancel();
    _channelSubscription = null;
    _channel?.sink.close();
    _channel = null;
    _eventController.close();
    _connectionController.close();
  }

  Future<void> _dispatch(ChatConnectionFsmEvent event) async {
    if (_isDisposed) return;
    final prevState = _fsm.state.connectionState;
    final effects = _fsm.dispatch(event);
    final nextState = _fsm.state.connectionState;
    if (nextState != prevState && !_connectionController.isClosed) {
      _connectionController.add(nextState);
    }
    for (final effect in effects) {
      if (_isDisposed) return;
      await _executeEffect(effect);
    }
  }

  Future<void> _executeEffect(ChatConnectionEffect effect) async {
    switch (effect) {
      case OpenSocketEffect():
        await _openChannel();
      case CloseSocketEffect(:final graceful):
        await _closeChannel(graceful: graceful);
      case StartHeartbeatEffect():
        _startHeartbeat();
      case CancelHeartbeatEffect():
        _cancelHeartbeat();
      case ScheduleReconnectEffect(:final delay):
        _scheduleReconnectTimer(delay);
      case CancelReconnectEffect():
        _cancelReconnectTimer();
      case SendContextEffect(:final context):
        _sendContextPayload(context);
      case SendRawFrameEffect(:final frame):
        await _sendRawFrame(frame);
      case EmitChatErrorEffect(:final message):
        if (!_eventController.isClosed) {
          _eventController.add(ErrorEvent(message));
        }
    }
  }

  Future<void> _closeChannel({required bool graceful}) async {
    final sub = _channelSubscription;
    _channelSubscription = null;
    await sub?.cancel();

    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        if (graceful) {
          await ch.sink.close(status_codes.goingAway);
        } else {
          await ch.sink.close();
        }
      } catch (_) {}
    }
  }

  void _sendContextPayload(Map<String, dynamic> context) {
    final channel = _channel;
    if (channel == null) return;
    final payload = jsonEncode({
      'type': 'context',
      'payload': context,
    });
    try {
      channel.sink.add(payload);
    } catch (e) {
      if (!_eventController.isClosed) {
        _eventController.add(ErrorEvent('Failed to send context: $e'));
      }
    }
  }

  Future<void> _sendRawFrame(OutboundChatFrame frame) async {
    final channel = _channel;
    if (channel == null) {
      await _dispatch(
        FrameSendFailed(
          frame: frame,
          error: 'WebSocket channel unavailable for ${frame.type}',
        ),
      );
      return;
    }
    try {
      channel.sink.add(frame.encodedPayload);
    } catch (e) {
      await _dispatch(
        FrameSendFailed(
          frame: frame,
          error: 'Failed to send ${frame.type}: $e',
        ),
      );
    }
  }

  Future<void> _openChannel() async {
    _cancelReconnectTimer();

    try {
      final base = ChatConfig.chatUri();
      String? idToken;
      try {
        idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      } catch (_) {}
      final qp = Map<String, String>.from(base.queryParameters);
      if (idToken != null && idToken.isNotEmpty) {
        qp['token'] = idToken;
      }
      final uri = base.replace(queryParameters: qp);

      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      _lastMessageReceived = DateTime.now();

      _channelSubscription = channel.stream.listen(
        _handleIncoming,
        onDone: _handleDone,
        onError: _handleError,
        cancelOnError: false,
      );

      await _dispatch(const SocketOpened());
    } catch (e, stackTrace) {
      debugPrint('ChatService: failed to connect: $e\n$stackTrace');
      await _dispatch(SocketOpenFailed('Failed to connect to chat: $e'));
    }
  }

  void _handleIncoming(dynamic data) {
    _lastMessageReceived = DateTime.now();

    try {
      final Map<String, dynamic> payload;
      if (data is String) {
        payload = jsonDecode(data) as Map<String, dynamic>;
      } else if (data is List<int>) {
        payload = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      } else {
        throw const FormatException('Unsupported WebSocket payload type');
      }

      final type = payload['type']?.toString();
      switch (type) {
        case 'session_started':
          final sid = payload['session_id']?.toString() ?? '';
          unawaited(_dispatch(SessionEstablished(sid)));
          if (!_eventController.isClosed) {
            _eventController.add(SessionStartedEvent(sid));
          }
          break;
        case 'message':
          final message = ChatMessage(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            role: roleFromString(payload['role']?.toString()),
            content: payload['content']?.toString() ?? '',
            timestamp: DateTime.now().toUtc(),
            sessionId: payload['session_id']?.toString() ?? sessionId ?? '',
          );
          if (!_eventController.isClosed) {
            _eventController.add(MessageReceivedEvent(message));
          }
          break;
        case 'done':
          final session = payload['session_id']?.toString() ?? sessionId ?? '';
          if (!_eventController.isClosed) {
            _eventController.add(ConversationDoneEvent(session));
          }
          break;
        case 'typing':
          final isTyping = payload['state'] == true ||
              payload['state']?.toString().toLowerCase() == 'true';
          if (!_eventController.isClosed) {
            _eventController.add(TypingEvent(isTyping));
          }
          break;
        case 'error':
          final message =
              payload['detail']?.toString() ??
              payload['message']?.toString() ??
              'Unknown error';
          final errorCode = payload['error_code']?.toString();
          if (!_eventController.isClosed) {
            _eventController.add(const TypingEvent(false));
            _eventController.add(ErrorEvent(message, errorCode: errorCode));
          }
          break;
        case 'pong':
          _lastMessageReceived = DateTime.now();
          break;
        case 'mass_edit_result':
          if (!_eventController.isClosed) {
            _eventController.add(MassEditResultEvent(payload));
          }
          break;
        default:
          debugPrint('ChatService: Unknown event type: $type');
      }
    } catch (e, stackTrace) {
      debugPrint('ChatService: Error parsing message: $e\n$stackTrace');
      if (!_eventController.isClosed) {
        _eventController
            .add(const ErrorEvent('Malformed message received from server'));
      }
    }
  }

  void _handleDone() {
    unawaited(_dispatch(const SocketClosed()));
  }

  void _handleError(dynamic error, StackTrace stackTrace) {
    debugPrint('ChatService: WebSocket error: $error\n$stackTrace');
    unawaited(_dispatch(SocketErrorOccurred('WebSocket error: $error')));
  }

  void _scheduleReconnectTimer(Duration delay) {
    _cancelReconnectTimer();
    _reconnectTimer = Timer(delay, () {
      unawaited(_dispatch(const ReconnectTimerFired()));
    });
  }

  void _startHeartbeat() {
    _cancelHeartbeat();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      final sinceLastMessage = DateTime.now().difference(_lastMessageReceived);
      if (sinceLastMessage >= _inactivityTimeout) {
        debugPrint('ChatService: heartbeat timeout, reconnecting...');
        unawaited(_dispatch(const HeartbeatTimeoutOccurred()));
      } else {
        try {
          _channel?.sink.add(jsonEncode({'type': 'ping'}));
        } catch (e) {
          debugPrint('ChatService: failed to send heartbeat: $e');
          unawaited(_dispatch(const HeartbeatTimeoutOccurred()));
        }
      }
    });
  }

  void _cancelHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }
}
