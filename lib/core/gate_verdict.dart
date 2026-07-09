// ------------------------------------------------------------
// GateVerdict — parsed reply from the config endpoint
// ------------------------------------------------------------
// Callers must treat a `serverSaidNo` reject as "commit to offline
// and route to game". Any other reject kind (network, timeout, bad
// JSON) is transient and should route the user to LinkDownStage so
// they can retry once connectivity settles — never persist offline on
// a transient failure or a returning paid user would be stuck on
// the game after a single Wi-Fi hiccup.
// ------------------------------------------------------------

enum GateRejectKind {
  none,
  network, // exception thrown / socket dead / timeout
  server, // http status != 200
  malformed, // 200 OK but body isn't valid JSON / not a map
  noEndpoint, // config endpoint bytes not yet encoded
  serverSaidNo, // valid JSON with ok:false — permanent no
  serverSaidYesButNoLink, // ok:true but url missing — treat as no
}

class GateVerdict {
  const GateVerdict({
    required this.allowed,
    required this.link,
    required this.ttl,
    required this.note,
    required this.reject,
  });

  final bool allowed;
  final String? link;
  final int? ttl;
  final String note;
  final GateRejectKind reject;

  bool get hasLink => link != null && link!.trim().isNotEmpty;

  /// True only when the config endpoint answered explicitly that this
  /// user is NOT a partner install. Transient failures return false so
  /// callers know to give the user another shot.
  bool get committedNo =>
      reject == GateRejectKind.serverSaidNo ||
      reject == GateRejectKind.serverSaidYesButNoLink;

  factory GateVerdict.reject(GateRejectKind kind, String reason) => GateVerdict(
        allowed: false,
        link: null,
        ttl: null,
        note: reason,
        reject: kind,
      );

  factory GateVerdict.decode(Map<String, dynamic> body) {
    final bool ok = body['ok'] == true;
    final Object? rawUrl = body['url'];
    final Object? rawTtl = body['expires'];
    final String? link = rawUrl is String && rawUrl.trim().isNotEmpty
        ? rawUrl.trim()
        : null;
    final int? ttl =
        rawTtl is int ? rawTtl : (rawTtl is num ? rawTtl.toInt() : null);

    if (!ok) {
      return GateVerdict(
        allowed: false,
        link: null,
        ttl: null,
        note: (body['message'] as String?) ?? '',
        reject: GateRejectKind.serverSaidNo,
      );
    }
    if (link == null) {
      return GateVerdict(
        allowed: true,
        link: null,
        ttl: ttl,
        note: (body['message'] as String?) ?? '',
        reject: GateRejectKind.serverSaidYesButNoLink,
      );
    }
    return GateVerdict(
      allowed: true,
      link: link,
      ttl: ttl,
      note: (body['message'] as String?) ?? '',
      reject: GateRejectKind.none,
    );
  }
}
