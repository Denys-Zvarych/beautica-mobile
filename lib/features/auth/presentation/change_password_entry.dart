// Phase 677 (D3, A2) — the shared entry into the signed-in change-password
// code flow (AUTH-15): send the first code, THEN push the code screen, so the
// user never lands on a code step for a code that was never sent.
//
// Used by the «Пароль» row of the sign-in methods section and by «Забули
// пароль?» in the step-up sheet (the signed-in form of forgot-password; the
// `/forgot-password` route itself stays signed-out only).

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navigation/single_flight.dart';
import '../../../routing/route_names.dart';
import 'auth_notifier.dart';

/// Requests the change-password code, then opens the code screen
/// (`create` → the «Створити пароль» variant). Rethrows whatever the code
/// request throws, without navigating; the caller owns busy state and the
/// error message. Resolves once the pushed screen is popped.
Future<void> startChangePasswordFlow(
  BuildContext context, {
  required bool create,
}) async {
  final ProviderContainer container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  await container.read(authProvider.notifier).requestChangePasswordOtp();
  if (!context.mounted) return;
  await context.pushOnce<void>(
    create ? RouteNames.changePasswordCreate : RouteNames.changePassword,
  );
}
