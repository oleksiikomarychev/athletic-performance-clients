import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chat_message.dart';
import '../services/chat_service.dart';
import '../services/user_analytics_service.dart';

class ChatState {
  const ChatState({
    required this.messages,
    required this.connectionState,
    required this.isTyping,
    required this.sessionId,
    required this.errorMessage,
    this.errorCode,
    required this.lastMassEditResult,
    required this.contextPayload,
  });

  factory ChatState.initial() => const ChatState(
        messages: <ChatMessage>[],
        connectionState: ChatConnectionState.disconnected,
        isTyping: false,
        sessionId: null,
        errorMessage: null,
        errorCode: null,
        lastMassEditResult: null,
        contextPayload: null,
      );

  static const Object _noValue = Object();

  final List<ChatMessage> messages;
  final ChatConnectionState connectionState;
  final bool isTyping;
  final String? sessionId;
  final String? errorMessage;
  final String? errorCode;
  final Map<String, dynamic>? lastMassEditResult;

  bool get isAiQuotaExceeded => errorCode == 'AI_QUOTA_EXCEEDED';
  final Map<String, dynamic>? contextPayload;

  ChatState copyWith({
    List<ChatMessage>? messages,
    ChatConnectionState? connectionState,
    bool? isTyping,
    Object? sessionId = _noValue,
    Object? errorMessage = _noValue,
    Object? errorCode = _noValue,
    Object? lastMassEditResult = _noValue,
    Object? contextPayload = _noValue,
  }) {
    return ChatState(
      messages: messages ?? this.messages,
      connectionState: connectionState ?? this.connectionState,
      isTyping: isTyping ?? this.isTyping,
      sessionId:
          identical(sessionId, _noValue) ? this.sessionId : sessionId as String?,
      errorMessage: identical(errorMessage, _noValue)
          ? this.errorMessage
          : errorMessage as String?,
      errorCode: identical(errorCode, _noValue)
          ? this.errorCode
          : errorCode as String?,
      lastMassEditResult: identical(lastMassEditResult, _noValue)
          ? this.lastMassEditResult
          : lastMassEditResult as Map<String, dynamic>?,
      contextPayload: identical(contextPayload, _noValue)
          ? this.contextPayload
          : contextPayload as Map<String, dynamic>?,
    );
  }
}

final chatServiceProvider = Provider<ChatService>((ref) {
  final service = ChatService();
  ref.onDispose(service.dispose);
  return service;
});

final chatControllerProvider =
    StateNotifierProvider<ChatController, ChatState>((ref) {
  final service = ref.watch(chatServiceProvider);
  final controller = ChatController(service);
  ref.onDispose(controller.dispose);
  return controller;
});

class ChatController extends StateNotifier<ChatState> {
  static const String chatHistoryPrefsKey = 'ai_chat_history_v1';
  static const int maxPersistedMessages = 40;

  ChatController(
    this._service, {
    this.enablePersistence = true,
    bool autoConnect = true,
  }) : super(ChatState.initial()) {
    _eventSubscription = _service.events.listen(_handleEvent);
    _connectionSubscription =
        _service.connectionStream.listen(_handleConnectionState);

    if (enablePersistence) {
      unawaited(_restorePersistedHistory());
    }
    if (autoConnect) {
      _service.connect();
    }
  }

  final ChatService _service;
  final bool enablePersistence;
  StreamSubscription<ChatEvent>? _eventSubscription;
  StreamSubscription<ChatConnectionState>? _connectionSubscription;
  int _historyEpoch = 0;
  bool _isDisposed = false;

