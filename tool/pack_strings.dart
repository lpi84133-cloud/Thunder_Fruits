// ignore_for_file: avoid_print
// ------------------------------------------------------------
// pack_strings.dart — one-off encoder for masked_bytes.dart
// ------------------------------------------------------------
// Mirrors lib/cipher/masked_bytes.dart. Run with:
//   dart run tool/pack_strings.dart
// then paste the printed arrays into lib/wire/masked_values.dart.
//
// Keep _phrase and _slots identical to masked_bytes.dart.
// ------------------------------------------------------------

const String _phrase = 'z8Wq_fRuT!nBv2';
const int _slots = 33;

List<int> _stream() {
  int hash = 0x811C9DC5;
  for (final int code in _phrase.codeUnits) {
    hash = (hash ^ code) & 0xFFFFFFFF;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  int state = hash == 0 ? 0x9E3779B9 : hash;
  final List<int> out = List<int>.filled(_slots, 0);
  for (int i = 0; i < _slots; i++) {
    state ^= (state << 13) & 0xFFFFFFFF;
    state ^= state >> 17;
    state ^= (state << 5) & 0xFFFFFFFF;
    state &= 0xFFFFFFFF;
    out[i] = (state >> 16) & 0xFF;
  }
  return out;
}

final List<int> _stash = _stream();

List<int> _mask(String plain) {
  final List<int> raw = plain.codeUnits;
  final List<int> out = List<int>.filled(raw.length, 0);
  for (int i = 0; i < raw.length; i++) {
    out[i] = (raw[i] ^ _stash[i % _slots] ^ (i & 0xFF)) & 0xFF;
  }
  return out;
}

void _dump(String label, String plain) {
  if (plain.isEmpty) {
    print('// $label — (empty)');
    print('const <int>[],\n');
    return;
  }
  final List<int> masked = _mask(plain);
  print('// $label  <= "$plain"');
  print('const <int>[${masked.join(', ')}],\n');
}

void main() {
  const String gateUrl = 'https://thunderfruits.com/config.php';
  const String gcdBase = 'https://gcdsdk.appsflyer.com/install_data/v4.0/';
  const String chromeVer = '149.0.7827.163';
  const String webkitVer = '537.36';
  const String afKey = 'xJ6xjC5seJNAobFCgVo89C';
  const String fbProject = '279039293284';

  print('=== Thunder Fruits pack_strings ===\n');
  _dump('gateEndpoint', gateUrl);
  _dump('gcdBase', gcdBase);
  _dump('chromeVer', chromeVer);
  _dump('webkitVer', webkitVer);
  _dump('afKey', afKey);
  _dump('fbProject', fbProject);
}
