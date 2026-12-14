import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:workout_app/config/theme/app_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/screens/coach/coach_chat_screen.dart';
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

  Future<void> closeFromServer() async {
    if (!incomingController.isClosed) {
      await incomingController.close();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMessagingService extends MessagingService {
  _FakeMessagingService({
    required this.initialMessages,
    required MessagingWebSocketChannelFactory wsChannelFactory,
    this.onSendTextMessage,
  }) : super(
         ApiClient(),
         wsChannelFactory: wsChannelFactory,
         wsTokenProvider: () async => 'test-firebase-jwt',
       );

  final List<Map<String, dynamic>> initialMessages;
  final Future<Map<String, dynamic>> Function(String channelId, String content)?
  onSendTextMessage;

  int getChannelMessagesCalls = 0;
  final List<String> restSentContents = <String>[];

  @override
  Future<List<Map<String, dynamic>>> getChannelMessages({
    required String channelId,
    int limit = 50,
    DateTime? before,
  }) async {
    getChannelMessagesCalls++;
    return List<Map<String, dynamic>>.from(initialMessages);
  }

  @override
  Future<Map<String, dynamic>> sendTextMessage({
    required String channelId,
    required String content,
    String? workoutId,
  }) async {
    restSentContents.add(content);
    if (onSendTextMessage != null) {
      return onSendTextMessage!(channelId, content);
    }
    return <String, dynamic>{
      'id': 'rest-msg-${restSentContents.length}',
      'channel_id': channelId,
      'sender_id': firebaseUidToUuid('athlete_uid_1'),
      'content': content,
      'kind': 'text',
      'created_at': '2026-12-12T10:30:00Z',
    };
  }
}

Widget _wrapTestApp(
  Widget home, {
  required List<Override> overrides,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.darkTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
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
  group('firebaseUidToUuid RFC 4122 UUIDv5 parity', () {
    test('matches Python messaging-service/utils.py test vectors byte-for-byte', () {
      const vectors = <String, String>{
        'firebase_athlete_1': 'e306dfaa-fc4a-5b9c-83f8-65bffae737ff',
        'coach_uid_1': '7f8ca0f0-ec0d-5a95-8ba0-4c2f0235d09c',
        'athlete_uid_1': '3934fa36-b773-591e-8784-8468c752dbc5',
        'user-1': '41584aff-3f7a-59ee-a5c6-97b9630403c8',
        '550e8400-e29b-41d4-a716-446655440000':
            '550e8400-e29b-41d4-a716-446655440000',
        '550E8400-E29B-41D4-A716-446655440000':
            '550e8400-e29b-41d4-a716-446655440000',
        'AbCdEf1234567890XyZ!@#': '571c3f0d-a806-5862-99cf-00321ae23b86',
        '': '4bb02d18-e186-5577-be4d-e7551b20a86f',
      };

      for (final entry in vectors.entries) {
        expect(
          firebaseUidToUuid(entry.key),
          equals(entry.value),
          reason: 'Mismatch for input "${entry.key}"',
        );
      }
    });
  });

  group('CoachChatScreen real-time messaging', () {
    testWidgets(
      'live incoming WS message renders immediately left-aligned with peer display name and no raw UUID',
      (tester) async {
        final channels = <_FakeWebSocketChannel>[];
        final coachUuid = firebaseUidToUuid('coach_uid_1');
        final athleteUuid = firebaseUidToUuid('athlete_uid_1');

        final fakeService = _FakeMessagingService(
          initialMessages: const <Map<String, dynamic>>[],
          wsChannelFactory: (uri) {
            final ch = _FakeWebSocketChannel(uri);
            channels.add(ch);
            return ch;
          },
        );

        await tester.pumpWidget(
          _wrapTestApp(
            CoachChatScreen(
              args: CoachChatScreenArgs(
                channelId: 'chan-101',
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

        expect(channels, hasLength(1));
        expect(channels.first.uri.path, endsWith('/messaging/ws'));
        expect(
          channels.first.uri.queryParameters['token'],
          equals('test-firebase-jwt'),
        );

        // Join frame was automatically sent on connect.
        expect(channels.first.fakeSink.sentFrames, isNotEmpty);
        final joinFrame =
            jsonDecode(channels.first.fakeSink.sentFrames.first as String)
                as Map<String, dynamic>;
        expect(joinFrame['type'], equals('join_channel'));
        expect(joinFrame['channel_id'], equals('chan-101'));

        // Server acknowledges join -> status becomes Connected.
        channels.first.pushJson(<String, dynamic>{
          'type': 'joined',
          'channel_id': 'chan-101',
          'user_id': athleteUuid,
        });
        await tester.pump();
        await tester.pump();
        expect(find.text('Connected'), findsOneWidget);

        // Live incoming message arrives from Coach Alex without pressing Refresh.
        channels.first.pushJson(<String, dynamic>{
          'type': 'message',
          'id': 'ws-msg-1',
          'message_id': 'ws-msg-1',
          'channel_id': 'chan-101',
          'sender_id': coachUuid,
          'content': 'Drop top set to RPE 8 today',
          'kind': 'text',
          'created_at': '2026-12-12T11:00:00Z',
          'timestamp': '2026-12-12T11:00:00Z',
        });
        await tester.pump();
        await tester.pump();

        expect(find.text('Drop top set to RPE 8 today'), findsOneWidget);
        expect(find.textContaining('Coach Alex ·'), findsOneWidget);
        expect(find.textContaining(coachUuid), findsNothing);
        expect(find.textContaining(coachUuid.toUpperCase()), findsNothing);
        expect(fakeService.getChannelMessagesCalls, equals(1));

        final alignFinder = find.ancestor(
          of: find.text('Drop top set to RPE 8 today'),
          matching: find.byType(Align),
        );
        final alignWidget = tester.widget<Align>(alignFinder.first);
        expect(alignWidget.alignment, equals(Alignment.centerLeft));

        // AssistantChatHost context passes viewerRole ('athlete'), not hardcoded 'coach'.
        final chatHost = tester.widget<AssistantChatHost>(
          find.byType(AssistantChatHost),
        );
        final ctx = await chatHost.contextBuilder!();
        expect(ctx?['role'], equals('athlete'));

        // Sending while connected transmits send_message over WS without REST fallback.
        await tester.enterText(find.byType(TextField), 'Roger that, coach!');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();

        expect(fakeService.restSentContents, isEmpty);
        expect(channels.first.fakeSink.sentFrames.length, greaterThanOrEqualTo(2));
        final sentWsFrame =
            jsonDecode(channels.first.fakeSink.sentFrames.last as String)
                as Map<String, dynamic>;
        expect(sentWsFrame['type'], equals('send_message'));
        expect(sentWsFrame['channel_id'], equals('chan-101'));
        expect(sentWsFrame['content'], equals('Roger that, coach!'));

        // Server echoes persisted message back over WS -> renders right-aligned as "You".
        channels.first.pushJson(<String, dynamic>{
          'type': 'message',
          'id': 'ws-msg-2',
          'message_id': 'ws-msg-2',
          'channel_id': 'chan-101',
          'sender_id': athleteUuid,
          'content': 'Roger that, coach!',
          'kind': 'text',
          'created_at': '2026-12-12T11:01:00Z',
          'timestamp': '2026-12-12T11:01:00Z',
        });
        await tester.pump();
        await tester.pump();

        expect(find.text('Roger that, coach!'), findsOneWidget);
        expect(find.textContaining('You ·'), findsOneWidget);
      },
    );

    testWidgets(
      'own message aligns right with "You" label, accent surface, and deduplicates across REST + WS',
      (tester) async {
        final channels = <_FakeWebSocketChannel>[];
        final athleteUuid = firebaseUidToUuid('athlete_uid_1');
        final coachUuid = firebaseUidToUuid('coach_uid_1');

        final fakeService = _FakeMessagingService(
          initialMessages: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'msg-dup-1',
              'channel_id': 'chan-202',
              'sender_id': athleteUuid,
              'content': 'Warmups felt crisp!',
              'kind': 'text',
              'created_at': '2026-12-12T10:00:00Z',
            },
            <String, dynamic>{
              'id': 'msg-peer-1',
              'channel_id': 'chan-202',
              'sender_id': coachUuid,
              'content': 'Great, keep bar speed high.',
              'kind': 'text',
              'created_at': '2026-12-12T09:55:00Z',
            },
          ],
          wsChannelFactory: (uri) {
            final ch = _FakeWebSocketChannel(uri);
            channels.add(ch);
            return ch;
          },
        );

        await tester.pumpWidget(
          _wrapTestApp(
            CoachChatScreen(
              args: CoachChatScreenArgs(
                channelId: 'chan-202',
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

        channels.first.pushJson(<String, dynamic>{
          'type': 'joined',
          'channel_id': 'chan-202',
          'user_id': athleteUuid,
        });
        await tester.pump();

        // Duplicate of REST message arrives over WS -> should not duplicate.
        channels.first.pushJson(<String, dynamic>{
          'type': 'message',
          'id': 'msg-dup-1',
          'message_id': 'msg-dup-1',
          'channel_id': 'chan-202',
          'sender_id': athleteUuid,
          'content': 'Warmups felt crisp!',
          'kind': 'text',
          'created_at': '2026-12-12T10:00:00Z',
          'timestamp': '2026-12-12T10:00:00Z',
        });
        await tester.pump();
        await tester.pump();

        expect(find.text('Warmups felt crisp!'), findsOneWidget);
        expect(find.textContaining('You ·'), findsOneWidget);
        expect(find.textContaining(athleteUuid), findsNothing);
        expect(find.textContaining(athleteUuid.toUpperCase()), findsNothing);

        final ownAlign = tester.widget<Align>(
          find
              .ancestor(
                of: find.text('Warmups felt crisp!'),
                matching: find.byType(Align),
              )
              .first,
        );
        expect(ownAlign.alignment, equals(Alignment.centerRight));

        final ownSurface = tester.widget<InstrumentSurface>(
          find
              .ancestor(
                of: find.text('Warmups felt crisp!'),
                matching: find.byType(InstrumentSurface),
              )
              .first,
        );
        expect(ownSurface.accentColor, isNotNull);

        final peerAlign = tester.widget<Align>(
          find
              .ancestor(
                of: find.text('Great, keep bar speed high.'),
                matching: find.byType(Align),
              )
              .first,
        );
        expect(peerAlign.alignment, equals(Alignment.centerLeft));

        final peerSurface = tester.widget<InstrumentSurface>(
          find
              .ancestor(
                of: find.text('Great, keep bar speed high.'),
                matching: find.byType(InstrumentSurface),
              )
              .first,
        );
        expect(peerSurface.accentColor, isNull);
      },
    );

    testWidgets(
      'disconnected WebSocket falls back to REST send and displays connection status',
      (tester) async {
        final channels = <_FakeWebSocketChannel>[];
        final athleteUuid = firebaseUidToUuid('athlete_uid_1');

        final fakeService = _FakeMessagingService(
          initialMessages: const <Map<String, dynamic>>[],
          wsChannelFactory: (uri) {
            final ch = _FakeWebSocketChannel(uri);
            channels.add(ch);
            return ch;
          },
          onSendTextMessage: (channelId, content) async => <String, dynamic>{
            'id': 'rest-fallback-1',
            'channel_id': channelId,
            'sender_id': athleteUuid,
            'content': content,
            'kind': 'text',
            'created_at': '2026-12-12T12:00:00Z',
          },
        );

        await tester.pumpWidget(
          _wrapTestApp(
            CoachChatScreen(
              args: CoachChatScreenArgs(
                channelId: 'chan-303',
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

        // Simulate server disconnect -> enters Reconnecting state.
        await channels.first.closeFromServer();
        await tester.pump();
        await tester.pump();
        expect(find.text('Reconnecting...'), findsOneWidget);

        // Submit message while disconnected -> falls back to REST sendTextMessage.
        await tester.enterText(find.byType(TextField), 'Sent while reconnecting');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump();

        expect(fakeService.restSentContents, equals(<String>['Sent while reconnecting']));
        expect(find.text('Sent while reconnecting'), findsOneWidget);
        expect(find.textContaining('You ·'), findsOneWidget);
      },
    );

    testWidgets(
      'renders overflow-free at 320px @ 2.0x textScale with >= 48dp interactive targets',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final athleteUuid = firebaseUidToUuid('athlete_uid_1');
        final coachUuid = firebaseUidToUuid('coach_uid_1');

        final fakeService = _FakeMessagingService(
          initialMessages: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'm-1',
              'channel_id': 'chan-404',
              'sender_id': coachUuid,
              'content': 'Keep tempo 3-1-0 on pause squats and log bar speed.',
              'kind': 'text',
              'created_at': '2026-12-12T08:00:00Z',
            },
            <String, dynamic>{
              'id': 'm-2',
              'channel_id': 'chan-404',
              'sender_id': athleteUuid,
              'content': 'Understood, hitting the platform now!',
              'kind': 'text',
              'created_at': '2026-12-12T08:05:00Z',
            },
          ],
          wsChannelFactory: (uri) => _FakeWebSocketChannel(uri),
        );

        await tester.pumpWidget(
          _wrapTestApp(
            CoachChatScreen(
              args: CoachChatScreenArgs(
                channelId: 'chan-404',
                title: 'Coach Alexandra Strength',
                peerUserId: 'coach_uid_1',
                peerDisplayName: 'Coach Alexandra Strength',
                viewerRole: 'athlete',
                currentUserId: 'athlete_uid_1',
              ),
            ),
            overrides: [
              sl.messagingServiceProvider.overrideWithValue(fakeService),
            ],
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(AmbientScaffoldShell), findsOneWidget);
        expect(find.byType(PrimaryAppBar), findsOneWidget);
        expect(find.byType(AssistantChatHost), findsOneWidget);

        // Verify Send button target >= 48x48dp.
        final sendTarget = find.ancestor(
          of: find.byIcon(Icons.send_rounded),
          matching: find.byType(InkWell),
        );
        final sendSize = tester.getSize(sendTarget.first);
        expect(sendSize.width, greaterThanOrEqualTo(48.0));
        expect(sendSize.height, greaterThanOrEqualTo(48.0));

        // Verify Refresh button target >= 48x48dp.
        final refreshTarget = find.ancestor(
          of: find.byIcon(Icons.refresh),
          matching: find.byType(IconButton),
        );
        final refreshSize = tester.getSize(refreshTarget.first);
        expect(refreshSize.width, greaterThanOrEqualTo(48.0));
        expect(refreshSize.height, greaterThanOrEqualTo(48.0));
      },
    );
  });
}
