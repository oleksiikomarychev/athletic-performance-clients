import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:firebase_ui_auth/firebase_ui_auth.dart' as fui;
import 'package:firebase_ui_oauth_google/firebase_ui_oauth_google.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:workout_app/config/constants/legal_constants.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/screens/settings/settings_legal_screen.dart';

class SignInScreen extends StatelessWidget {
  final FirebaseAuth? auth;

  const SignInScreen({super.key, this.auth});

  @override
  Widget build(BuildContext context) {
    const androidClientIdFallback =
        '282810209663-2c8gaol6ijkhp96tc1c70fuj4bdvpgse.apps.googleusercontent.com';
    const iosClientIdFallback =
        '282810209663-u4upa0psrlsd24ls422na68n1gcmlllb.apps.googleusercontent.com';
    const webClientIdFallback =
        '282810209663-hqb6rd3lfme15d3l3s0ot6776stubutv.apps.googleusercontent.com';

    const webClientIdOverride = String.fromEnvironment(
      'GOOGLE_WEB_CLIENT_ID',
      defaultValue: '',
    );

    final webClientIdFromEnv = dotenv.isInitialized
        ? (dotenv.maybeGet('GOOGLE_WEB_CLIENT_ID') ?? '')
        : '';
    final webClientId = webClientIdOverride.isNotEmpty
        ? webClientIdOverride
        : (webClientIdFromEnv.isNotEmpty
              ? webClientIdFromEnv
              : webClientIdFallback);

    final androidClientIdFromEnv = dotenv.isInitialized
        ? (dotenv.maybeGet('GOOGLE_ANDROID_CLIENT_ID') ?? '')
        : '';
    final androidClientId = androidClientIdFromEnv.isNotEmpty
        ? androidClientIdFromEnv
        : androidClientIdFallback;

    final iosClientIdFromEnv = dotenv.isInitialized
        ? (dotenv.maybeGet('GOOGLE_IOS_CLIENT_ID') ?? '')
        : '';
    final iosClientId = iosClientIdFromEnv.isNotEmpty
        ? iosClientIdFromEnv
        : iosClientIdFallback;

    final providerClientId = kIsWeb
        ? webClientId
        : (defaultTargetPlatform == TargetPlatform.android
              ? androidClientId
              : defaultTargetPlatform == TargetPlatform.iOS
              ? iosClientId
              : webClientId);
    final providers = <fui.AuthProvider>[fui.EmailAuthProvider()];

    if (providerClientId.isNotEmpty) {
      providers.add(GoogleProvider(clientId: providerClientId));
    }

    return fui.SignInScreen(
      auth: auth,
      providers: providers,
      headerBuilder: (context, constraints, shrinkOffset) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final instrument = InstrumentTheme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  key: const ValueKey('sign_in_brand_emblem'),
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: instrument.workingAura.withValues(alpha: 0.5),
                      width: 1.5,
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        instrument.workingAura.withValues(
                          alpha: isDark ? 0.24 : 0.16,
                        ),
                        isDark
                            ? InstrumentPalette.obsidianCardLow
                            : scheme.surface,
                      ],
                    ),
                  ),
                  child: Icon(
                    Icons.fitness_center_rounded,
                    size: 36,
                    color: instrument.workingAura,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Workout App',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  AppLocalizations.of(context).signInTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ],
            ),
          ),
        );
      },
      subtitleBuilder: (context, action) {
        final l10n = AppLocalizations.of(context);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: action == fui.AuthAction.signIn
              ? Text(l10n.signInWelcomeBack)
              : Text(l10n.signInCreateAccount),
        );
      },
      footerBuilder: (context, action) {
        final l10n = AppLocalizations.of(context);
        void openLegal(LegalDocumentType docType) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SettingsLegalScreen(initialDocument: docType),
            ),
          );
        }

        final legalButtonStyle = TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        );

        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.signInLegalConsent,
                style: const TextStyle(color: Colors.grey, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    style: legalButtonStyle,
                    onPressed: () => openLegal(LegalDocumentType.terms),
                    child: Text(
                      l10n.legalTermsOfService,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  TextButton(
                    style: legalButtonStyle,
                    onPressed: () => openLegal(LegalDocumentType.privacy),
                    child: Text(
                      l10n.legalPrivacyPolicy,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  TextButton(
                    style: legalButtonStyle,
                    onPressed: () =>
                        openLegal(LegalDocumentType.healthDisclaimer),
                    child: Text(
                      l10n.legalMedicalDisclaimer,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
