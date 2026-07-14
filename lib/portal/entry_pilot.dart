import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter/foundation.dart';

import '../core/ad_beacon.dart';
import '../core/cellar.dart';
import '../core/gate_courier.dart';
import '../core/gate_verdict.dart';
import '../core/insight.dart';
import '../core/net_pulse.dart';
import '../core/signal_dock.dart';
import '../curtain/link_down_stage.dart';
import '../curtain/partner_canvas.dart';
import '../curtain/subscribe_promo.dart';
import '../game/item_type.dart';
import '../game/level.dart';
import '../screens/home_screen.dart';
import '../services/storage_service.dart';
import '../widgets/animated_dots_text.dart';
import '../widgets/game_image.dart';
import '../widgets/loading_progress_bar.dart';
import '../wire/thunder_config.dart';

// ------------------------------------------------------------
// EntryPilot — the app root that decides gray vs white
// ------------------------------------------------------------
// Renders the exact same visual language as the game's loading screen
// (Vertical_/Horizontal_Loading_Screen backdrop + logo + progress bar
// + "Loading..." + %) while, in parallel, running:
//
//   • game-side asset precaching (so HomeScreen boots snappily),
//   • gray-part gate resolution (AppsFlyer install, config.php POST).
//
// The overall budget is capped at 9 s — after that we always route
// forward, even if attribution didn't finish. If gate says
// partner+link → SubscribePromo/PartnerCanvas. Otherwise → HomeScreen.
// Offline first-launch: no attribution attempted; we go straight to
// the game (TZ: "Белая часть должна запускаться даже без интернета").
// ------------------------------------------------------------

class EntryPilot extends StatefulWidget {
  const EntryPilot({super.key});

  @override
  State<EntryPilot> createState() => _EntryPilotState();
}

