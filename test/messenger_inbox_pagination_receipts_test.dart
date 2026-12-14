import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/config/constants/route_names.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/screens/coach/coach_chat_screen.dart';
import 'package:workout_app/screens/messaging/messages_inbox_screen.dart';
import 'package:workout_app/screens/social/social_feed_screen.dart';
import 'package:workout_app/services/api_client.dart';
import 'package:workout_app/services/messaging_service.dart';
import 'package:workout_app/services/messaging_uuid.dart';
import 'package:workout_app/services/service_locator.dart' as sl;
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';
import 'package:workout_app/widgets/assistant_chat_host.dart';
import 'package:workout_app/widgets/instrument_surface.dart';
import 'package:workout_app/widgets/primary_app_bar.dart';

class _FakeWebSocketSink implements WebSocketSink {
  final List<dynamic> sentFrames = <dynamic>[];
  final Completer<void> _doneCompleter = Completer<void>();
  bool isClosed = false;

  @override
  void add(dynamic data) {
    sentFrames.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      sentFrames.add(item);
    }
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    isClosed = true;
    if (!_doneCompleter.isCompleted) {
      _doneCompleter.complete();
    }
  }

  @override
  Future<void> get done => _doneCompleter.future;
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel(this.uri);

  final Uri uri;
  final StreamController<dynamic> incomingController =
      StreamController<dynamic>.broadcast();
  final _FakeWebSocketSink fakeSink = _FakeWebSocketSink();

  @override
  Stream<dynamic> get stream => incomingController.stream;

  @override
  WebSocketSink get sink => fakeSink;

  @override
  int? get closeCode => fakeSink.isClosed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future<void>.value();

  void pushJson(Map<String, dynamic> frame) {
    if (!incomingController.isClosed) {
      incomingController.add(jsonEncode(frame));
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingApiClient extends Fake implements ApiClient {
  final List<(String, String, dynamic, Map<String, dynamic>?)> calls = [];
  dynamic nextGetResponse;
  dynamic nextPostResponse;

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    calls.add(('GET', endpoint, null, queryParams));
    return nextGetResponse;
  }

  @override
  Future<dynamic> post(
    String endpoint,
    dynamic data, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    calls.add(('POST', endpoint, data, queryParams));
    return nextPostResponse ?? <String, dynamic>{'ok': true};
  }

  @override
  Future<dynamic> delete(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    String? context,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    calls.add(('DELETE', endpoint, null, queryParams));
    return <String, dynamic>{'status': 'deleted'};
  }
}

class _FakeMessagingService extends MessagingService {
  _FakeMessagingService({
    this.channels = const <Map<String, dynamic>>[],
    this.pages = const <MessagingMessagesPage>[],
    required MessagingWebSocketChannelFactory wsChannelFactory,
  }) : super(
         ApiClient(),
         wsChannelFactory: wsChannelFactory,
         wsTokenProvider: () async => 'test-jwt',
       );

  final List<Map<String, dynamic>> channels;
  final List<MessagingMessagesPage> pages;
  final List<DateTime?> requestedBefores = <DateTime?>[];
  final List<(String messageId, String status)> ackCalls =
      <(String, String)>[];

  @override
  Future<List<Map<String, dynamic>>> getChannels({
    int limit = 20,
    String? cursor,
  }) async {
    return List<Map<String, dynamic>>.from(channels);
  }

  @override
  Future<MessagingMessagesPage> getChannelMessagesPage({
    required String channelId,
    int limit = 30,
    DateTime? before,
  }) async {
    requestedBefores.add(before);
    if (before == null) {
      return pages.isNotEmpty
          ? pages.first
          : const MessagingMessagesPage(messages: <Map<String, dynamic>>[]);
    }
    if (pages.length > 1) {
      return pages[1];
    }
    return const MessagingMessagesPage(
      messages: <Map<String, dynamic>>[],
      hasMore: false,
    );
  }

  @override
  Future<Map<String, dynamic>> acknowledgeMessage({
    required String messageId,
    required String status,
  }) async {
    ackCalls.add((messageId, status));
    return <String, dynamic>{
      'message_id': messageId,
      'status': status,
      'acknowledged_at': '2026-12-13T05:00:00Z',
    };
  }
}

Widget _wrapApp(
  Widget home, {
  required List<Override> overrides,
  double textScale = 1.0,
  RouteFactory? onGenerateRoute,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: onGenerateRoute,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('MessagesInboxScreen', () {
    testWidgets(
      'renders channel preview and tabular unread count at 320px @ 2.0x without overflow and opens CoachChatScreen',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        CoachChatScreenArgs? navigatedArgs;
        final fakeService = _FakeMessagingService(
          channels: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'chan-inbox-1',
              'type': 'direct',
              'name': null,
              'metadata': <String, dynamic>{
                'peer_display_name': 'Coach Maya Strength',
                'peer_user_id': 'coach_uid_1',
              },
              'updated_at': '2026-12-13T04:50:00Z',
              'last_message': <String, dynamic>{
                'id': 'msg-last-1',
                'sender_id': firebaseUidToUuid('coach_uid_1'),
                'content': 'Keep bar speed crisp on back-off sets today!',
                'kind': 'text',
                'created_at': '2026-12-13T04:50:00Z',
              },
              'unread_count': 3,
            },
          ],
          wsChannelFactory: (uri) => _FakeWebSocketChannel(uri),
        );

        await tester.pumpWidget(
          _wrapApp(
            const MessagesInboxScreen(currentUserId: 'athlete_uid_1'),
            overrides: [
              sl.messagingServiceProvider.overrideWithValue(fakeService),
            ],
            textScale: 2.0,
            onGenerateRoute: (settings) {
              if (settings.name == RouteNames.coachChat) {
                navigatedArgs = settings.arguments as CoachChatScreenArgs?;
                return MaterialPageRoute(
                  builder: (_) => const Scaffold(
                    body: Center(child: Text('COACH_CHAT_DESTINATION')),
                  ),
                  settings: settings,
                );
              }
              return null;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(AmbientScaffoldShell), findsOneWidget);
        expect(find.byType(PrimaryAppBar), findsOneWidget);
        expect(find.byType(AssistantChatHost), findsOneWidget);
        expect(find.byType(InstrumentSurface), findsWidgets);
        expect(find.byType(Card), findsNothing);

        final channelTile = find.byKey(
          const ValueKey('inbox_channel_chan-inbox-1'),
        );
        expect(channelTile, findsOneWidget);
        expect(tester.getSize(channelTile).height, greaterThanOrEqualTo(48));

        expect(find.text('Coach Maya Strength'), findsOneWidget);
        expect(
          find.text('Keep bar speed crisp on back-off sets today!'),
          findsOneWidget,
        );
        final unreadBadge = find.byKey(
          const ValueKey('inbox_unread_chan-inbox-1'),
        );
        expect(unreadBadge, findsOneWidget);
        expect(tester.widget<Text>(unreadBadge).data, equals('3'));

        await tester.tap(channelTile);
        await tester.pumpAndSettle();

        expect(find.text('COACH_CHAT_DESTINATION'), findsOneWidget);
        expect(navigatedArgs, isNotNull);
        expect(navigatedArgs!.channelId, equals('chan-inbox-1'));
        expect(navigatedArgs!.title, equals('Coach Maya Strength'));
        expect(navigatedArgs!.peerUserId, equals('coach_uid_1'));
      },
    );
  });

  group('SocialFeedScreen inbox entry orb', () {
    testWidgets(
      'exposes social_inbox_button alongside social_my_coaches_button at 320px @ 2.0x and navigates to MessagesInboxScreen',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapApp(
            const SocialFeedScreen(),
            overrides: [
              socialFeedProvider.overrideWith(
                (ref) async => <String, dynamic>{
                  'posts': <Map<String, dynamic>>[],
                  'authors': <String, dynamic>{},
                },
              ),
            ],
            textScale: 2.0,
            onGenerateRoute: (settings) {
              if (settings.name == RouteNames.messagesInbox) {
                return MaterialPageRoute(
                  builder: (_) => const Scaffold(
                    body: Center(child: Text('MESSAGES_INBOX_DESTINATION')),
                  ),
                );
              }
              return null;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final inboxBtn = find.byKey(const ValueKey('social_inbox_button'));
        final myCoachesBtn = find.byKey(
          const ValueKey('social_my_coaches_button'),
        );
        expect(inboxBtn, findsOneWidget);
        expect(myCoachesBtn, findsOneWidget);

        final inboxOrbSize = tester.getSize(
          find.ancestor(of: inboxBtn, matching: find.byType(DetachedGlassOrb)),
        );
        expect(inboxOrbSize.width, greaterThanOrEqualTo(48));
        expect(inboxOrbSize.height, greaterThanOrEqualTo(48));

        await tester.tap(inboxBtn);
        await tester.pumpAndSettle();
        expect(find.text('MESSAGES_INBOX_DESTINATION'), findsOneWidget);
      },
    );
  });

  group('CoachChatScreen pagination and read receipts', () {
    testWidgets(
      'loads older messages via before, sends deduplicated read acks for peer messages, and updates own message receipt icons live over WS',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final wsChannels = <_FakeWebSocketChannel>[];
        final athleteUuid = firebaseUidToUuid('athlete_uid_1');
        final coachUuid = firebaseUidToUuid('coach_uid_1');

        final fakeService = _FakeMessagingService(
          pages: <MessagingMessagesPage>[
            MessagingMessagesPage(
              messages: <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'm-1',
                  'channel_id': 'chan-505',
                  'sender_id': athleteUuid,
                  'content': 'Hit top single at RPE 8',
                  'kind': 'text',
                  'created_at': '2026-12-13T10:10:00Z',
                },
                <String, dynamic>{
                  'id': 'm-peer-1',
                  'channel_id': 'chan-505',
                  'sender_id': coachUuid,
                  'content': 'Nice work, log back-offs next',
                  'kind': 'text',
                  'created_at': '2026-12-13T10:05:00Z',
                },
              ],
              cursor: '2026-12-13T10:05:00Z',
              hasMore: true,
            ),
            MessagingMessagesPage(
              messages: <Map<String, dynamic>>[
                // Duplicate of m-peer-1 should be deduplicated cleanly
                <String, dynamic>{
                  'id': 'm-peer-1',
                  'channel_id': 'chan-505',
                  'sender_id': coachUuid,
                  'content': 'Nice work, log back-offs next',
                  'kind': 'text',
                  'created_at': '2026-12-13T10:05:00Z',
                },
                <String, dynamic>{
                  'id': 'm-older-1',
                  'channel_id': 'chan-505',
                  'sender_id': coachUuid,
                  'content': 'Warmup protocol: 3x5 empty bar',
                  'kind': 'text',
                  'created_at': '2026-12-13T09:50:00Z',
                },
              ],
              cursor: null,
              hasMore: false,
            ),
          ],
          wsChannelFactory: (uri) {
            final ch = _FakeWebSocketChannel(uri);
            wsChannels.add(ch);
            return ch;
          },
        );

        await tester.pumpWidget(
          _wrapApp(
            CoachChatScreen(
              args: CoachChatScreenArgs(
                channelId: 'chan-505',
                title: 'Coach Alex',
                peerUserId: 'coach_uid_1',
                peerDisplayName: 'Coach Alex',
                viewerRole: 'athlete',
                currentUserId: 'athlete_uid_1',
              ),
            ),
            overrides: [
              sl.messagingServiceProvider.overrideWithValue(fakeService),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Hit top single at RPE 8'), findsOneWidget);
        expect(find.text('Nice work, log back-offs next'), findsOneWidget);

        // Peer message triggered read ack once; own message did NOT trigger read ack
        expect(fakeService.ackCalls, equals(<(String, String)>[('m-peer-1', 'read')]));

        // Own message m-1 initially shows Icons.done
        final receiptFinder = find.byKey(const ValueKey('msg_receipt_m-1'));
        expect(receiptFinder, findsOneWidget);
        expect(tester.widget<Icon>(receiptFinder).icon, equals(Icons.done));

        // WS delivered event updates status while keeping Icons.done with Delivered label
        wsChannels.first.pushJson(<String, dynamic>{
          'type': 'delivered',
          'message_id': 'm-1',
          'user_id': coachUuid,
          'timestamp': '2026-12-13T10:10:05Z',
        });
        await tester.pump();
        await tester.pump();
        expect(tester.widget<Icon>(receiptFinder).icon, equals(Icons.done));
        expect(
          tester.widget<Icon>(receiptFinder).semanticLabel,
          equals('Delivered'),
        );

        // WS read event upgrades own message icon to Icons.done_all
        wsChannels.first.pushJson(<String, dynamic>{
          'type': 'read',
          'message_id': 'm-1',
          'user_id': coachUuid,
          'timestamp': '2026-12-13T10:10:12Z',
        });
        await tester.pump();
        await tester.pump();
        expect(tester.widget<Icon>(receiptFinder).icon, equals(Icons.done_all));
        expect(tester.widget<Icon>(receiptFinder).semanticLabel, equals('Read'));

        // Stale delivered event after read must NOT downgrade back to Icons.done
        wsChannels.first.pushJson(<String, dynamic>{
          'type': 'delivered',
          'message_id': 'm-1',
          'user_id': coachUuid,
          'timestamp': '2026-12-13T10:10:15Z',
        });
        await tester.pump();
        expect(tester.widget<Icon>(receiptFinder).icon, equals(Icons.done_all));

        // Load older button is visible (>= 48dp) and fetches page 2 using before cursor
        final loadOlderBtn = find.byKey(
          const ValueKey('chat_load_older_button'),
        );
        expect(loadOlderBtn, findsOneWidget);
        expect(tester.getSize(loadOlderBtn).height, greaterThanOrEqualTo(48));

        await tester.tap(loadOlderBtn);
        await tester.pumpAndSettle();

        expect(fakeService.requestedBefores.length, equals(2));
        expect(fakeService.requestedBefores[0], isNull);
        expect(
          fakeService.requestedBefores[1],
          equals(DateTime.utc(2026, 12, 13, 10, 5)),
        );
        expect(find.text('Warmup protocol: 3x5 empty bar'), findsOneWidget);
        expect(find.text('Nice work, log back-offs next'), findsOneWidget);
        expect(loadOlderBtn, findsNothing);

        // m-peer-1 was NOT acked a second time; m-older-1 WAS acked
        expect(
          fakeService.ackCalls,
          equals(<(String, String)>[
            ('m-peer-1', 'read'),
            ('m-older-1', 'read'),
          ]),
        );

        // Live incoming WS peer message also triggers read ack
        wsChannels.first.pushJson(<String, dynamic>{
          'type': 'message',
          'id': 'm-ws-peer-2',
          'message_id': 'm-ws-peer-2',
          'channel_id': 'chan-505',
          'sender_id': coachUuid,
          'content': 'Great session!',
          'kind': 'text',
          'created_at': '2026-12-13T10:12:00Z',
        });
        await tester.pump();
        await tester.pump();

        expect(find.text('Great session!'), findsOneWidget);
        expect(
          fakeService.ackCalls,
          equals(<(String, String)>[
            ('m-peer-1', 'read'),
            ('m-older-1', 'read'),
            ('m-ws-peer-2', 'read'),
          ]),
        );
      },
    );
  });

  group('MessagingService REST contracts', () {
    test('calls expected endpoints for getChannels, acknowledgeMessage, and push tokens', () async {
      final api = _RecordingApiClient();
      final service = MessagingService(api);

      api.nextGetResponse = <String, dynamic>{
        'channels': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'ch-1', 'unread_count': 2},
        ],
        'cursor': null,
        'has_more': false,
      };
      final channels = await service.getChannels(limit: 15, cursor: 'cur-1');
      expect(channels, hasLength(1));
      expect(api.calls.last.$1, equals('GET'));
      expect(api.calls.last.$2, equals(ApiConfig.messagingChannelsEndpoint));
      expect(api.calls.last.$4, equals(<String, dynamic>{'limit': '15', 'cursor': 'cur-1'}));

      api.nextPostResponse = <String, dynamic>{
        'message_id': 'msg-9',
        'status': 'read',
      };
      await service.acknowledgeMessage(messageId: 'msg-9', status: 'read');
      expect(api.calls.last.$1, equals('POST'));
      expect(
        api.calls.last.$2,
        equals(ApiConfig.messagingMessageAckEndpoint('msg-9')),
      );
      expect(api.calls.last.$3, equals(<String, dynamic>{'status': 'read'}));

      api.nextPostResponse = <String, dynamic>{
        'token': 'fcm-123',
        'platform': 'ios',
      };
      await service.registerPushToken(token: 'fcm-123', platform: 'ios');
      expect(api.calls.last.$1, equals('POST'));
      expect(api.calls.last.$2, equals(ApiConfig.messagingPushTokensEndpoint));
      expect(
        api.calls.last.$3,
        equals(<String, dynamic>{'token': 'fcm-123', 'platform': 'ios'}),
      );

      final deleted = await service.unregisterPushToken('fcm-123');
      expect(deleted, isTrue);
      expect(api.calls.last.$1, equals('DELETE'));
      expect(
        api.calls.last.$2,
        equals(ApiConfig.messagingPushTokenEndpoint('fcm-123')),
      );
    });
  });
}
