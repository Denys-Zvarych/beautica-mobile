// Phase 616 — PNG byte fixtures for the decode-hardening tests.
//
// `pngHeaderOnly(w, h)` is a valid PNG signature + IHDR (correct CRC) declaring
// w×h with a tiny IDAT: enough for the engine / `ImageDescriptor.encoded` to
// read the header and report the size, with no pixel data to allocate — the
// "pixel bomb". `pngSolid(side)` is a real decodable grayscale PNG.

import 'dart:typed_data';

final List<int> _crcTable = List<int>.generate(256, (int n) {
  int c = n;
  for (int k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  int c = 0xFFFFFFFF;
  for (final int b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

int _adler32(List<int> bytes) {
  int a = 1;
  int b = 0;
  for (final int v in bytes) {
    a = (a + v) % 65521;
    b = (b + a) % 65521;
  }
  return (b << 16) | a;
}

List<int> _u32(int v) => <int>[
  (v >> 24) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 8) & 0xFF,
  v & 0xFF,
];

List<int> _chunk(String type, List<int> data) {
  final List<int> body = <int>[...type.codeUnits, ...data];
  return <int>[..._u32(data.length), ...body, ..._u32(_crc32(body))];
}

const List<int> _signature = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
];

List<int> _ihdr(int w, int h) => _chunk('IHDR', <int>[
  ..._u32(w),
  ..._u32(h),
  8, // bit depth
  0, // grayscale
  0,
  0,
  0,
]);

/// A header declaring [w]×[h] plus a tiny (invalid-for-that-size) IDAT.
Uint8List pngHeaderOnly(int w, int h) => Uint8List.fromList(<int>[
  ..._signature,
  ..._ihdr(w, h),
  ..._chunk('IDAT', <int>[
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
  ]),
  ..._chunk('IEND', const <int>[]),
]);

/// A fully valid, decodable [side]×[side] grayscale PNG.
Uint8List pngSolid(int side) {
  final List<int> raw = <int>[
    for (int y = 0; y < side; y++) ...<int>[0, ...List<int>.filled(side, 128)],
  ];
  final List<int> zlib = <int>[
    0x78,
    0x01,
    0x01, // final stored block
    raw.length & 0xFF,
    (raw.length >> 8) & 0xFF,
    ~raw.length & 0xFF,
    (~raw.length >> 8) & 0xFF,
    ...raw,
    ..._u32(_adler32(raw)),
  ];
  return Uint8List.fromList(<int>[
    ..._signature,
    ..._ihdr(side, side),
    ..._chunk('IDAT', zlib),
    ..._chunk('IEND', const <int>[]),
  ]);
}