class _EntryPilotState extends State<EntryPilot>
    with SingleTickerProviderStateMixin {
  // Overall loading budget. Sized to accommodate a virgin+online boot
  // where we wait for AppsFlyer install data (up to
  // ThunderConfig.firstLaunchAttribBudget = 15 s) followed by the
  // config gate POST (~2 s). Non-virgin / returning boots finish in
  // well under 2 s and never come close to this cap.
  static const Duration _hardDeadline = Duration(seconds: 22);

  final Cellar _cellar = Cellar();
  final AdBeacon _beacon = AdBeacon();
  // SignalDock is a global singleton (tfDock) — the FCM listeners it
  // installs must survive across EntryPilot rebuilds, otherwise warm
  // push taps arrive at a dead callback the moment we route out of
  // the loading screen. We just attach the cellar here.
  final SignalDock _dock = tfDock;
  late final GateCourier _courier = GateCourier(_cellar);
  final NetPulse _pulse = NetPulse();

  late final AnimationController _bar;
  bool _routed = false;

  // Fire-and-forget spark futures we hand out in Stage 1; awaited
  // during Stage 3 so a cold-tap push has definitely landed in Cellar
  // before we call pluckPendingPushLink().
  Future<void>? _dockReady;
  Future<void>? _beaconReady;

  @override
  void initState() {
    super.initState();
    _bar = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 0.0,
    );

    Insight.screen('loading');

    // The loading canvas alone follows device rotation; the game and
    // WebView routes lock/unlock as needed downstream.
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    WidgetsBinding.instance.addPostFrameCallback((_) => _pilot());
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  Future<void> _pilot() async {
    // Race the full boot sequence against the hard deadline so a stuck
    // AppsFlyer callback can never freeze the app at 60 %.
    await Future.any(<Future<void>>[
      _driveBoot(),
      Future<void>.delayed(_hardDeadline),
    ]);
    await _seal();
  }

  Future<void> _driveBoot() async {
    // Stage 1 — persistence + connectivity probe + fire the ad and
    // push SDKs EARLY (parallel with everything else) so their
    // callbacks have the longest possible head-start before Stage 4
    // has to consume them. (0 → 20 %)
    //
    // Deep-link intents (OneLink, thunderfruits://) are consumed by
    // the AppsFlyer SDK itself via onDeepLinking — see AdBeacon —
    // and their payloads flow into the gate body as part of the
    // regular attribution merge. No custom intent bridge is needed.
    bool online = false;
    await _tick(0.2, work: () async {
      await _cellar.hydrate();
      _dock.attach(_cellar);

      final List<Future<void>> jobs = <Future<void>>[
        _safe(_storageWarm),
        _pulse.alive().then((bool v) => online = v),
      ];
      await Future.wait(jobs);
      // Non-blocking spark: we only need attribution callbacks to
      // start flowing, not to complete before Stage 2 unlocks. We
      // stash the futures so Stage 3 can await dock init before
      // pulling any cold-tap push link out of Cellar.
      if (online) {
        _beaconReady = _safe(_beacon.spark);
        _dockReady = _safe(_dock.spark);
      }
    }, minVisual: const Duration(milliseconds: 240));

    // Stage 2 — gameplay assets.  (20 → 55 %)
    await _tick(0.55, work: () async {
      await Future.wait(<Future<void>>[
        _safe(_precacheFruits),
        _safe(_precacheContainers),
      ]);
    }, minVisual: const Duration(milliseconds: 380));

    // Stage 3 — UI assets + first level warm-up. Waits on the dock
    // init future so a cold-tap push has been persisted to Cellar
    // before we drain the pending link.
    //           (55 → 85 %)
    String? pendingPush;
    ShellChannel saved = ShellChannel.virgin;
    await _tick(0.85, work: () async {
      await Future.wait(<Future<void>>[
        _safe(_precacheBackdrops),
        _safe(_precacheZeus),
        _safe(_prepareFirstLevel),
        ?_dockReady,
      ]);
      saved = _cellar.readChannel();
      pendingPush = await _cellar.pluckPendingPushLink();
    }, minVisual: const Duration(milliseconds: 460));

    // Stage 4 — resolve destination. Timeout > attribution budget so
    // a virgin+online boot has enough headroom to wait on AppsFlyer's
    // install callback (up to 15 s) + gate POST (~2 s) before this
    // stage is cut short. Other branches resolve in milliseconds.
    await _tick(0.99, work: () async {
      _plannedDest = await _resolveDestination(
        online: online,
        saved: saved,
        pendingPush: pendingPush,
      );
    }, minVisual: const Duration(milliseconds: 300),
       timeout: const Duration(seconds: 20));
  }

  _Dest? _plannedDest;

  /// Routing table (per android_gray_guide.md §"Gray Flow State Machine"):
  ///
  /// | channel        | online | outcome                                   |
  /// |----------------|--------|-------------------------------------------|
  /// | virgin         | no     | LinkDownStage — retry re-enters EntryPilot;
  /// |                |        | we DO NOT commit `offline` yet so a paid   |
  /// |                |        | OneLink install still gets a chance to     |
  /// |                |        | become gray once Wi-Fi comes back.         |
  /// | virgin         | yes    | attribution + gate:                       |
  /// |                |        |   ok+url → partner (WebView)              |
  /// |                |        |   ANY other outcome (ok:false, HTTP≠200,  |
  /// |                |        |   network err, no attribution, no        |
  /// |                |        |   endpoint) → commit offline → GAME.      |
  /// |                |        |   LinkDownStage is NEVER used post-gate.  |
  /// | partner        | any    | cached partner link (or pending push);    |
  /// |                |        | if none available AND offline → LinkDown; |
  /// |                |        | if none AND online → game (safety net).   |
  /// | offline        | any    | straight to game — TZ contract that the   |
  /// |                |        | white part must launch even without Wi-Fi.|
  Future<_Dest> _resolveDestination({
    required bool online,
    required ShellChannel saved,
    required String? pendingPush,
  }) async {
    if (saved == ShellChannel.partner) {
      // Reference contract (android_gray_guide.md §"Push URL routing"
      // + line 613-614): a pending push link WINS over both the
      // cached partner URL and any fresh gate reply. It's one-time,
      // so pluckPendingPushLink() already cleared the stash.
      if (pendingPush != null) {
        debugPrint('[EntryPilot] cold push → PartnerCanvas($pendingPush)');
        Insight.event('route_push_link');
        return _Dest.partner(pendingPush);
      }
      final String? cached = await _cellar.readPartnerLink();
      if (cached != null && cached.isNotEmpty) {
        Insight.event('route_cached_link');
        return _Dest.partner(cached);
      }
      // Partner channel but the cached link is gone AND we are offline
      // → LinkDownStage; user can wait for Wi-Fi and hit retry.
      if (!online) return const _Dest.linkDown();
      // Online but no cached link — probably storage was wiped. Give
      // the game rather than a dead-end so the user isn't stuck.
      return const _Dest.game();
    }

    // Offline-committed users never see partner content per reference
    // "AppMode.offline is permanent" rule — push URLs are dropped.
    if (saved == ShellChannel.offline) return const _Dest.game();

    // Virgin + offline: this is the paid-install-with-Wi-Fi-off case
    // from the TZ. Show the No-Wi-Fi screen; DO NOT persist the offline
    // channel because we still owe the user an attribution attempt
    // once Wi-Fi returns.
    if (!online) return const _Dest.linkDown();

    // Virgin + online → attribution + gate. Make sure the ad SDK has
    // finished registering its callbacks before we start waiting on
    // them — otherwise awaitInstall would time out on a completer
    // that literally cannot be signalled yet.
    if (_beaconReady != null) {
      await _beaconReady!;
    }
    debugPrint('[EntryPilot] awaiting attribution for up to '
        '${ThunderConfig.firstLaunchAttribBudget}s');
    final Map<String, dynamic> install =
        await _beacon.awaitInstall(seconds: ThunderConfig.firstLaunchAttribBudget);
    await _beacon.awaitDeep();

    // "Attribution complete" means AppsFlyer actually delivered a
    // conversion payload with a known status. If empty, the SDK never
    // fired — usually because Google Play Install Referrer hasn't
    // been read yet (fresh install right after Wi-Fi came back).
    final bool haveAttribution =
        install.isNotEmpty && install.containsKey('af_status');
    debugPrint('[EntryPilot] attribution ready=$haveAttribution '
        'keys=${install.length}');

    final Map<String, dynamic> body = await _beacon.buildDossier(
      locale: PlatformDispatcher.instance.locale.toLanguageTag(),
      pushToken: _dock.token,
    );
    body.addAll(install);

    // Identify the session by AppsFlyer id and attach attribution tags
    // so Clarity dashboard can be sliced per acquired user.
    Insight.identify(
      body['af_id']?.toString(),
      tags: <String, String>{
        'af_status': body['af_status']?.toString() ?? '',
        'media_source': body['media_source']?.toString() ?? '',
        'campaign': body['campaign']?.toString() ?? '',
        'os': body['os']?.toString() ?? '',
        'locale': body['locale']?.toString() ?? '',
      },
    );

    final GateVerdict verdict = await _courier.ask(body);
    debugPrint('[EntryPilot] gate verdict='
        'allowed=${verdict.allowed} link=${verdict.hasLink} '
        'reject=${verdict.reject} note=${verdict.note}');

    if (verdict.allowed && verdict.hasLink) {
      await _cellar.writeChannel(ShellChannel.partner);
      await _cellar.resetOrganicAttempts();
      // Pending push URL beats the fresh gate URL — per reference
      // §"Push URL routing" contract, push links are one-time and
      // must be honoured if present.
      return _Dest.partner(pendingPush ?? verdict.link!);
    }

    // Reject path — per android_gray_guide.md §"Config Request Contract" §9:
    //   "First install — never fetched a successful url before:
    //    Config request fails ⇒ set AppMode.offline permanently.
    //    Launch the game screen."
    //
    // A virgin user reaching this point already passed the connectivity
    // gate (line 235 above catches offline), so any gate-side failure —
    // whether it's an explicit ok:false, a 4xx/5xx, a network hiccup,
    // malformed JSON, or missing endpoint — is a "no WebView for you"
    // signal. In every case we commit offline and route to the WHITE
    // GAME. LinkDown is only for connectivity failures BEFORE the gate
    // call (handled at line 235), never after.
    //
    // This matches the reference gray_part flow_router.dart _firstRun():
    //   else { await widget.vault.writeMode(ShellMode.native);
    //          await _goNative(...); }

    debugPrint('[EntryPilot] gate did not grant partner link '
        '(haveAttribution=$haveAttribution reject=${verdict.reject}) '
        '→ commit offline → game');
    await _cellar.writeChannel(ShellChannel.offline);
    await _cellar.resetOrganicAttempts();
    return const _Dest.game();
  }

  Future<void> _seal() async {
    if (_routed) return;
    if (mounted && _bar.value < 1.0) {
      try {
        await _bar.animateTo(
          1.0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;

    final _Dest dest = _plannedDest ?? const _Dest.game();
    _routeTo(dest);
  }

  void _routeTo(_Dest dest) {
    if (_routed || !mounted) return;
    _routed = true;
    final NavigatorState nav = Navigator.of(context);

    switch (dest.kind) {
      case _DestKind.game:
        Insight.tag('run_mode', 'native');
        Insight.event('route_native');
        SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
        nav.pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const HomeScreen()),
        );
        break;
      case _DestKind.partner:
        Insight.tag('run_mode', 'web');
        Insight.event('route_web');
        if (_cellar.shouldOfferSubscribe()) {
          nav.pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => SubscribePromo(
                dock: _dock,
                cellar: _cellar,
                link: dest.link!,
              ),
            ),
          );
        } else {
          // Returning user skipped invite screen — classify permission state
          // so the notif_permission tag is never blank in the dashboard.
          final String permState = _cellar.pushAllowed()
              ? 'granted'
              : _cellar.pushBlockedByOs()
                  ? 'os_denied'
                  : 'snoozed';
          Insight.tag('notif_permission', permState);
          nav.pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => PartnerCanvas(link: dest.link!),
            ),
          );
        }
        break;
      case _DestKind.linkDown:
        Insight.event('route_offline');
        nav.pushReplacement(
          MaterialPageRoute<void>(
            // Use LinkDownStage's own BuildContext for the retry so
            // that navigation still works after EntryPilot's own
            // State has already been disposed by pushReplacement.
            builder: (BuildContext ctx) => LinkDownStage(
              onRetry: () {
                Navigator.of(ctx).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => const EntryPilot(),
                  ),
                );
              },
            ),
          ),
        );
        break;
    }
  }

  // ── Stage helpers ──────────────────────────────────────────
  Future<void> _tick(
    double target, {
    required Future<void> Function() work,
    required Duration minVisual,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_routed || !mounted) return;
    await Future.wait<void>(<Future<void>>[
      _safe(() => work().timeout(timeout)),
      Future<void>.delayed(minVisual),
    ]);
    if (_routed || !mounted) return;
    await _bar.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
    );
  }

  Future<void> _safe(Future<void> Function() work) async {
    try {
      await work();
    } catch (_) {
      // Every stage is best-effort — one failure never blocks boot.
    }
  }

  Future<void> _storageWarm() async {
    final StorageService storage = await StorageService.instance();
    await storage.ensureFreshDay();
  }

  Future<void> _precacheFruits() async {
    if (!mounted) return;
    for (final ItemType t in ItemType.values) {
      if (!mounted) return;
      await _precache(t.assetPath, AssetDecodeSize.itemIcon);
    }
  }

  Future<void> _precacheContainers() async {
    if (!mounted) return;
    const List<String> containers = <String>[
      'assets/golden_woven_basket_asset.webp',
      'assets/Greek_vase_asset.webp',
      'assets/golden_Thunder_Vessel_asset.webp',
    ];
    for (final String p in containers) {
      if (!mounted) return;
      await _precache(p, AssetDecodeSize.containerArt);
    }
  }

  Future<void> _precacheBackdrops() async {
    if (!mounted) return;
    const List<String> bg = <String>[
      'assets/bg1_asset.webp',
      'assets/bg2_asset.webp',
      'assets/bg3_asset.webp',
    ];
    for (final String p in bg) {
      if (!mounted) return;
      await _precache(p, 900);
    }
  }

  Future<void> _precacheZeus() async {
    if (!mounted) return;
    const List<String> zeus = <String>[
      'assets/Zeus_standing_asset.webp',
      'assets/Zeus_joyful_asset.webp',
      'assets/Zeus_angry_asset.webp',
    ];
    for (final String p in zeus) {
      if (!mounted) return;
      await _precache(p, AssetDecodeSize.zeus);
    }
    if (!mounted) return;
    await _precache('assets/Game_Name.webp', AssetDecodeSize.logo);
  }

  Future<void> _prepareFirstLevel() async {
    final StorageService storage = await StorageService.instance();
    LevelGenerator().generate(storage.currentLevel);
  }

  Future<void> _precache(String path, int decodeSize) async {
    try {
      await precacheImage(gameImageProvider(path, decodeSize: decodeSize), context);
    } catch (_) {}
  }

  // ── Visuals (mirrors screens/loading_screen.dart) ──────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: OrientationBuilder(
        builder: (BuildContext ctx, Orientation orient) {
          final bool portrait = orient == Orientation.portrait;
          final Size size = MediaQuery.sizeOf(ctx);
          final String bg = portrait
              ? 'assets/Vertical_Loading_Screen.webp'
              : 'assets/Horizontal_Loading_Screen.webp';
          final double barW = portrait ? size.width * 0.7 : size.width * 0.5;
          const double barH = 18.0;
          const double labelSize = 24.0;
          const double pctSize = 21.0;
          final int screenPx =
              (size.width * MediaQuery.devicePixelRatioOf(ctx)).round();

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              GameImage(bg, decodeSize: screenPx, fit: BoxFit.cover),
              Align(
                alignment: portrait
                    ? const Alignment(0, 0.8)
                    : const Alignment(0, 0.62),
                child: AnimatedBuilder(
                  animation: _bar,
                  builder: (BuildContext _, Widget? _) {
                    final int percent =
                        (_bar.value * 100).clamp(0, 100).round();
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: barW < 170 ? 170 : barW,
                          child: const Center(
                            child: AnimatedDotsText(
                              text: 'Loading',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: labelSize,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                                shadows: <Shadow>[
                                  Shadow(color: Colors.black87, blurRadius: 8),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        LoadingProgressBar(
                          progress: _bar.value,
                          width: barW,
                          height: barH,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$percent%',
                          style: const TextStyle(
                            color: Color(0xFFFFD54A),
                            fontSize: pctSize,
                            fontWeight: FontWeight.w800,
                            shadows: <Shadow>[
                              Shadow(color: Colors.black87, blurRadius: 8),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ── Route decision plumbing ──────────────────────────────────
enum _DestKind { game, partner, linkDown }

class _Dest {
  const _Dest._(this.kind, this.link);
  const _Dest.game() : this._(_DestKind.game, null);
  const _Dest.partner(String url) : this._(_DestKind.partner, url);
  const _Dest.linkDown() : this._(_DestKind.linkDown, null);

  final _DestKind kind;
  final String? link;
}
