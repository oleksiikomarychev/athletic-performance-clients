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
import 'package:workout_app/widgets/ambient_scaffold_shell.dart';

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

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final instrument = InstrumentTheme.of(context);
    final isHosted = AmbientScaffoldShell.isHosted(context);
    final canvasBase = isDark
        ? InstrumentPalette.obsidianCanvas
        : theme.scaffoldBackgroundColor;

    final signInContent = fui.SignInScreen(
      auth: auth,
      providers: providers,
      headerBuilder: (context, constraints, shrinkOffset) {
        final headerTheme = Theme.of(context);
        final headerScheme = headerTheme.colorScheme;
        final headerInstrument = InstrumentTheme.of(context);
        final headerIsDark = headerTheme.brightness == Brightness.dark;
        final l10n = AppLocalizations.of(context);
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
                      color: headerInstrument.workingAura.withValues(
                        alpha: headerIsDark ? 0.55 : 0.45,
                      ),
                      width: 1.5,
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        headerInstrument.workingAura.withValues(
                          alpha: headerIsDark ? 0.24 : 0.16,
                        ),
                        headerIsDark
                            ? InstrumentPalette.obsidianCardLow
                            : headerScheme.surface,
                      ],
                    ),
                    boxShadow: headerIsDark
                        ? [
                            BoxShadow(
                              color: headerInstrument.workingAura.withValues(
                                alpha: 0.16,
                              ),
                              blurRadius: 24,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    Icons.fitness_center_rounded,
                    size: 36,
                    color: headerInstrument.workingAura,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.appTitle,
                  textAlign: TextAlign.center,
                  style: headerTheme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.signInTitle,
                  textAlign: TextAlign.center,
                  style: headerTheme.textTheme.bodyLarge?.copyWith(
                    color: headerScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
      subtitleBuilder: (context, action) {
        final l10n = AppLocalizations.of(context);
        final subTheme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: Text(
            action == fui.AuthAction.signIn
                ? l10n.signInWelcomeBack
                : l10n.signInCreateAccount,
            style: subTheme.textTheme.bodyMedium?.copyWith(
              color: subTheme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      },
      footerBuilder: (context, action) {
        final l10n = AppLocalizations.of(context);
        final footerTheme = Theme.of(context);
        final footerScheme = footerTheme.colorScheme;
        final footerInstrument = InstrumentTheme.of(context);
        final footerIsDark = footerTheme.brightness == Brightness.dark;
        final linkColor = footerIsDark
            ? footerInstrument.workingAura
            : footerScheme.primary;
        final legalLinkStyle = footerTheme.textTheme.bodySmall?.copyWith(
          color: linkColor,
          fontWeight: FontWeight.w500,
        );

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
          foregroundColor: linkColor,
        );

        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.signInLegalConsent,
                style: footerTheme.textTheme.bodySmall?.copyWith(
                  color: footerScheme.onSurfaceVariant,
                ),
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
                      style: legalLinkStyle,
                    ),
                  ),
                  TextButton(
                    style: legalButtonStyle,
                    onPressed: () => openLegal(LegalDocumentType.privacy),
                    child: Text(
                      l10n.legalPrivacyPolicy,
                      style: legalLinkStyle,
                    ),
                  ),
                  TextButton(
                    style: legalButtonStyle,
                    onPressed: () =>
                        openLegal(LegalDocumentType.healthDisclaimer),
                    child: Text(
                      l10n.legalMedicalDisclaimer,
                      style: legalLinkStyle,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );

    if (isHosted) {
      return signInContent;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: canvasBase,
        gradient: RadialGradient(
          center: const Alignment(0.0, -0.85),
          radius: 1.15,
          colors: [
            instrument.workingAura.withValues(alpha: isDark ? 0.14 : 0.10),
            canvasBase,
          ],
          stops: const [0.0, 0.72],
        ),
      ),
      child: Theme(
        data: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
        child: signInContent,
      ),
    );
  }
}
