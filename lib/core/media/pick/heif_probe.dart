// Phase 616 (MED-45) — Dart-side size probe for ISO-BMFF stills (HEIC / HEIF /
// AVIF). On Android 9+ `ImageDescriptor.encoded` FULLY decodes these formats
// before it reports a size, so the engine header check can itself OOM on a huge
// gallery HEIC. The dimensions live in the `ispe` box (meta > iprp > ipco >
// ispe), readable from a small bounded prefix with no decode at all.

import 'dart:typed_data';

/// Prefix read from the file for the sniff (an `meta` box sits near the start).
const int kHeifProbePrefixBytes = 256 * 1024;

const Set<String> _heifBrands = <String>{
  'heic',
  'heix',
  'hevc',
  'heim',
  'heis',
  'mif1',
  'msf1',
  'avif',
};

String _fourcc(Uint8List b, int o) => String.fromCharCodes(b.sublist(o, o + 4));

int _u32(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

/// True when [prefix] starts with an ISO-BMFF `ftyp` box whose major or
/// compatible brand is a HEIF / AVIF still-image brand.
bool isHeifPrefix(Uint8List prefix) {
  if (prefix.length < 16 || _fourcc(prefix, 4) != 'ftyp') return false;
  final int size = _u32(prefix, 0);
  final int end = (size < 16 || size > prefix.length) ? prefix.length : size;
  if (_heifBrands.contains(_fourcc(prefix, 8))) return true;
  for (int o = 16; o + 4 <= end; o += 4) {
    if (_heifBrands.contains(_fourcc(prefix, o))) return true;
  }
  return false;
}

/// The largest `ispe` (image spatial extent) found in [prefix], or `null` when
/// none is reachable inside the bounded prefix (caller then skips the Dart size
/// check). Walks meta > iprp > ipco; every box length is clamped to the prefix.
({int width, int height})? parseHeifIspe(Uint8List prefix) {
  ({int width, int height})? best;

  void walk(int start, int end, int depth) {
    int o = start;
    while (o + 8 <= end) {
      int size = _u32(prefix, o);
      final String type = _fourcc(prefix, o + 4);
      int header = 8;
      if (size == 1) {
        if (o + 16 > end) return;
        // 64-bit largesize: a high word means "beyond any prefix".
        size = _u32(prefix, o + 8) != 0 ? end - o : _u32(prefix, o + 12);
        header = 16;
      } else if (size == 0) {
        size = end - o;
      }
      if (size < header) return;
      final int boxEnd = (o + size > end) ? end : o + size;
      final int body = o + header;
      if (type == 'meta' && depth == 0) {
        walk(body + 4, boxEnd, 1); // meta is a FullBox
      } else if ((type == 'iprp' && depth == 1) ||
          (type == 'ipco' && depth == 2)) {
        walk(body, boxEnd, depth + 1);
      } else if (type == 'ispe' && depth == 3 && body + 12 <= boxEnd) {
        final int w = _u32(prefix, body + 4);
        final int h = _u32(prefix, body + 8);
        final ({int width, int height})? cur = best;
        if (cur == null || w * h > cur.width * cur.height) {
          best = (width: w, height: h);
        }
      }
      o = boxEnd;
    }
  }

  walk(0, prefix.length, 0);
  return best;
}
