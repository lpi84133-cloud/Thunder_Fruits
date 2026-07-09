import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../wire/thunder_config.dart';
import 'cellar.dart';
import 'gate_verdict.dart';
import 'masked_fetcher.dart';

// ------------------------------------------------------------
// GateCourier — POSTs the attribution body, parses the verdict
// ------------------------------------------------------------
// On a positive reply the URL + TTL are stashed in Cellar so a
// returning launch without connectivity can still open the last-known
// partner link. Failures are classified so the caller can distinguish
// a transient network hiccup (retry-worthy) from an explicit ok:false
// from the backend (commit to offline).
// ------------------------------------------------------------

class GateCourier {
  GateCourier(this._cellar);

  final Cellar _cellar;

  Future<GateVerdict> ask(Map<String, dynamic> body) async {
    final String endpoint = ThunderConfig.gateEndpoint;
    if (endpoint.isEmpty) {
      debugPrint('[GateCourier] no endpoint bytes encoded');
      return GateVerdict.reject(GateRejectKind.noEndpoint, 'no-endpoint');
    }

    debugPrint('[GateCourier] POST $endpoint  fields=${body.keys.length}');

    try {
      final dynamic response = await tfFetcher
          .post(
            Uri.parse(endpoint),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      debugPrint('[GateCourier] status=${response.statusCode} '
          'bytes=${response.bodyBytes.length}');

      if (response.statusCode != 200) {
        return GateVerdict.reject(
          GateRejectKind.server,
          'http-${response.statusCode}',
        );
      }

      Object? decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (err) {
        debugPrint('[GateCourier] json decode failed: $err');
        return GateVerdict.reject(GateRejectKind.malformed, 'bad-json');
      }
      if (decoded is! Map<String, dynamic>) {
        return GateVerdict.reject(GateRejectKind.malformed, 'not-a-map');
      }

      final GateVerdict verdict = GateVerdict.decode(decoded);
      debugPrint('[GateCourier] verdict '
          'allowed=${verdict.allowed} '
          'hasLink=${verdict.hasLink} '
          'reject=${verdict.reject}');

      if (verdict.allowed && verdict.hasLink) {
        await _cellar.writePartnerLink(verdict.link!);
        if (verdict.ttl != null) {
          await _cellar.writePartnerTtl(verdict.ttl!);
        }
      }
      return verdict;
    } catch (err) {
      debugPrint('[GateCourier] network/exception: $err');
      return GateVerdict.reject(GateRejectKind.network, err.toString());
    }
  }
}
