import 'dart:io';

/// Deterministic split of [files] into [count] shards; returns shard [index]
/// (1-based), sorted by path.
///
/// Longest first (phase 692 D4): files are taken heaviest first (ties: path in
/// code-unit order) and each goes to the shard with the smallest running total
/// (ties: the lowest shard number). Shards are disjoint, their union is the
/// input, and the input order does not matter. [weights] maps a path to its
/// size ([fileSizes]); a missing path or a non-positive weight counts as 1.
/// With `files.length >= count` no shard is empty.
///
/// Dependency-free (dart:io only): bin/gen_integration_entry.dart imports it
/// and runs without `pub get`.
List<String> shard(
  List<String> files,
  int index,
  int count, {
  Map<String, int>? weights,
}) {
  if (count < 1 || index < 1 || index > count) {
    throw ArgumentError('shard $index/$count out of range');
  }
  int weight(String f) {
    final w = weights?[f] ?? 1;
    return w < 1 ? 1 : w;
  }

  final order = [...files]
    ..sort((a, b) {
      final byWeight = weight(b).compareTo(weight(a));
      return byWeight != 0 ? byWeight : a.compareTo(b);
    });
  final load = List<int>.filled(count, 0);
  final mine = <String>[];
  for (final f in order) {
    var best = 0;
    for (var s = 1; s < count; s++) {
      if (load[s] < load[best]) best = s;
    }
    load[best] += weight(f);
    if (best == index - 1) mine.add(f);
  }
  return mine..sort();
}

/// Size in bytes of each of [paths] (repo-relative) under [root]; 1 for
/// anything that is not a readable, non-empty regular file.
Map<String, int> fileSizes(String root, Iterable<String> paths) {
  final out = <String, int>{};
  for (final path in paths) {
    var size = 1;
    try {
      final st = FileStat.statSync('$root/$path');
      if (st.type == FileSystemEntityType.file && st.size > 0) size = st.size;
    } on FileSystemException {
      // unreadable: size 1
    }
    out[path] = size;
  }
  return out;
}

/// Parses `i/N`.
({int index, int count}) parseShard(String spec) {
  final m = RegExp(r'^([0-9]{1,2})/([0-9]{1,2})$').firstMatch(spec);
  if (m == null) throw FormatException('--shard expects i/N, got "$spec"');
  return (index: int.parse(m[1]!), count: int.parse(m[2]!));
}
