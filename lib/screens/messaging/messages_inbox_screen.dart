import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/responsive.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/providers/ambient_environment_provider.dart';
import 'package:workout_app/screens/coach/coach_chat_screen.dart';
import 'package:workout_app/services/messaging_uuid.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_refresh_indicator.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/responsive_container.dart';

class MessagesInboxScreen extends ConsumerStatefulWidget {
  final String? currentUserId;

  const MessagesInboxScreen({super.key, this.currentUserId});

  @override
  ConsumerState<MessagesInboxScreen> createState() =>
      _MessagesInboxScreenState();
}

class _MessagesInboxScreenState extends ConsumerState<MessagesInboxScreen> {
  List<Map<String, dynamic>> _channels = const <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadChannels();
  }

  String? _resolveCurrentUserId() {
    final override = widget.currentUserId?.trim();
    if (override != null && override.isNotEmpty) {
      return override;
    }
    try {
      return FirebaseAuth.instance.currentUser?.uid.trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadChannels({bool showSpinner = true}) async {
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final messaging = ref.read(sl.messagingServiceProvider);
      final channels = await messaging.getChannels(limit: 20);
      if (!mounted) return;
      setState(() {
        _channels = channels;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  String _resolveChannelTitle(Map<String, dynamic> channel) {
    final name = channel['name']?.toString().trim();
    if (name != null && name.isNotEmpty) {
      return name;
    }
    final metadata = channel['metadata'];
    if (metadata is Map) {
      final peerDisplayName = metadata['peer_display_name']?.toString().trim();
      if (peerDisplayName != null && peerDisplayName.isNotEmpty) {
        return peerDisplayName;
      }
      final metaTitle = metadata['title']?.toString().trim();
      if (metaTitle != null && metaTitle.isNotEmpty) {
        return metaTitle;
      }
    }
    final peerName = channel['peer_display_name']?.toString().trim();
    if (peerName != null && peerName.isNotEmpty) {
      return peerName;
    }
    final type = channel['type']?.toString();
    return type == 'group' ? 'Group chat' : 'Direct chat';
  }

  String? _resolvePeerUserId(
    Map<String, dynamic> channel,
    String? currentUserId,
  ) {
    final metadata = channel['metadata'];
    if (metadata is Map) {
      final peer = metadata['peer_user_id']?.toString().trim();
      if (peer != null && peer.isNotEmpty) {
        return peer;
      }
    }
    final rawMembers = channel['members'];
    if (rawMembers is List) {
      final myIds = <String>{
        if (currentUserId != null && currentUserId.isNotEmpty) ...[
          currentUserId.toLowerCase(),
          firebaseUidToUuid(currentUserId).toLowerCase(),
        ],
      };
      for (final item in rawMembers) {
        if (item is Map) {
          final uid = item['user_id']?.toString().trim();
          if (uid != null &&
              uid.isNotEmpty &&
              !myIds.contains(uid.toLowerCase())) {
            return uid;
          }
        }
      }
    }
    return null;
  }

  DateTime? _resolveChannelTimestamp(Map<String, dynamic> channel) {
    final lastMessage = channel['last_message'];
    if (lastMessage is Map) {
      final raw = lastMessage['created_at']?.toString();
      if (raw != null && raw.isNotEmpty) {
        final parsed = DateTime.tryParse(raw)?.toUtc();
        if (parsed != null) return parsed;
      }
    }
    final updated = channel['updated_at']?.toString();
    if (updated != null && updated.isNotEmpty) {
      return DateTime.tryParse(updated)?.toUtc();
    }
    return null;
  }

  String _resolvePreviewText(Map<String, dynamic> channel) {
    final lastMessage = channel['last_message'];
    if (lastMessage is Map) {
      final content = lastMessage['content']?.toString().trim();
      if (content != null && content.isNotEmpty) {
        return content;
      }
    }
    return 'No messages yet';
  }

  int _resolveUnreadCount(Map<String, dynamic> channel) {
    final raw = channel['unread_count'];
    if (raw is int) return raw < 0 ? 0 : raw;
    if (raw is num) return raw < 0 ? 0 : raw.toInt();
    return int.tryParse(raw?.toString() ?? '') ?? 0;
  }

  Future<Map<String, dynamic>> _buildInboxContext() async {
    return <String, dynamic>{
      'v': 1,
      'app': 'WorkoutApp',
      'screen': 'messages_inbox',
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'entities': <String, dynamic>{
        'channel_count': _channels.length,
      },
    };
  }

  Future<void> _openChannel(Map<String, dynamic> channel) async {
    final channelId = channel['id']?.toString() ?? '';
    if (channelId.isEmpty) return;
    final title = _resolveChannelTitle(channel);
    final currentUserId = _resolveCurrentUserId();
    final peerUserId = _resolvePeerUserId(channel, currentUserId);

    await Navigator.of(context).pushNamed(
      RouteNames.coachChat,
      arguments: CoachChatScreenArgs(
        channelId: channelId,
        title: title,
        peerUserId: peerUserId,
        peerDisplayName: title,
        currentUserId: currentUserId,
      ),
    );
    if (mounted) {
      await _loadChannels(showSpinner: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final env = ref.watch(activeTrainingEnvironmentProvider(null));
    final instrument = InstrumentTheme.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dims = UiDimensions.of(context);
    final l10n = AppLocalizations.of(context);
    final df = DateFormat('dd.MM HH:mm');

    return AssistantChatHost(
      initialMessage:
          'Opening assistant from MessagesInboxScreen. Summarize unread threads or help reply.',
      contextBuilder: _buildInboxContext,
      builder: (context, openChat) {
        return AmbientScaffoldShell(
          environment: env,
          appBar: PrimaryAppBar(
            title: 'Messages',
            onTitleTap: openChat,
            actions: [
              IconButton(
                key: const ValueKey('inbox_refresh_button'),
                icon: const Icon(Icons.refresh),
                tooltip: l10n.refresh,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => _loadChannels(showSpinner: false),
              ),
            ],
          ),
          body: _buildBody(
            context: context,
            theme: theme,
            scheme: scheme,
            instrument: instrument,
            dims: dims,
            l10n: l10n,
            df: df,
          ),
        );
      },
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required ThemeData theme,
    required ColorScheme scheme,
    required InstrumentTheme instrument,
    required UiDimensions dims,
    required AppLocalizations l10n,
    required DateFormat df,
  }) {
    if (_loading && _channels.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null && _channels.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(dims.pagePadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.genericErrorWithDetails(_error!),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              InstrumentActionButton(
                label: l10n.refresh,
                icon: Icons.refresh,
                variant: InstrumentActionVariant.secondary,
                onPressed: () => _loadChannels(showSpinner: true),
              ),
            ],
          ),
        ),
      );
    }

    return InstrumentRefreshIndicator(
      onRefresh: () => _loadChannels(showSpinner: false),
      child: ResponsiveContainer(
        maxWidth: Breakpoints.maxContentWidthNarrow,
        child: _channels.isEmpty
            ? ListView(
                physics: InstrumentRefreshIndicator.scrollPhysics,
                padding: EdgeInsets.fromLTRB(
                  dims.pagePadding,
                  AmbientScaffoldShell.topContentInset(context) + 32,
                  dims.pagePadding,
                  AmbientScaffoldShell.bottomContentInset(context),
                ),
                children: [
                  Center(
                    child: Text(
                      l10n.coachChatNoMessagesYet,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              )
            : ListView.separated(
                physics: InstrumentRefreshIndicator.scrollPhysics,
                padding: EdgeInsets.fromLTRB(
                  dims.pagePadding,
                  AmbientScaffoldShell.topContentInset(context),
                  dims.pagePadding,
                  AmbientScaffoldShell.bottomContentInset(context),
                ),
                itemCount: _channels.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final channel = _channels[index];
                  final channelId = channel['id']?.toString() ?? 'ch-$index';
                  final title = _resolveChannelTitle(channel);
                  final preview = _resolvePreviewText(channel);
                  final unreadCount = _resolveUnreadCount(channel);
                  final timestamp = _resolveChannelTimestamp(channel);
                  final formattedTime = timestamp != null
                      ? df.format(timestamp.toLocal())
                      : '';

                  return InstrumentSurface(
                    key: ValueKey('inbox_channel_$channelId'),
                    tier: GlassTier.card,
                    accentColor: unreadCount > 0
                        ? instrument.workingAura
                        : null,
                    constraints: const BoxConstraints(minHeight: 72),
                    padding: EdgeInsets.all(dims.cardPadding),
                    onTap: () => _openChannel(channel),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: scheme.onSurface,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (unreadCount > 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: instrument.workingAura,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$unreadCount',
                                  key: ValueKey('inbox_unread_$channelId'),
                                  maxLines: 1,
                                  style: InstrumentTheme.tabular(
                                    theme.textTheme.labelSmall?.copyWith(
                                          color: InstrumentTheme.onAccentColor(
                                            instrument.workingAura,
                                          ),
                                          fontWeight: FontWeight.w700,
                                        ) ??
                                        TextStyle(
                                          color: InstrumentTheme.onAccentColor(
                                            instrument.workingAura,
                                          ),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (formattedTime.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            formattedTime,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: InstrumentTheme.tabular(
                              InstrumentTheme.microLabel(
                                context,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: unreadCount > 0
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
