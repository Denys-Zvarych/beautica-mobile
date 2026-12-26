// M688 (M-E5 / M-E6) — every social failure names the provider that failed, in
// uk and en, through the ARB string (never a hard-coded «Google»).
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Copy = String Function(AppLocalizations l, String name);

final Map<SocialAuthErrorCode, _Copy> _expected = <SocialAuthErrorCode, _Copy>{
  SocialAuthErrorCode.deviceUnavailable: (l, n) =>
      l.socialErrUnavailableDevice(n),
  SocialAuthErrorCode.providerDisabled: (l, n) =>
      l.socialErrProviderDisabled(n),
  SocialAuthErrorCode.ticketInvalid: (l, n) => l.socialErrTicketExpired(n),
  SocialAuthErrorCode.passwordNotSet: (l, n) => l.socialPasswordNotSet(n),
  SocialAuthErrorCode.identityAlreadyLinked: (l, n) => l.socialErrFailed(n),
  SocialAuthErrorCode.lastSignInMethod: (l, n) => l.socialErrFailed(n),
  SocialAuthErrorCode.failed: (l, n) => l.socialErrFailed(n),
};

Future<BuildContext> _context(WidgetTester tester, Locale locale) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (BuildContext c) {
          context = c;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return context;
}

void main() {
  for (final Locale locale in const <Locale>[Locale('uk'), Locale('en')]) {
    testWidgets('${locale.languageCode}: each code renders its ARB copy with '
        'the provider name', (tester) async {
      final BuildContext context = await _context(tester, locale);
      final AppLocalizations l10n = AppLocalizations.of(context);

      for (final SocialProvider provider in SocialProvider.values) {
        final String name = switch (provider) {
          SocialProvider.google => l10n.socialProviderGoogle,
          SocialProvider.apple => l10n.socialProviderApple,
        };
        for (final MapEntry<SocialAuthErrorCode, _Copy> e
            in _expected.entries) {
          final String message = SocialAuthFailure(
            code: e.key,
            provider: provider,
          ).userMessage(context);

          expect(message, e.value(l10n, name), reason: '${e.key} $provider');
          expect(message, contains(name), reason: '${e.key} $provider');
        }
      }
    });
  }

  test('withProvider keeps the code, cause and masked email', () {
    const SocialAuthFailure f = SocialAuthFailure(
      code: SocialAuthErrorCode.ticketInvalid,
      maskedEmail: 'o***@gmail.com',
      cause: 'x',
    );

    final SocialAuthFailure apple = f.withProvider(SocialProvider.apple);

    expect(apple.provider, SocialProvider.apple);
    expect(apple.code, f.code);
    expect(apple.maskedEmail, f.maskedEmail);
    expect(apple.cause, f.cause);
  });
}
