// Phase 694 (D3) — what an edit page shows until its form is filled.
//
// Title bar with back, and under it the spinner while the data loads (the
// automatic retry included), or [ErrorState] once the failure is settled, also
// when the state still carries an old value.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';

import 'section_scaffold.dart';

/// The unfilled state of a [SectionScaffold] edit page.
class SectionLoadScaffold extends StatelessWidget {
  const SectionLoadScaffold({
    super.key,
    required this.title,
    this.backKey,
    required this.backSemanticLabel,
    required this.onBack,
    required this.state,
    required this.onRetry,
  });

  final String title;
  final Key? backKey;
  final String backSemanticLabel;
  final VoidCallback onBack;

  /// The load the form is waiting for.
  final AsyncValue<Object?> state;

  /// Reloads [state] after a failure.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final bool failed = state.hasError && !state.isLoading;
    final Object? error = state.error;
    return SectionScaffold(
      title: title,
      backKey: backKey,
      backSemanticLabel: backSemanticLabel,
      onBack: onBack,
      body: failed
          ? ErrorState(
              failure: error is Failure ? error : UnknownFailure(cause: error),
              onRetry: onRetry,
            )
          : null,
      slivers: failed
          ? null
          : const <Widget>[
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
    );
  }
}
