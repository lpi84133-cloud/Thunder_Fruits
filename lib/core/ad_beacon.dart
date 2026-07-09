import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appsflyer_sdk/appsflyer_sdk.dart';
import 'package:flutter/foundation.dart';

import '../wire/masked_values.dart';
import '../wire/thunder_config.dart';
import 'masked_fetcher.dart';

// ------------------------------------------------------------
// AdBeacon — AppsFlyer attribution + deep-link collector
// ------------------------------------------------------------
// Wires the three AF callbacks (install conversion, deep link, app
// open) and folds their payloads into the gate request body. When the
// AppsFlyer dev key is not yet configured the bridge short-circuits
// so the app doesn't stall for 30 s before falling back to the game.
//
// Organic false-positive fix: if AF first reports af_status=Organic
// on a paid install, we wait a few seconds and hit the GCD endpoint
// directly to get the real attribution.
// ------------------------------------------------------------

class AdBeacon {
  AppsflyerSdk? _sdk;

  Map<String, dynamic>? _installBag;
  Map<String, dynamic>? _openBag;
  Map<String, dynamic>? _deepBag;

  final Completer<Map<String, dynamic>> _installGate =
      Completer<Map<String, dynamic>>();
  final Completer<void> _deepGate = Completer<void>();

  bool _lit = false;

  Future<void> spark() async {
    if (_lit) return;
    _lit = true;

    final String devKey = ThunderConfig.attributionKey;
    if (devKey.isEmpty) {
      _finishInstall(<String, dynamic>{});
      _finishDeep();
      return;
    }

    final AppsFlyerOptions opts = AppsFlyerOptions(
      afDevKey: devKey,
      appId: ThunderConfig.appStoreNumeric,
      showDebug: kDebugMode,
      timeToWaitForATTUserAuthorization: 10,
    );

    final AppsflyerSdk sdk = AppsflyerSdk(opts);
    _sdk = sdk;

    sdk.onInstallConversionData((dynamic raw) async {
      final Map<String, dynamic> load = _harvest(raw);
      final String? status = load['af_status']?.toString();
      debugPrint('[AdBeacon] conversion status=$status keys=${load.keys.length}');
      if (status == 'Organic') {
        await Future<void>.delayed(
          Duration(seconds: ThunderConfig.organicRecheckSecs),
        );
        final Map<String, dynamic>? refined = await _gcdRefine();
        _installBag = refined ?? load;
        debugPrint('[AdBeacon] organic recheck → refined=${refined != null}');
      } else {
        _installBag = load;
      }
      _finishInstall(_installBag ?? <String, dynamic>{});
    });

    sdk.onAppOpenAttribution((dynamic raw) {
      _openBag = _harvest(raw);
    });

    sdk.onDeepLinking((DeepLinkResult res) {
      final Map<String, dynamic>? click = res.deepLink?.clickEvent;
      if (click != null) {
        _deepBag = Map<String, dynamic>.from(click);
      }
      _finishDeep();
    });

    try {
      await sdk.initSdk(
        registerConversionDataCallback: true,
        registerOnAppOpenAttributionCallback: true,
        registerOnDeepLinkingCallback: true,
      );
    } catch (_) {
      _finishInstall(<String, dynamic>{});
      _finishDeep();
    }
  }

  Future<Map<String, dynamic>> awaitInstall({int seconds = 30}) {
    return _installGate.future.timeout(
      Duration(seconds: seconds),
      onTimeout: () => <String, dynamic>{},
    );
  }

  Future<void> awaitDeep() {
    return _deepGate.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {},
    );
  }

  Future<String?> uid() async {
    if (_sdk == null) return null;
    try {
      return await _sdk!.getAppsFlyerUID();
    } catch (_) {
      return null;
    }
  }

  /// Composes the flat JSON body posted to the config endpoint.
  Future<Map<String, dynamic>> buildDossier({
    required String locale,
    String? pushToken,
  }) async {
    final Map<String, dynamic> body = <String, dynamic>{};

    if (_installBag != null) body.addAll(_installBag!);
    _deepBag?.forEach((String k, dynamic v) => body.putIfAbsent(k, () => v));
    _openBag?.forEach((String k, dynamic v) => body.putIfAbsent(k, () => v));

    body['af_id'] = await uid() ?? '';
    body['bundle_id'] = ThunderConfig.packageId;
    body['os'] = Platform.isAndroid ? 'Android' : 'iOS';
    body['store_id'] = ThunderConfig.storeListingId;
    body['locale'] = locale;

    if (pushToken != null && pushToken.isNotEmpty) {
      body['push_token'] = pushToken;
    }
    final String proj = ThunderConfig.messagingProject;
    if (proj.isNotEmpty) {
      body['firebase_project_id'] = proj;
    }

    if (kDebugMode) {
      debugPrint('[AdBeacon] dossier: ${jsonEncode(body)}');
    }
    return body;
  }

  Future<Map<String, dynamic>?> _gcdRefine() async {
    try {
      final String? device = await uid();
      if (device == null) return null;
      final String appId = Platform.isIOS
          ? ThunderConfig.appStoreNumeric
          : ThunderConfig.packageId;
      final String url = openGcdUrl(appId: appId, deviceId: device);
      if (url.isEmpty) return null;

      final dynamic res = await tfFetcher
          .get(
            Uri.parse(url),
            headers: <String, String>{
              'authorization': 'Bearer ${ThunderConfig.attributionKey}',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  void _finishInstall(Map<String, dynamic> data) {
    if (!_installGate.isCompleted) _installGate.complete(data);
  }

  void _finishDeep() {
    if (!_deepGate.isCompleted) _deepGate.complete();
  }

  static Map<String, dynamic> _harvest(dynamic raw) {
    if (raw is! Map) return <String, dynamic>{};
    final dynamic inner = raw['payload'] ?? raw['data'] ?? raw;
    if (inner is Map) {
      return inner.map(
        (dynamic k, dynamic v) => MapEntry<String, dynamic>(k.toString(), v),
      );
    }
    return <String, dynamic>{};
  }
}
