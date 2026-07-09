import 'dart:typed_data';

// ------------------------------------------------------------
// masked_bytes.dart — Thunder Fruits string masker
// ------------------------------------------------------------
// Sensitive constants (config endpoint, attribution key, messaging
// project number, UA fragments) live as encoded byte lists rather
// than plaintext literals so simple binary greps against known
// affiliate/ad-network markers do not link this build to sibling
// projects.
//
// The transform is a keystream XOR gated by position:
//   keystream[i]  = high-byte-of-state_i produced by an xorshift32
//                   generator seeded from an FNV-1a hash of _phrase.
//   encoded[i]    = plain[i] XOR keystream[i % _slots] XOR (i & 0xFF)
//
// Adding `i & 0xFF` positional entropy means the same plain byte
// produces different encoded bytes at different offsets — a helpful
// property against frequency analysis.
//
// PROJECT-UNIQUE VALUES — do NOT clone across apps.
//   _phrase — random opaque token, no dictionary words matching the
//             product theme.
//   _slots  — keystream length; must differ per project (16..48 range).
// ------------------------------------------------------------

const String _phrase = 'z8Wq_fRuT!nBv2';
const int _slots = 33;

Uint8List _rollStream() {
  int hash = 0x811C9DC5;
  for (final int code in _phrase.codeUnits) {
    hash = (hash ^ code) & 0xFFFFFFFF;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  int state = hash == 0 ? 0x9E3779B9 : hash;
  final Uint8List out = Uint8List(_slots);
  for (int idx = 0; idx < _slots; idx++) {
    state ^= (state << 13) & 0xFFFFFFFF;
    state ^= state >> 17;
    state ^= (state << 5) & 0xFFFFFFFF;
    state &= 0xFFFFFFFF;
    out[idx] = (state >> 16) & 0xFF;
  }
  return out;
}

final Uint8List _cache = _rollStream();

/// Restores the original string from an encoded byte list.
/// Empty input returns "" — this is intentional and lets callers use
/// the value as a null-object sentinel meaning "not configured yet".
String peel(List<int> masked) {
  if (masked.isEmpty) return '';
  final Uint8List raw = Uint8List(masked.length);
  for (int idx = 0; idx < masked.length; idx++) {
    raw[idx] = (masked[idx] ^ _cache[idx % _slots] ^ (idx & 0xFF)) & 0xFF;
  }
  return String.fromCharCodes(raw);
}
