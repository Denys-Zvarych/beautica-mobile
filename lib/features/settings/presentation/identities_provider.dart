// Phase 677 (D2, AUTH-105, AUTH-119) — the linked sign-in identities of the
// signed-in account (`GET /users/me/identities`).
//
// Listed EVEN WHEN the provider is switched off (AUTH-119): the section hides
// only the «Підключити» action then, never an existing identity's unlink.
// Keyed on the signed-in user id (`select`, never a bare `authProvider` watch)
// so a token refresh does not refetch it. The section invalidates it after
// link, unlink and create-password.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../auth/data/auth_repository_provider.dart';
import '../../auth/domain/linked_identity.dart';
import '../../auth/presentation/auth_notifier.dart';

part 'identities_provider.g.dart';

@riverpod
Future<List<LinkedIdentity>> identities(Ref ref) async {
  final String? userId = ref.watch(authProvider.select(authUserIdOrNull));
  if (userId == null) return const <LinkedIdentity>[];
  return ref.watch(authRepositoryProvider).identities();
}
