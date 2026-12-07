// Phase 612 — Riverpod wiring for [TimeBlockRepository].
//
// Override [timeBlockRepositoryProvider] with a fake in tests.

import 'package:beautica_api/beautica_api.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/core/network/dio_provider.dart';

import 'time_block_repository.dart';

part 'time_block_providers.g.dart';

/// The generated [MasterCalendarNotesApi] (same Dio + serializers as the other
/// api providers in `core/network/api_client_provider.dart`).
@Riverpod(keepAlive: true)
MasterCalendarNotesApi masterCalendarNotesApi(Ref ref) =>
    MasterCalendarNotesApi(ref.watch(dioProvider), standardSerializers);

@Riverpod(keepAlive: true)
TimeBlockRepository timeBlockRepository(Ref ref) =>
    HttpTimeBlockRepository(ref.watch(masterCalendarNotesApiProvider));
