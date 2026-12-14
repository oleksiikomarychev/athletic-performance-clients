import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, kReleaseMode;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class MessagingConfig {
  static const String _defaultLocalUrl = 'ws://localhost:8012';
  static const String _androidEmulatorUrl = 'ws://10.0.2.2:8012';
  static const String _overrideUrl = String.fromEnvironment(
    'MESSAGING_WS_URL',
    defaultValue: '',
  );

  static String getBaseUrl() {
    if (_overrideUrl.isNotEmpty) {
      return _overrideUrl;
    }

    if (kIsWeb && kReleaseMode) {
      final scheme = Uri.base.scheme == 'https' ? 'wss' : 'ws';
      final portPart = Uri.base.hasPort ? ':${Uri.base.port}' : '';
      return '$scheme://${Uri.base.host}$portPart';
    }

    String envUrl = '';
    try {
      envUrl = dotenv.maybeGet('MESSAGING_WS_URL') ?? '';
    } catch (_) {
      envUrl = '';
    }
    if (envUrl.isNotEmpty) {
      return envUrl;
    }

    if (kIsWeb) {
      return _defaultLocalUrl;
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      return _androidEmulatorUrl;
    }

    return _defaultLocalUrl;
  }

  /// Resolves the `/messaging/ws` WebSocket URI and attaches `?token=` when
  /// [token] is provided.
  static Uri messagingWsUri({String? token}) {
    final rawBase = getBaseUrl().trim();
    final normalized = rawBase.endsWith('/')
        ? rawBase.substring(0, rawBase.length - 1)
        : rawBase;
    final fullUrl = normalized.endsWith('/messaging/ws')
        ? normalized
        : '$normalized/messaging/ws';
    final baseUri = Uri.parse(fullUrl);
    if (token == null || token.isEmpty) {
      return baseUri;
    }
    final queryParams = Map<String, String>.from(baseUri.queryParameters);
    queryParams['token'] = token;
    return baseUri.replace(queryParameters: queryParams);
  }
}
