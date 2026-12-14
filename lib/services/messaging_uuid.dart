import 'dart:convert';
import 'dart:typed_data';

/// RFC 4122 `NAMESPACE_DNS` (`6ba7b810-9dad-11d1-80b4-00c04fd430c8`).
const List<int> _namespaceDnsBytes = <int>[
  0x6b,
  0xa7,
  0xb8,
  0x10,
  0x9d,
  0xad,
  0x11,
  0xd1,
  0x80,
  0xb4,
  0x00,
  0xc0,
  0x4f,
  0xd4,
  0x30,
  0xc8,
];

final RegExp _canonicalUuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Deterministic RFC 4122 UUIDv5 matching Python
/// `messaging-service/utils.py:firebase_uid_to_uuid`.
///
/// If [input] is already a canonical UUID string, returns it in lowercase.
/// Otherwise computes `uuid5(NAMESPACE_DNS, "firebase:$input")`.
String firebaseUidToUuid(String input) {
  if (_canonicalUuidPattern.hasMatch(input)) {
    return input.toLowerCase();
  }

  final nameBytes = utf8.encode('firebase:$input');
  final data = Uint8List(_namespaceDnsBytes.length + nameBytes.length)
    ..setAll(0, _namespaceDnsBytes)
    ..setAll(_namespaceDnsBytes.length, nameBytes);

  final hash = _sha1(data);

  // Use first 16 bytes for UUIDv5 with version 5 and RFC 4122 variant bits.
  final bytes = Uint8List.fromList(hash.sublist(0, 16));
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  return _formatUuid(bytes);
}

String _formatUuid(Uint8List bytes) {
  final buffer = StringBuffer();
  for (var i = 0; i < 16; i++) {
    if (i == 4 || i == 6 || i == 8 || i == 10) {
      buffer.write('-');
    }
    buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// Pure Dart RFC 3174 SHA-1 implementation (safe on both VM and JS/Web).
Uint8List _sha1(Uint8List input) {
  final msgLen = input.length;
  final bitLen = msgLen * 8;

  // Pad to 56 mod 64 bytes, then append 8-byte big-endian bit length.
  final paddedLen = ((msgLen + 9 + 63) ~/ 64) * 64;
  final padded = Uint8List(paddedLen)..setAll(0, input);
  padded[msgLen] = 0x80;

  // Write 64-bit big-endian bit length (high 32 bits then low 32 bits).
  final highBits = (bitLen ~/ 0x100000000) & 0xffffffff;
  final lowBits = bitLen & 0xffffffff;
  padded[paddedLen - 8] = (highBits >> 24) & 0xff;
  padded[paddedLen - 7] = (highBits >> 16) & 0xff;
  padded[paddedLen - 6] = (highBits >> 8) & 0xff;
  padded[paddedLen - 5] = highBits & 0xff;
  padded[paddedLen - 4] = (lowBits >> 24) & 0xff;
  padded[paddedLen - 3] = (lowBits >> 16) & 0xff;
  padded[paddedLen - 2] = (lowBits >> 8) & 0xff;
  padded[paddedLen - 1] = lowBits & 0xff;

  var h0 = 0x67452301;
  var h1 = 0xefcdab89;
  var h2 = 0x98badcfe;
  var h3 = 0x10325476;
  var h4 = 0xc3d2e1f0;

  final w = Uint32List(80);

  for (var offset = 0; offset < paddedLen; offset += 64) {
    for (var i = 0; i < 16; i++) {
      final j = offset + i * 4;
      w[i] =
          ((padded[j] << 24) |
              (padded[j + 1] << 16) |
              (padded[j + 2] << 8) |
              padded[j + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 80; i++) {
      final v = w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16];
      w[i] = _rotl32(v, 1);
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;

    for (var i = 0; i < 80; i++) {
      int f;
      int k;
      if (i < 20) {
        f = (b & c) | ((~b & 0xffffffff) & d);
        k = 0x5a827999;
      } else if (i < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (i < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }

      final temp = (_rotl32(a, 5) + f + e + k + w[i]) & 0xffffffff;
      e = d;
      d = c;
      c = _rotl32(b, 30);
      b = a;
      a = temp;
    }

    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
  }

  final out = Uint8List(20);
  _writeUint32BE(out, 0, h0);
  _writeUint32BE(out, 4, h1);
  _writeUint32BE(out, 8, h2);
  _writeUint32BE(out, 12, h3);
  _writeUint32BE(out, 16, h4);
  return out;
}

int _rotl32(int value, int bits) {
  final v = value & 0xffffffff;
  return ((v << bits) | (v >>> (32 - bits))) & 0xffffffff;
}

void _writeUint32BE(Uint8List dst, int offset, int value) {
  dst[offset] = (value >> 24) & 0xff;
  dst[offset + 1] = (value >> 16) & 0xff;
  dst[offset + 2] = (value >> 8) & 0xff;
  dst[offset + 3] = value & 0xff;
}
