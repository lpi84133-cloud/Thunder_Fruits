import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';

// ------------------------------------------------------------
// NetPulse — connectivity probe wrapper
// ------------------------------------------------------------
// Uses the OS adapter state (connectivity_plus) as the first cheap
// check, then falls back to a real DNS lookup so captive Wi-Fi portals
// and cell towers without upstream count as offline.
//
// VPN is intentionally treated as a "real" adapter — otherwise users
// who route through a VPN would see the No-Wi-Fi screen even though
// they have full internet. Bluetooth-tether and "other" are also fine.
// ------------------------------------------------------------

class NetPulse {
  NetPulse({Connectivity? plugin}) : _plugin = plugin ?? Connectivity();

  final Connectivity _plugin;

  static const Set<ConnectivityResult> _kActive = <ConnectivityResult>{
    ConnectivityResult.wifi,
    ConnectivityResult.mobile,
    ConnectivityResult.ethernet,
    ConnectivityResult.vpn,
    ConnectivityResult.bluetooth,
    ConnectivityResult.other,
  };

  /// True when the device has SOME live network adapter AND a DNS
  /// lookup succeeds within 7 seconds. See gray_part_pitfalls.md §3.
  Future<bool> alive() async {
    final List<ConnectivityResult> adapters =
        await _plugin.checkConnectivity();
    if (!adapters.any(_kActive.contains)) return false;

    try {
      final List<InternetAddress> resolved = await InternetAddress.lookup(
        'one.one.one.one',
      ).timeout(const Duration(seconds: 7));
      return resolved.isNotEmpty && resolved.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Stream<List<ConnectivityResult>> get flow => _plugin.onConnectivityChanged;
}
