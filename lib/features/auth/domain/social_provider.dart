// Phase 676 — the social sign-in providers the app knows about (D4).
//
// Pure Dart. `GOOGLE` / `APPLE` are the wire names of `GET /app/config`
// `socialProviders` (upper-case); unknown values are dropped by [parse].

/// A social sign-in provider.
enum SocialProvider {
  google('GOOGLE'),
  apple('APPLE');

  const SocialProvider(this.wire);

  /// The upper-case server name.
  final String wire;

  /// The provider named by [raw] (case-insensitive, trimmed), or `null` for an
  /// unknown / blank value (never throws).
  static SocialProvider? tryParse(String? raw) {
    final String upper = (raw ?? '').trim().toUpperCase();
    for (final SocialProvider p in SocialProvider.values) {
      if (p.wire == upper) return p;
    }
    return null;
  }

  /// The known providers in [raw]; unknown / blank entries are dropped.
  static Set<SocialProvider> parse(Iterable<String?>? raw) => <SocialProvider>{
    for (final String? v in raw ?? const <String?>[])
      ?SocialProvider.tryParse(v),
  };
}
