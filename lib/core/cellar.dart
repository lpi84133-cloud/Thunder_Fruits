import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ------------------------------------------------------------
// Cellar — persistence facade (prefs + secure storage)
// ------------------------------------------------------------
// Boolean flags + numeric TTLs live in SharedPreferences (cheap, sync
// after warmUp). Actual URLs live in EncryptedSharedPreferences /
// Keychain via flutter_secure_storage so a rooted device can't dump
// them from a plain prefs XML file.
//
// Keys are deliberately neutral / abbreviated so a prefs dump doesn't
// reveal intent.
// ------------------------------------------------------------

enum ShellChannel {
  virgin, // no verdict yet
  partner, // gate said YES → WebView on every launch
  offline, // gate said NO → game on every launch
}

extension ShellChannelWire on ShellChannel {
  String get token {
    switch (this) {
      case ShellChannel.virgin:
        return '';
      case ShellChannel.partner:
        return 'ptn';
      case ShellChannel.offline:
        return 'off';
    }
  }

  static ShellChannel parse(String? raw) {
    switch (raw) {
      case 'ptn':
        return ShellChannel.partner;
      case 'off':
        return ShellChannel.offline;
      default:
        return ShellChannel.virgin;
    }
  }
}

class Cellar {
  Cellar({FlutterSecureStorage? secure})
      : _secure = secure ?? const FlutterSecureStorage();

  // Keys — obfuscated / abbreviated on purpose.
  static const String _kChannel = 'tf_ch_v2';
  static const String _kPartnerLink = 'tf_pl_blob';
  static const String _kPartnerTtl = 'tf_pl_ttl';
  static const String _kInviteBackoff = 'tf_inv_back';
  static const String _kPushAllowed = 'tf_push_ok';
  static const String _kPushBlockedOs = 'tf_push_os_no';
  static const String _kPendingPushLink = 'tf_ppl_blob';
  static const String _kOrganicAttempts = 'tf_vrg_atmpt';

  late SharedPreferences _prefs;
  final FlutterSecureStorage _secure;

  Future<void> hydrate() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // ── Shell channel (persisted verdict) ──
  ShellChannel readChannel() =>
      ShellChannelWire.parse(_prefs.getString(_kChannel));

  Future<void> writeChannel(ShellChannel value) =>
      _prefs.setString(_kChannel, value.token);

  // ── Cached partner link (secure) ──
  Future<String?> readPartnerLink() => _secure.read(key: _kPartnerLink);

  Future<void> writePartnerLink(String value) =>
      _secure.write(key: _kPartnerLink, value: value);

  int? readPartnerTtl() => _prefs.getInt(_kPartnerTtl);

  Future<void> writePartnerTtl(int unixSecs) =>
      _prefs.setInt(_kPartnerTtl, unixSecs);

  bool partnerLinkExpired() {
    final int? ttl = readPartnerTtl();
    if (ttl == null) return true;
    return _now() >= ttl;
  }

  // ── Push permission book-keeping ──
  bool pushAllowed() => _prefs.getBool(_kPushAllowed) ?? false;

  Future<void> markPushAllowed(bool value) =>
      _prefs.setBool(_kPushAllowed, value);

  /// True once the user denied the OS dialog once — Android will never
  /// show it again, so we must stop reprompting.
  bool pushBlockedByOs() => _prefs.getBool(_kPushBlockedOs) ?? false;

  Future<void> markPushBlockedByOs() =>
      _prefs.setBool(_kPushBlockedOs, true);

  int? readInviteBackoff() => _prefs.getInt(_kInviteBackoff);

  Future<void> writeInviteBackoff(int unixSecs) =>
      _prefs.setInt(_kInviteBackoff, unixSecs);

  /// Whether to display the subscribe promo before the WebView.
  bool shouldOfferSubscribe() {
    if (pushAllowed()) return false;
    if (pushBlockedByOs()) return false;
    final int? until = readInviteBackoff();
    if (until == null) return true;
    return _now() >= until;
  }

  // ── Organic-verdict attempt counter ──
  // Tracks how many times the gate has returned an organic verdict
  // while the channel is still virgin. Used by EntryPilot to give a
  // paid install with a slow Play Install Referrer a second chance
  // before committing to the offline (white-only) channel.
  int readOrganicAttempts() => _prefs.getInt(_kOrganicAttempts) ?? 0;

  Future<void> writeOrganicAttempts(int value) =>
      _prefs.setInt(_kOrganicAttempts, value);

  Future<void> resetOrganicAttempts() => _prefs.remove(_kOrganicAttempts);

  // ── One-shot pending push URL ──
  Future<void> stashPendingPushLink(String? link) async {
    if (link == null) {
      await _secure.delete(key: _kPendingPushLink);
    } else {
      await _secure.write(key: _kPendingPushLink, value: link);
    }
  }

  Future<String?> pluckPendingPushLink() async {
    final String? link = await _secure.read(key: _kPendingPushLink);
    if (link != null) {
      await _secure.delete(key: _kPendingPushLink);
    }
    return link;
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;
}
