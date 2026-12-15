// Phase 665 — shared setup-card (setup hub) provider overrides for screen tests.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/master/data/setup_hub_hidden_store.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/setup/setup_hub_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:flutter_riverpod/misc.dart' show Override;

import 'fakes/fake_diagnostics_store.dart';

SetupHubState setupHubStateFixture({
  bool schedule = false,
  bool services = false,
  bool photo = false,
  bool about = false,
  bool portfolio = false,
}) => SetupHubState.derive(
  scheduleDone: schedule,
  servicesDone: services,
  hasAvatar: photo,
  bio: about ? 'bio' : null,
  title: null,
  portfolioCount: portfolio ? 1 : 0,
);

/// The hub never settles (loading). Hidden store over an empty fake.
List<Override> pendingSetupHubOverrides() => <Override>[
  setupHubProvider.overrideWith(
    (Ref ref, String userId) => Completer<SetupHubState>().future,
  ),
  setupHubHiddenStoreProvider.overrideWithValue(
    SetupHubHiddenStore(FakeDiagnosticsStore()),
  ),
];

/// Hub resolved to [state] (or failing when [fail]); [kv] backs the hidden
/// flag; [builds] counts how often the hub is (re)computed.
List<Override> setupHubOverrides({
  SetupHubState? state,
  bool fail = false,
  required FakeDiagnosticsStore kv,
  List<int>? builds,
}) => <Override>[
  setupHubProvider.overrideWith((Ref ref, String userId) async {
    builds?.add(1);
    if (fail) throw const UnknownFailure();
    return state!;
  }),
  setupHubHiddenStoreProvider.overrideWithValue(SetupHubHiddenStore(kv)),
];
