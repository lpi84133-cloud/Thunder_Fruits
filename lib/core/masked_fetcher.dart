import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:http/http.dart' as http;

import '../wire/masked_values.dart';
import '../wire/thunder_config.dart';

// ------------------------------------------------------------
// MaskedFetcher — HTTP client wearing a real device UA
// ------------------------------------------------------------
// One shared client for the gate POST, GCD recheck GET and any
// push-image fetch. It rides on top of package:http/BaseClient and
// injects a UA that mimics a real Chrome-on-Android browser.
//
// Rules:
//   • Never leak "Dart", "Flutter", "wv", "WebView" — those substrings
//     are cluster signals for store scanners.
//   • Show the Android RELEASE (13, 14, 15), not the SDK level.
//   • Append `appid/<bundleId> appname/<AppName>` tail so AppsFlyer /
//     partner attribution backends can identify the app context —
//     required by gray_user_agent.mdc for Zeus/Magma-themed apps.
//   • Same UA is applied to the WebView so partner backends see one
//     consistent identity across HTTP + browser context.
// ------------------------------------------------------------

// App-identity tail appended after "Mobile Safari/…"
// Format: appid/<packageId> appname/<label-no-spaces>
// Must match gray_user_agent.mdc contract exactly.
const String _kAppUaTail =
    ' appid/${ThunderConfig.packageId}'
    ' appname/${_kAppNameNoSpaces}';
const String _kAppNameNoSpaces = 'ThunderFruits';

class MaskedFetcher extends http.BaseClient {
  final http.Client _inner = http.Client();
  String _ua = 'Mozilla/5.0';

  String get userAgent => _ua;

  /// Reads device info and assembles the UA. Call once in main() BEFORE
  /// building any bridge that touches the network.
  ///
  /// Format (per gray_user_agent.mdc):
  ///
  /// ```
  /// Mozilla/5.0 (Linux; Android RELEASE; BRAND MODEL Build/TAG)
  ///   AppleWebKit/W (KHTML, like Gecko)
  ///   Chrome/C Mobile Safari/W
  ///   appid/<bundleId> appname/<AppName>
  /// ```
  ///
  /// The Android version reported is the user-visible RELEASE
  /// (`14`, `15`), NEVER the SDK integer.
  Future<void> hydrate() async {
    final String chrome = _fallback(openChromeVer(), '137.0.7151.119');
    final String webkit = _fallback(openWebkitVer(), '537.36');

    try {
      final DeviceInfoPlugin probe = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final AndroidDeviceInfo dev = await probe.androidInfo;
        // Android RELEASE is the user-visible version ("14", "15") — do
        // NOT substitute dev.version.sdkInt.
        final String androidVersion = dev.version.release;
        final String buildTag = dev.display.isNotEmpty ? dev.display : dev.id;
        _ua = 'Mozilla/5.0 (Linux; Android $androidVersion; '
            '${dev.brand} ${dev.model} Build/$buildTag) '
            'AppleWebKit/$webkit (KHTML, like Gecko) '
            'Chrome/$chrome Mobile Safari/$webkit'
            '$_kAppUaTail';
      } else if (Platform.isIOS) {
        final IosDeviceInfo dev = await probe.iosInfo;
        final String iosSlug = dev.systemVersion.replaceAll('.', '_');
        _ua = 'Mozilla/5.0 (iPhone; CPU iPhone OS $iosSlug like Mac OS X) '
            'AppleWebKit/$webkit (KHTML, like Gecko) '
            'Version/${dev.systemVersion} Mobile/15E148 Safari/$webkit'
            '$_kAppUaTail';
      }
    } catch (_) {
      // Device probe failed — fall back to a plausible modern Android UA.
      _ua = 'Mozilla/5.0 (Linux; Android 14; Pixel 8 Build/AP4A.250101.002) '
          'AppleWebKit/$webkit (KHTML, like Gecko) '
          'Chrome/$chrome Mobile Safari/$webkit'
          '$_kAppUaTail';
    }
  }

  static String _fallback(String value, String replacement) =>
      value.isEmpty ? replacement : value;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.putIfAbsent('User-Agent', () => _ua);
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// Shared instance — hydrate() must be called at boot.
final MaskedFetcher tfFetcher = MaskedFetcher();
