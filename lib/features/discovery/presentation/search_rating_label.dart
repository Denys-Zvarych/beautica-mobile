import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';

/// A rating floor as text in the app's locale: «4,5» in uk, "4.5" in en.
String searchRatingNumber(AppLocalizations l10n, double floor) =>
    NumberFormat('0.0', l10n.localeName).format(floor);
