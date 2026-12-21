import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/messaging_service.dart';
import 'package:workout_app/services/messaging_uuid.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/src/widgets/snack_utils.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class CoachChatScreenArgs {
  final String channelId;
  final String title;
  final String? peerUserId;
  final String? peerDisplayName;
  final String viewerRole;
  final String? currentUserId;

  CoachChatScreenArgs({
    required this.channelId,
    required this.title,
    this.peerUserId,
    this.peerDisplayName,
    this.viewerRole = 'athlete',
    this.currentUserId,
  });
}

class CoachChatScreen extends ConsumerStatefulWidget {
  final CoachChatScreenArgs args;

  const CoachChatScreen({super.key, required this.args});

  @override
  ConsumerState<CoachChatScreen> createState() => _CoachChatScreenState();
}

class _CoachChatScreenState extends ConsumerState<CoachChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final List<Map<String, dynamic>> _messages = <Map<String, dynamic>>[];

  MessagingSocketSession? _socketSession;
  StreamSubscription<MessagingConnectionState>? _connectionSub;
  StreamSubscription<Map<String, dynamic>>? _messagesSub;
  StreamSubscription<Map<String, dynamic>>? _receiptsSub;
  StreamSubscription<String>? _errorsSub;

  MessagingConnectionState _connectionState =
      MessagingConnectionState.connecting;
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasMoreHistory = false;
  String? _historyCursor;
  DateTime? _oldestTimestamp;
  String? _loadError;
  bool _sending = false;
  late final Set<String> _mySenderIds;
  final Map<String, String> _receiptStatusByMessageId = <String, String>{};
  final Set<String> _acknowledgedPeerIds = <String>{};

  @override
  void initState() {
    super.initState();
    _mySenderIds = _resolveMySenderIds();
    _loadInitialMessages();
    _connectSocket();
  }

  @override
  void dispose() {
    _connectionSub?.cancel();
    _messagesSub?.cancel();
    _receiptsSub?.cancel();
    _errorsSub?.cancel();
    _socketSession?.dispose();
    _controller.dispose();
    super.dispose();
  }

  Set<String> _resolveMySenderIds() {
    String? uid = widget.args.currentUserId?.trim();
    if (uid == null || uid.isEmpty) {
      try {
        uid = FirebaseAuth.instance.currentUser?.uid.trim();
      } catch (_) {
        uid = null;
      }
    }
    if (uid == null || uid.isEmpty) {
      return const <String>{};
    }
    return <String>{
      uid.toLowerCase(),
      firebaseUidToUuid(uid).toLowerCase(),
    };
  }

  bool _isOwnMessage(String senderId) {
    if (_mySenderIds.isEmpty) return false;
    return _mySenderIds.contains(senderId.trim().toLowerCase());
  }

  String _resolvePeerDisplayName() {
    final peerId = widget.args.peerUserId?.trim();
    final peerName = widget.args.peerDisplayName?.trim();
    if (peerName != null && peerName.isNotEmpty && peerName != peerId) {
      return peerName;
    }
    final title = widget.args.title.trim();
    if (title.isNotEmpty && title != peerId) {
      return title;
    }
    return widget.args.viewerRole == 'coach' ? 'Athlete' : 'Coach';
  }

  String _resolveHeaderTitle() {
    final peerName = widget.args.peerDisplayName?.trim();
    if (peerName != null && peerName.isNotEmpty) {
      return peerName;
    }
    return widget.args.title;
  }

  String _resolveSenderLabel(bool isMine) {
    if (isMine) {
      return 'You';
    }
    return _resolvePeerDisplayName();
  }

  Map<String, dynamic> _normalizeMessage(Map<String, dynamic> raw) {
    final normalized = Map<String, dynamic>.from(raw);
    final id = (raw['id'] ?? raw['message_id'])?.toString() ?? '';
    if (id.isNotEmpty) {
      normalized['id'] = id;
      normalized['message_id'] = id;
    }
    final createdAt = (raw['created_at'] ?? raw['timestamp'])?.toString();
    if (createdAt != null && createdAt.isNotEmpty) {
      normalized['created_at'] = createdAt;
      normalized['timestamp'] = createdAt;
    }
    return normalized;
  }

  DateTime? _parseMessageTime(Map<String, dynamic> msg) {
    final raw = (msg['created_at'] ?? msg['timestamp'])?.toString();
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  void _mergeMessagesInPlace(Iterable<Map<String, dynamic>> incomingList) {
    for (final raw in incomingList) {
      final msg = _normalizeMessage(raw);
      final id = msg['id']?.toString() ?? '';
      if (id.isNotEmpty) {
        final existingIdx = _messages.indexWhere(
          (m) => (m['id'] ?? m['message_id'])?.toString() == id,
        );
        if (existingIdx >= 0) {
          _messages[existingIdx] = msg;
          continue;
        }
      }
      _messages.add(msg);
    }

    _messages.sort((a, b) {
      final timeA = _parseMessageTime(a);
      final timeB = _parseMessageTime(b);
      if (timeA == null && timeB == null) return 0;
      if (timeA == null) return 1;
      if (timeB == null) return -1;
      return timeB.compareTo(timeA);
    });

    DateTime? oldest;
    for (final msg in _messages) {
      final t = _parseMessageTime(msg);
      if (t != null && (oldest == null || t.isBefore(oldest))) {
        oldest = t;
      }
    }
    _oldestTimestamp = oldest;
  }

  void _acknowledgeUnreadPeerMessages(Iterable<Map<String, dynamic>> items) {
    final messaging = ref.read(sl.messagingServiceProvider);
    for (final raw in items) {
      final id = (raw['id'] ?? raw['message_id'])?.toString().trim() ?? '';
      if (id.isEmpty || _acknowledgedPeerIds.contains(id)) continue;
      final senderId = raw['sender_id']?.toString() ?? '';
      if (senderId.isEmpty || _isOwnMessage(senderId)) continue;
      _acknowledgedPeerIds.add(id);
      unawaited(_sendReadAck(messaging, id));
    }
  }

  Future<void> _sendReadAck(MessagingService messaging, String messageId) async {
    try {
      await messaging.acknowledgeMessage(messageId: messageId, status: 'read');
    } catch (_) {
      // Best-effort read receipt: never fail UI or leave unhandled async errors.
    }
  }

  void _applyReceiptEvent(Map<String, dynamic> event) {
    final type = event['type']?.toString();
    if (type != 'delivered' && type != 'read') return;
    final messageId =
        (event['message_id'] ?? event['id'])?.toString().trim() ?? '';
    if (messageId.isEmpty) return;

    final current = _receiptStatusByMessageId[messageId];
    if (current == 'read') return;
    if (current == type) return;

    setState(() {
      _receiptStatusByMessageId[messageId] = type!;
    });
  }

  Future<void> _loadInitialMessages({bool showSpinner = true}) async {
    if (showSpinner && mounted && _messages.isEmpty) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final messaging = ref.read(sl.messagingServiceProvider);
      final page = await messaging.getChannelMessagesPage(
        channelId: widget.args.channelId,
        limit: 30,
      );
      if (!mounted) return;
      setState(() {
        _mergeMessagesInPlace(page.messages);
        _hasMoreHistory = page.hasMore;
        _historyCursor = page.cursor;
        _loading = false;
        _loadError = null;
      });
      _acknowledgeUnreadPeerMessages(page.messages);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_messages.isEmpty) {
          _loadError = '$e';
        }
      });
    }
  }

  Future<void> _loadOlderMessages() async {
    if (_loadingOlder || !_hasMoreHistory) return;
    final before =
        (_historyCursor != null ? DateTime.tryParse(_historyCursor!)?.toUtc() : null) ??
        _oldestTimestamp;
    setState(() {
      _loadingOlder = true;
    });
    try {
      final messaging = ref.read(sl.messagingServiceProvider);
      final page = await messaging.getChannelMessagesPage(
        channelId: widget.args.channelId,
        limit: 30,
        before: before,
      );
      if (!mounted) return;
      setState(() {
        _mergeMessagesInPlace(page.messages);
        _hasMoreHistory = page.hasMore;
        _historyCursor = page.cursor;
        _loadingOlder = false;
      });
      _acknowledgeUnreadPeerMessages(page.messages);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingOlder = false;
      });
      showAppSnackBar(
        context,
        AppLocalizations.of(context).genericErrorWithDetails('$e'),
        isError: true,
      );
    }
  }

  void _connectSocket() {
    final messaging = ref.read(sl.messagingServiceProvider);
    final session = messaging.openChannelSocket(
      channelId: widget.args.channelId,
    );
    _socketSession = session;

    _connectionSub = session.connectionStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _connectionState = state;
      });
    });

    _messagesSub = session.messagesStream.listen((incoming) {
      if (!mounted) return;
      setState(() {
        _mergeMessagesInPlace(<Map<String, dynamic>>[incoming]);
        _loading = false;
        _loadError = null;
      });
      _acknowledgeUnreadPeerMessages(<Map<String, dynamic>>[incoming]);
    });

    _receiptsSub = session.receiptsStream.listen((event) {
      if (!mounted) return;
      _applyReceiptEvent(event);
    });

    _errorsSub = session.errorsStream.listen((_) {
      // Handled via connection status strip and REST fallback.
    });

    session.connect();
  }

  Future<Map<String, dynamic>> _buildChatContext() async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return <String, dynamic>{
      'v': 1,
      'app': 'WorkoutApp',
      'screen': 'coach_chat',
      'role': widget.args.viewerRole,
      'timestamp': nowIso,
      'entities': <String, dynamic>{
        'channel': {
          'id': widget.args.channelId,
          'title': _resolveHeaderTitle(),
          'type': 'coach_athlete',
          if (widget.args.peerUserId != null)
            'peer_user_id': widget.args.peerUserId,
        },
      },
    };
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) {
      return;
    }
    setState(() {
      _sending = true;
    });
    try {
      final sentOverWs = _socketSession?.sendMessage(text) ?? false;
      if (sentOverWs) {
        _controller.clear();
        InstrumentHaptics.instance.messageSent();
      } else {
        final messaging = ref.read(sl.messagingServiceProvider);
        final created = await messaging.sendTextMessage(
          channelId: widget.args.channelId,
          content: text,
        );
        _controller.clear();
        InstrumentHaptics.instance.messageSent();
        if (mounted) {
          setState(() {
            _mergeMessagesInPlace(<Map<String, dynamic>>[created]);
            _loading = false;
            _loadError = null;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          AppLocalizations.of(context).failedToSendError('$e'),
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  (String, Color) _connectionStatusMeta(
    AppLocalizations l10n,
    InstrumentTheme instrument,
    ColorScheme scheme,
  ) {
    return switch (_connectionState) {
      MessagingConnectionState.connected => (
        l10n.chatStatusConnected,
        instrument.successColor,
      ),
      MessagingConnectionState.connecting => (
        l10n.chatStatusConnecting,
        instrument.workingAura,
      ),
      MessagingConnectionState.reconnecting => (
        l10n.chatStatusReconnecting,
        instrument.moderateEffortColor,
      ),
      MessagingConnectionState.error => (
        l10n.chatStatusError,
        instrument.peakEffortColor,
      ),
      MessagingConnectionState.disconnected => (
        l10n.chatStatusDisconnected,
        scheme.onSurfaceVariant,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final env = ref.watch(activeTrainingEnvironmentProvider(null));
    final instrument = InstrumentTheme.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dims = UiDimensions.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: 0.70);
    final df = DateFormat('dd.MM HH:mm');
    final (statusLabel, statusColor) = _connectionStatusMeta(
      l10n,
      instrument,
      scheme,
    );
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final maxBubbleWidth = (viewportWidth * 0.80).clamp(180.0, 560.0);

    return AssistantChatHost(
      initialMessage:
          'Opening assistant from CoachChatScreen. Use v1 context to understand the current coach-athlete channel.',
      contextBuilder: _buildChatContext,
      builder: (context, openChat) {
        return AmbientScaffoldShell(
          environment: env,
          extendBody: false,
          appBar: PrimaryAppBar(
            title: _resolveHeaderTitle(),
            onTitleTap: openChat,
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: l10n.refresh,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => _loadInitialMessages(showSpinner: false),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.only(
                  top: AmbientScaffoldShell.topContentInset(context),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: dims.pagePadding,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: statusColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: InstrumentTheme.tabular(
                                InstrumentTheme.microLabel(
                                  context,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(height: 1, color: hairline),
                  ],
                ),
              ),
              Expanded(
                child: _buildMessagesBody(
                  context: context,
                  theme: theme,
                  scheme: scheme,
                  instrument: instrument,
                  dims: dims,
                  df: df,
                  maxBubbleWidth: maxBubbleWidth,
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? InstrumentPalette.obsidianDock.withValues(alpha: 0.94)
                      : scheme.surface.withValues(alpha: 0.96),
                  border: Border(top: BorderSide(color: hairline, width: 1.0)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      dims.pagePadding,
                      10,
                      dims.pagePadding,
                      10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            minLines: 1,
                            maxLines: 4,
                            decoration: InstrumentTheme.inputDecoration(
                              context,
                              hintText: l10n.typeMessageHint,
                              radius: 16,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Semantics(
                          button: true,
                          label: l10n.sendMessageTooltip,
                          child: InkWell(
                            onTap: _sending ? null : _sendMessage,
                            borderRadius: BorderRadius.circular(999),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: instrument.workingAura.withValues(
                                    alpha: 0.18,
                                  ),
                                  border: Border.all(
                                    color: instrument.workingAura.withValues(
                                      alpha: 0.70,
                                    ),
                                  ),
                                ),
                                child: Center(
                                  child: _sending
                                      ? SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                  instrument.workingAura,
                                                ),
                                          ),
                                        )
                                      : Icon(
                                          Icons.send_rounded,
                                          size: 20,
                                          color: instrument.workingAura,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMessagesBody({
    required BuildContext context,
    required ThemeData theme,
    required ColorScheme scheme,
    required InstrumentTheme instrument,
    required UiDimensions dims,
    required DateFormat df,
    required double maxBubbleWidth,
  }) {
    if (_loading && _messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _messages.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(dims.pagePadding),
          child: Text(
            AppLocalizations.of(
              context,
            ).genericErrorWithDetails(_loadError.toString()),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return Center(
        child: Text(
          AppLocalizations.of(context).coachChatNoMessagesYet,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final itemCount = _messages.length + (_hasMoreHistory ? 1 : 0);

    return ListView.separated(
      reverse: true,
      padding: EdgeInsets.fromLTRB(dims.pagePadding, 12, dims.pagePadding, 16),
      itemCount: itemCount,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (_hasMoreHistory && index == _messages.length) {
          return Center(
            child: InstrumentActionButton(
              key: const ValueKey('chat_load_older_button'),
              label: 'Load older',
              icon: Icons.history_rounded,
              variant: InstrumentActionVariant.secondary,
              loading: _loadingOlder,
              onPressed: _loadingOlder ? null : _loadOlderMessages,
            ),
          );
        }

        final msg = _messages[index];
        final msgId = (msg['id'] ?? msg['message_id'])?.toString() ?? '';
        final content = msg['content']?.toString() ?? '';
        final senderId = msg['sender_id']?.toString() ?? '';
        final isMine = _isOwnMessage(senderId);
        final senderLabel = _resolveSenderLabel(isMine);
        final createdAt = _parseMessageTime(msg);
        final formattedTime = createdAt != null
            ? df.format(createdAt.toLocal())
            : '';
        final metaLine = formattedTime.isNotEmpty
            ? '$senderLabel · $formattedTime'
            : senderLabel;
        final receiptStatus =
            _receiptStatusByMessageId[msgId] ?? msg['receipt_status']?.toString();

        return Align(
          alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxBubbleWidth),
            child: InstrumentSurface(
              tier: GlassTier.card,
              accentColor: isMine ? instrument.workingAura : null,
              borderRadius: BorderRadius.circular(18),
              padding: EdgeInsets.all(dims.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          metaLine,
                          softWrap: true,
                          style: InstrumentTheme.tabular(
                            InstrumentTheme.microLabel(
                              context,
                              color: isMine
                                  ? instrument.workingAura
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      if (isMine) ...[
                        const SizedBox(width: 6),
                        _buildReceiptIcon(
                          msgId: msgId,
                          receiptStatus: receiptStatus,
                          instrument: instrument,
                          scheme: scheme,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    content,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurface,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildReceiptIcon({
    required String msgId,
    required String? receiptStatus,
    required InstrumentTheme instrument,
    required ColorScheme scheme,
  }) {
    final isRead = receiptStatus == 'read';
    final isDelivered = receiptStatus == 'delivered';
    return Icon(
      isRead ? Icons.done_all : Icons.done,
      key: msgId.isNotEmpty ? ValueKey('msg_receipt_$msgId') : null,
      size: 14,
      color: isRead
          ? instrument.workingAura
          : isDelivered
              ? instrument.workingAura.withValues(alpha: 0.78)
              : scheme.onSurfaceVariant.withValues(alpha: 0.72),
      semanticLabel: isRead
          ? 'Read'
          : isDelivered
              ? 'Delivered'
              : 'Sent',
    );
  }
}
