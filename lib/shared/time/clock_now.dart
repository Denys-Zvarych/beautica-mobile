// The injected clock, read from a widget that has no `ref` (phase 778 D2).

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time/clock_provider.dart';

/// The current instant from [clockProvider], so a test can pin it.
///
/// One-shot read: it does not subscribe [context] to anything.
DateTime clockNow(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false).read(clockProvider)();
