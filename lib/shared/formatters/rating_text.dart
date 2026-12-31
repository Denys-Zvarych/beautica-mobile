import 'package:intl/number_symbols.dart';
import 'package:intl/number_symbols_data.dart';

/// A rating as shown on screen and spoken: one decimal with the sign of
/// [locale] — «4,5» in uk, "4.5" in en (REV-48). The one formatter for it.
///
/// Rounds as `toStringAsFixed(1)` does; only the sign differs. A locale `intl`
/// does not know keeps the dot. Never for values sent to the server.
String ratingText(double value, String locale) {
  final NumberSymbols? symbols = numberFormatSymbols[locale];
  return value
      .toStringAsFixed(1)
      .replaceFirst('.', symbols?.DECIMAL_SEP ?? '.');
}
