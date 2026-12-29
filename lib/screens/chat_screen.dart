import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/config/theme/ui_dimensions.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/screens/subscriptions/paywall_screen.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/services/subscriptions_service.dart';
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_modal.dart';
import 'package:workout_app/widgets/instrument_surface.dart';

import '../models/chat_message.dart';
import '../providers/chat_provider.dart';
import '../services/chat_service.dart';
import '../widgets/chat_tools/tool_widget_factory.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, this.embedded = false, this.transparentBackground = false});



  final bool embedded;



  final bool transparentBackground;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatCommand {
  const _ChatCommand({
    required this.trigger,
    required this.keyword,
    required this.display,
    required this.title,
    required this.description,
    required this.icon,
  });

  final String trigger;
  final String keyword;
  final String display;
  final String title;
  final String description;
  final IconData icon;
}

class _CommandTriggerInfo {
  const _CommandTriggerInfo({
    required this.trigger,
    required this.startIndex,
    required this.endIndex,
    required this.query,
  });

  final String trigger;
  final int startIndex;
  final int endIndex;
  final String query;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _CommandTriggerInfo &&
        other.trigger == trigger &&
        other.startIndex == startIndex &&
        other.endIndex == endIndex &&
        other.query == query;
  }

  @override
  int get hashCode => Object.hash(trigger, startIndex, endIndex, query);
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  _ChatScreenState();

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();

  _CommandTriggerInfo? _activeTrigger;

  List<_ChatCommand> _availableCommands(AppLocalizations l10n) => [
    _ChatCommand(
      trigger: '@',
      keyword: 'fsm_plan_generator',
      display: '@fsm_plan_generator',
      title: l10n.chatPlanGenTitle,
      description: l10n.chatPlanGenDesc,
      icon: Icons.auto_awesome_motion_rounded,
    ),
    _ChatCommand(
      trigger: '/',
      keyword: 'mass_edit',
      display: '/mass_edit',
      title: l10n.massEditLabel,
      description: l10n.chatMassEditDesc,
      icon: Icons.edit_note_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_handleInputChanged);
  }

  @override
  void dispose() {
    _inputController.removeListener(_handleInputChanged);
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatControllerProvider);
    final l10n = AppLocalizations.of(context);
    final connectionLabel = _mapConnectionLabel(chatState.connectionState, l10n);
    final canSend = chatState.connectionState == ChatConnectionState.connected ||
        chatState.connectionState == ChatConnectionState.reconnecting;


    ref.listen<ChatState>(
      chatControllerProvider,
      (previous, next) {
        if (!mounted) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final previousError = previous?.errorMessage;
          if (next.errorMessage != null && next.errorMessage != previousError) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(next.errorMessage!),
                action: next.isAiQuotaExceeded
                    ? SnackBarAction(
                        label: 'Upgrade',
                        onPressed: () {
                          PaywallScreen.show(
                            context,
                            initialTier: PaywallTier.aiSubscribe,
                            trigger: 'ai_quota',
                            reasonMessage: next.errorMessage,
                          );
                        },
                      )
                    : null,
              ),
            );
          }
          final previousLength = previous?.messages.length ?? 0;
          if (next.messages.length != previousLength) {
            _scrollToBottom();
          }
        });
      },
    );


    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.transparentBackground)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: _ConnectionBanner(
              label: connectionLabel,
              state: chatState.connectionState,
              sessionId: chatState.sessionId,
            ),
          ),
        if (chatState.messages.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              UiDimensions.of(context).pagePadding,
              4,
              UiDimensions.of(context).pagePadding,
              4,
            ),
            child: _buildHistoryActionsRow(chatState.messages.length),
          ),
        if (chatState.lastMassEditResult != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: ToolWidgetFactory(payload: chatState.lastMassEditResult!),
          ),
        Expanded(
          child: Container(
            decoration: widget.transparentBackground
                ? null
                : BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                  ),
            child: _buildMessageList(chatState.messages, canSend: canSend),
          ),
        ),
        if (chatState.isTyping)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: UiDimensions.of(context).pagePadding, vertical: 8),
            child: _TypingIndicator(sessionId: chatState.sessionId),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(UiDimensions.of(context).pagePadding, 8, UiDimensions.of(context).pagePadding, UiDimensions.of(context).cardPadding),
          child: _buildInputArea(canSend),
        ),
      ],
    );

    if (widget.embedded) {
      return SafeArea(
        top: false,
        bottom: false,
        child: content,
      );
    }

    return AssistantChatHost(
      builder: (context, openChat) {
        return AmbientScaffoldShell(
          appBar: PrimaryAppBar(
            title: AppLocalizations.of(context).chatAssistantTitle,
            onTitleTap: openChat,
          ),
          body: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(
                top: AmbientScaffoldShell.topContentInset(context, extra: 0),
              ),
              child: content,
            ),
          ),
        );
      },
    );
  }

  Widget _buildHistoryActionsRow(int messageCount) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.chatConversationCount(messageCount.toString()),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: InstrumentTheme.tabular(
              InstrumentTheme.microLabel(
                context,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            key: const ValueKey('chat_clear_history_button'),
            tooltip: l10n.chatClearHistoryTooltip,
            style: IconButton.styleFrom(
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            icon: Icon(
              Icons.delete_sweep_outlined,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
            onPressed: () {
              ref.read(chatControllerProvider.notifier).clearHistory();
              InstrumentHaptics.instance.itemDeleted();
            },
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState({required bool canSend}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final instrument = InstrumentTheme.of(context);
    final dimensions = UiDimensions.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hairline =
        (isDark ? instrument.hairlineBorder : scheme.outlineVariant)
            .withValues(alpha: isDark ? 0.85 : 0.55);
    final l10n = AppLocalizations.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(dimensions.pagePadding),
        child: InstrumentSurface(
          key: const ValueKey('chat_empty_welcome_card'),
          tier: GlassTier.card,
          accentColor: instrument.workingAura,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.chatAiAssistantEyebrow,
                      style: InstrumentTheme.microLabel(
                        context,
                        color: instrument.workingAura,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.chatAssistantTitle,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.chatEmptyPromptSubtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: hairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    InstrumentSelectablePill(
                      key: const ValueKey('chat_quick_prompt_plan'),
                      label: l10n.chatQuickPromptAnalyzePlan,
                      icon: Icons.insights_rounded,
                      selected: false,
                      bordered: false,
                      accentColor: instrument.workingAura,
                      onTap: () => _handleQuickPrompt(
                        l10n.chatQuickPromptAnalyzePlan,
                        sendImmediately: canSend,
                      ),
                    ),
                    InstrumentSelectablePill(
                      key: const ValueKey('chat_quick_prompt_mass_edit'),
                      label: '/mass_edit',
                      icon: Icons.edit_note_rounded,
                      selected: false,
                      bordered: false,
                      accentColor: instrument.workingAura,
                      onTap: () => _handleQuickPrompt(
                        '/mass_edit ',
                        sendImmediately: false,
                      ),
                    ),
                    InstrumentSelectablePill(
                      key: const ValueKey('chat_quick_prompt_generator'),
                      label: '@fsm_plan_generator',
                      icon: Icons.auto_awesome_motion_rounded,
                      selected: false,
                      bordered: false,
                      accentColor: instrument.workingAura,
                      onTap: () => _handleQuickPrompt(
                        '@fsm_plan_generator ',
                        sendImmediately: false,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handleQuickPrompt(String prompt, {required bool sendImmediately}) {
    if (sendImmediately) {
      ref.read(chatControllerProvider.notifier).sendMessage(prompt.trim());
      InstrumentHaptics.instance.messageSent();
      _inputController.clear();
      setState(() {
        _activeTrigger = null;
      });
      return;
    }

    _inputController.value = TextEditingValue(
      text: prompt,
      selection: TextSelection.collapsed(offset: prompt.length),
    );
    _inputFocusNode.requestFocus();
  }

  Widget _buildMessageList(List<ChatMessage> messages, {required bool canSend}) {
  final dimensions = UiDimensions.of(context);
  if (messages.isEmpty) {
    return _buildEmptyState(canSend: canSend);
  }

  final bool transparent = widget.transparentBackground;

  return ListView.builder(
    controller: _scrollController,
    padding: EdgeInsets.symmetric(
      horizontal: dimensions.pagePadding,
      vertical: transparent ? dimensions.sectionGap : dimensions.cardPadding,
    ),
    itemCount: messages.length,
    itemBuilder: (context, index) {
      final message = messages[index];
      final isUser = message.role == ChatRole.user;
      return Padding(
        key: ValueKey('${message.id}_$index'),
        padding: EdgeInsets.only(bottom: dimensions.rowGap),
        child: Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.8,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isUser
                    ? (transparent
                        ? Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.92)
                        : Theme.of(context).colorScheme.primary)
                    : (transparent
                        ? Theme.of(context)
                            .colorScheme
                            .surfaceContainerLow
                            .withValues(alpha: 0.96)
                        : Theme.of(context).colorScheme.surfaceContainerLow),
                border: isUser
                    ? null
                    : Border.all(
                        color: Theme.of(context)
                            .colorScheme
                            .outlineVariant
                            .withValues(alpha: 0.45),
                      ),
                borderRadius: BorderRadius.circular(20).copyWith(
                  bottomLeft: const Radius.circular(10),
                  bottomRight: const Radius.circular(10),
                  topLeft: Radius.circular(isUser ? 20 : 10),
                  topRight: Radius.circular(isUser ? 10 : 20),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Column(
                  crossAxisAlignment:
                      isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    Text(
                      message.content,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isUser
                                ? Theme.of(context).colorScheme.onPrimary
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatTimestamp(message.timestamp),
                      style: InstrumentTheme.tabular(
                        (Theme.of(context).textTheme.labelSmall ??
                                const TextStyle(fontSize: 11))
                            .copyWith(
                          color: (isUser
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : Theme.of(context).colorScheme.onSurface)
                              .withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

  Widget _buildInputArea(bool canSend) {
    final transparent = widget.transparentBackground;
    final suggestions = _buildCommandSuggestions();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final inputRow = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: transparent
              ? InstrumentSurface(
                  tier: GlassTier.card,
                  borderRadius: const BorderRadius.all(Radius.circular(22)),
                  child: TextField(
                    controller: _inputController,
                    focusNode: _inputFocusNode,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                    ),
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _handleSend(),
                    decoration: InputDecoration(
                      hintText: AppLocalizations.of(context).chatInputHint,
                      hintStyle: TextStyle(color: colors.onSurfaceVariant),
                      filled: false,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                )
              : TextField(
                  controller: _inputController,
                  focusNode: _inputFocusNode,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _handleSend(),
                  decoration: InstrumentTheme.inputDecoration(
                    context,
                    hintText: AppLocalizations.of(context).chatInputHint,
                    radius: 16,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                ),
        ),
        SizedBox(width: transparent ? 10 : 8),
        SizedBox(
          width: 48,
          height: 48,
          child: transparent
              ? IconButton.filled(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: const Icon(Icons.send_rounded),
                  onPressed: canSend ? _handleSend : null,
                  tooltip: canSend
                      ? AppLocalizations.of(context).chatSendTooltip
                      : AppLocalizations.of(context).chatNoConnectionTooltip,
                )
              : IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: const Icon(Icons.send_rounded),
                  onPressed: canSend ? _handleSend : null,
                  color: colors.primary,
                  tooltip: canSend
                      ? AppLocalizations.of(context).chatSendTooltip
                      : AppLocalizations.of(context).chatNoConnectionTooltip,
                ),
        ),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (suggestions != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: suggestions,
          ),
        inputRow,
      ],
    );
  }

  void _handleSend() {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    ref.read(chatControllerProvider.notifier).sendMessage(text);
    InstrumentHaptics.instance.messageSent();
    _inputController.clear();
    setState(() {
      _activeTrigger = null;
    });
  }

void _scrollToBottom() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_scrollController.hasClients || !_scrollController.position.hasContentDimensions) return;


    if (_scrollController.position.maxScrollExtent > 0 &&
        _scrollController.position.maxScrollExtent.isFinite) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  });
}

  String _formatTimestamp(DateTime timestamp) {
    final local = timestamp.toLocal();
    final time = TimeOfDay.fromDateTime(local);
    final hours = time.hour.toString().padLeft(2, '0');
    final minutes = time.minute.toString().padLeft(2, '0');
    return '$hours:$minutes';
  }

  String _mapConnectionLabel(ChatConnectionState state, AppLocalizations l10n) {
    switch (state) {
      case ChatConnectionState.connected:
        return l10n.chatStatusConnected;
      case ChatConnectionState.connecting:
        return l10n.chatStatusConnecting;
      case ChatConnectionState.reconnecting:
        return l10n.chatStatusReconnecting;
      case ChatConnectionState.error:
        return l10n.chatStatusError;
      case ChatConnectionState.disconnected:
        return l10n.chatStatusDisconnected;
    }
  }

  void _handleInputChanged() {
    final nextTrigger = _detectCommandTrigger();
    if (nextTrigger == _activeTrigger) return;
    if (mounted) {
      setState(() {
        _activeTrigger = nextTrigger;
      });
    }
  }

  _CommandTriggerInfo? _detectCommandTrigger() {
    final value = _inputController.value;
    final text = value.text;
    if (text.isEmpty) return null;

    final cursorIndex = value.selection.baseOffset;
    if (cursorIndex < 0 || cursorIndex > text.length) {
      return null;
    }

    var start = cursorIndex;
    while (start > 0 && !_isWhitespace(text[start - 1])) {
      start--;
    }

    if (start >= text.length) {
      return null;
    }

    final triggerChar = text[start];
    if (triggerChar != '@' && triggerChar != '/') {
      return null;
    }

    if (start > 0 && !_isWhitespace(text[start - 1])) {
      return null;
    }

    var end = cursorIndex;
    while (end < text.length && !_isWhitespace(text[end])) {
      end++;
    }

    final query = text.substring(start + 1, cursorIndex).toLowerCase();
    return _CommandTriggerInfo(
      trigger: triggerChar,
      startIndex: start,
      endIndex: end,
      query: query,
    );
  }

  Widget? _buildCommandSuggestions() {
    if (_activeTrigger == null || !_inputFocusNode.hasFocus) {
      return null;
    }

    final commands = _filteredCommands;
    if (commands.isEmpty) {
      return null;
    }

    final theme = Theme.of(context);
    final dividerColor = theme.dividerColor.withValues(alpha: 0.2);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 200),
      child: Material(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        color: theme.colorScheme.surface,
        child: ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: commands.length,
          itemBuilder: (context, index) {
            final command = commands[index];
            return ListTile(
              dense: true,
              leading: Icon(command.icon, color: theme.colorScheme.primary),
              title: Text(
                command.title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              subtitle: Text(
                '${command.display} — ${command.description}',
                style: theme.textTheme.bodySmall,
              ),
              onTap: () => _handleCommandSelected(command),
            );
          },
          separatorBuilder: (_, __) => Divider(height: 1, color: dividerColor),
        ),
      ),
    );
  }

  List<_ChatCommand> get _filteredCommands {
    final trigger = _activeTrigger;
    if (trigger == null) {
      return const [];
    }

    final query = trigger.query.toLowerCase();

    final chatState = ref.watch(chatControllerProvider);
    final contextPayload = chatState.contextPayload;
    final Map<String, dynamic> autocomplete =
        (contextPayload != null && contextPayload['autocomplete'] is Map<String, dynamic>)
            ? contextPayload['autocomplete'] as Map<String, dynamic>
            : const {};
    final List<dynamic> workoutItems =
        autocomplete['workouts'] is List ? autocomplete['workouts'] as List<dynamic> : const [];
    final List<dynamic> exerciseItems =
        autocomplete['exercises'] is List ? autocomplete['exercises'] as List<dynamic> : const [];

    final l10n = AppLocalizations.of(context);
    final List<_ChatCommand> base = _availableCommands(l10n)
        .where((command) => command.trigger == trigger.trigger)
        .toList();

    final List<_ChatCommand> dsl = <_ChatCommand>[];
    if (trigger.trigger == '/') {
      for (final item in workoutItems) {
        if (item is! Map<String, dynamic>) continue;
        final alias = item['alias']?.toString() ?? '';
        if (alias.isEmpty) continue;
        final name = item['name']?.toString() ?? '';
        final keyword = alias.substring(1);
        final aliasLower = alias.toLowerCase();
        final keywordLower = keyword.toLowerCase();
        if (query.isNotEmpty &&
            !aliasLower.contains(query) &&
            !keywordLower.contains(query) &&
            !name.toLowerCase().contains(query)) {
          continue;
        }
        final title = name.isNotEmpty ? '$alias — $name' : alias;
        dsl.add(
          _ChatCommand(
            trigger: '/',
            keyword: keyword,
            display: alias,
            title: title,
            description: AppLocalizations.of(context).chatWorkoutLinkDesc,
            icon: Icons.fitness_center_rounded,
          ),
        );
      }

      for (final item in exerciseItems) {
        if (item is! Map<String, dynamic>) continue;
        final alias = item['alias']?.toString() ?? '';
        if (alias.isEmpty) continue;
        final name = item['name']?.toString() ?? '';
        final keyword = alias.substring(1);
        final aliasLower = alias.toLowerCase();
        final keywordLower = keyword.toLowerCase();
        if (query.isNotEmpty &&
            !aliasLower.contains(query) &&
            !keywordLower.contains(query) &&
            !name.toLowerCase().contains(query)) {
          continue;
        }
        final title = name.isNotEmpty ? '$alias — $name' : alias;
        dsl.add(
          _ChatCommand(
            trigger: '/',
            keyword: keyword,
            display: alias,
            title: title,
            description: AppLocalizations.of(context).chatExerciseLinkDesc,
            icon: Icons.fitness_center_outlined,
          ),
        );
      }
    }

    var all = <_ChatCommand>[...base, ...dsl];
    if (query.isEmpty) {
      return all;
    }

    all = all
        .where(
          (command) => command.keyword.toLowerCase().contains(query) ||
              command.display.toLowerCase().contains(query) ||
              command.title.toLowerCase().contains(query),
        )
        .toList();

    return all;
  }

  void _handleCommandSelected(_ChatCommand command) {
    final trigger = _activeTrigger;
    if (trigger == null) {
      return;
    }

    final text = _inputController.text;
    final safeEnd = trigger.endIndex.clamp(0, text.length);
    final safeStart = trigger.startIndex.clamp(0, safeEnd);
    final insertion = '${command.display} ';

    final newText = text.replaceRange(safeStart, safeEnd, insertion);
    final cursorPosition = safeStart + command.display.length + 1;

    _inputController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursorPosition),
    );

    setState(() {
      _activeTrigger = null;
    });
  }

  bool _isWhitespace(String character) {
    return character.trim().isEmpty;
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({
    required this.label,
    required this.state,
    required this.sessionId,
  });

  final String label;
  final ChatConnectionState state;
  final String? sessionId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    Color background;
    Color foreground;
    switch (state) {
      case ChatConnectionState.connected:
        background = colorScheme.primary.withValues(alpha: 0.15);
        foreground = colorScheme.primary;
        break;
      case ChatConnectionState.connecting:
      case ChatConnectionState.reconnecting:
        background = colorScheme.secondary.withValues(alpha: 0.15);
        foreground = colorScheme.secondary;
        break;
      case ChatConnectionState.error:
        background = theme.colorScheme.errorContainer;
        foreground = theme.colorScheme.onErrorContainer;
        break;
      case ChatConnectionState.disconnected:
        background = colorScheme.surfaceContainerHighest;
        foreground = colorScheme.onSurfaceVariant;
        break;
    }

    final Widget statusHeader = Row(
      children: [
        Icon(
          _iconForState(state),
          color: foreground,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(color: foreground),
              ),
              if (sessionId != null && sessionId!.isNotEmpty)
                Text(
                  AppLocalizations.of(context).chatSessionLabel(sessionId!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground.withValues(alpha: 0.8),
                  ),
                ),
            ],
          ),
        ),
        if (state == ChatConnectionState.reconnecting ||
            state == ChatConnectionState.connecting) ...[
          const SizedBox(width: 8),
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(foreground),
            ),
          ),
        ],
      ],
    );

    final bool showRetry = state == ChatConnectionState.error ||
        state == ChatConnectionState.disconnected;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final retryWidget = Consumer(
            builder: (context, ref, _) => TextButton.icon(
              onPressed: () {
                ref.read(chatControllerProvider.notifier).reconnect();
              },
              icon: const Icon(Icons.refresh),
              label: Text(AppLocalizations.of(context).retry),
              style: TextButton.styleFrom(
                foregroundColor: foreground,
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            ),
          );

          if (showRetry && constraints.maxWidth < 340) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                statusHeader,
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: retryWidget,
                ),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: statusHeader),
              if (showRetry) ...[
                const SizedBox(width: 8),
                retryWidget,
              ],
            ],
          );
        },
      ),
    );
  }

  static IconData _iconForState(ChatConnectionState state) {
    switch (state) {
      case ChatConnectionState.connected:
        return Icons.check_circle_rounded;
      case ChatConnectionState.connecting:
      case ChatConnectionState.reconnecting:
        return Icons.sync_rounded;
      case ChatConnectionState.error:
        return Icons.error_outline_rounded;
      case ChatConnectionState.disconnected:
        return Icons.offline_bolt_outlined;
    }
  }
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator({required this.sessionId});

  final String? sessionId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        const SizedBox(width: 4),
        const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            AppLocalizations.of(context).chatTypingStatus(
              sessionId?.isNotEmpty == true
                  ? AppLocalizations.of(context).chatTypingSessionSuffix(
                      sessionId!,
                    )
                  : '',
            ),
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