  Future<void> sendMessage(String content) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final feature = trimmed.startsWith('/mass_edit')
        ? 'mass_edit'
        : trimmed.startsWith('/schedule_shift')
            ? 'schedule_shift'
            : trimmed.startsWith('@fsm_plan_generator')
                ? 'plan_generation'
                : 'chat';
    unawaited(
      UserAnalyticsService.instance.trackAiFeatureUsed(feature: feature),
    );
    await _service.sendMessage(trimmed);
  }

  Future<void> sendContext(Map<String, dynamic> context) async {
    state = state.copyWith(contextPayload: context);
    await _service.sendContext(context);
  }

  Future<void> retry() async {
    await _service.retry();
  }

  Future<void> disconnect() async {
    await _service.disconnect();
  }

  Future<void> reconnect() async {
    await _service.retry();
  }

  Future<void> clearHistory() async {
    _historyEpoch++;
    state = state.copyWith(
      messages: const <ChatMessage>[],
      lastMassEditResult: null,
      errorMessage: null,
    );
    if (!enablePersistence) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(chatHistoryPrefsKey);
    } catch (_) {}
  }

  void _handleEvent(ChatEvent event) {
    if (_isDisposed || !mounted) return;
    switch (event) {
      case SessionStartedEvent(:final sessionId):
        state = state.copyWith(
          sessionId: sessionId,
          errorMessage: null,
          isTyping: false,
        );
      case MessageReceivedEvent(:final message):
        final updated = List<ChatMessage>.from(state.messages)..add(message);
        final shouldStopTyping = message.role == ChatRole.assistant;
        state = state.copyWith(
          messages: updated,
          errorMessage: null,
          errorCode: null,
          isTyping: shouldStopTyping ? false : state.isTyping,
        );
        if (enablePersistence) {
          unawaited(_persistHistory(updated));
        }
      case ConversationDoneEvent():
        state = state.copyWith(isTyping: false);
      case ErrorEvent(:final message, :final errorCode):
        if (errorCode == 'AI_QUOTA_EXCEEDED' ||
            errorCode == 'AI_FAIR_USE_LIMIT_EXCEEDED') {
          unawaited(
            UserAnalyticsService.instance.trackAiQuotaExceeded(
              feature: 'chat',
              errorCode: errorCode,
            ),
          );
        }
        state = state.copyWith(
          errorMessage: message,
          errorCode: errorCode,
          isTyping: false,
        );
      case TypingEvent(:final isTyping):
        state = state.copyWith(isTyping: isTyping);
      case MassEditResultEvent(:final payload):
        state = state.copyWith(
          lastMassEditResult: payload,
          errorMessage: null,
        );
    }
  }

  Future<void> _restorePersistedHistory() async {
    final epoch = _historyEpoch;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (epoch != _historyEpoch || _isDisposed || !mounted) return;
      final raw = prefs.getString(chatHistoryPrefsKey);
      if (raw == null || raw.isEmpty) {
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final restored = <ChatMessage>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          restored.add(ChatMessage.fromJson(item));
        } else if (item is Map) {
          restored.add(ChatMessage.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      if (restored.isEmpty || epoch != _historyEpoch || _isDisposed || !mounted) {
        return;
      }
      final trimmed = restored.length > maxPersistedMessages
          ? restored.sublist(restored.length - maxPersistedMessages)
          : restored;
      if (state.messages.isEmpty) {
        state = state.copyWith(messages: trimmed);
      } else {
        final existingIds = state.messages.map((m) => m.id).toSet();
        final merged = <ChatMessage>[
          ...trimmed.where((m) => !existingIds.contains(m.id)),
          ...state.messages,
        ];
        state = state.copyWith(messages: merged);
      }
    } catch (_) {}
  }

  Future<void> _persistHistory(List<ChatMessage> messages) async {
    final epoch = _historyEpoch;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (epoch != _historyEpoch || _isDisposed) return;
      final toStore = messages.length > maxPersistedMessages
          ? messages.sublist(messages.length - maxPersistedMessages)
          : messages;
      final encoded = jsonEncode(
        toStore.map((m) => m.toJson()).toList(growable: false),
      );
      if (epoch != _historyEpoch || _isDisposed) return;
      await prefs.setString(chatHistoryPrefsKey, encoded);
    } catch (_) {}
  }

  void clearMassEditResult() {
    state = state.copyWith(lastMassEditResult: null);
  }

  Future<void> applyMassEditFromPreview(Map<String, dynamic> payload) async {
    await _service.sendMassEditApply(payload);
  }

  Future<void> applyScheduleShiftFromPreview(Map<String, dynamic> payload) async {
    await _service.sendScheduleShiftApply(payload);
  }

  void _handleConnectionState(ChatConnectionState value) {
    if (_isDisposed || !mounted) return;
    state = state.copyWith(connectionState: value);
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _eventSubscription?.cancel();
    _connectionSubscription?.cancel();
    _service.disconnect();
    if (mounted) {
      super.dispose();
    }
  }
}
