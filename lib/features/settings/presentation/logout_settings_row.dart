// The terminal «Вийти» row shared by the personal, client and salon settings
// hubs (M685 U5). Each hub keeps owning (and disposing) both notifiers — see
// `logout_action.dart`'s flag-lifetime doc — and its own reveal wrapper.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/features/settings/presentation/logout_action.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

class LogoutSettingsRow extends ConsumerWidget {
  const LogoutSettingsRow({
    super.key,
    required this.inFlight,
    required this.loading,
  });

  /// Re-entrancy guard, shared with [runLogoutFlow]. Never bound to a widget.
  final ValueNotifier<bool> inFlight;

  /// UI-visible loading flag, bound to `SettingsRow(loading:)`.
  final ValueNotifier<bool> loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder<bool>(
      valueListenable: loading,
      builder: (BuildContext context, bool isLoading, _) => SettingsRow(
        key: const Key('row-logout'),
        icon: Icons.logout_rounded,
        label: AppLocalizations.of(context).logout,
        destructive: true,
        showChevron: false,
        loading: isLoading,
        onTap: () =>
            runLogoutFlow(context, ref, inFlight: inFlight, loading: loading),
      ),
    );
  }
}
