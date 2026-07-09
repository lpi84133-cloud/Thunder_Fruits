import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../core/masked_fetcher.dart';
import '../core/net_pulse.dart';
import '../core/signal_dock.dart';
import 'link_down_stage.dart';

// ------------------------------------------------------------
// PartnerCanvas — the gray-mode WebView container
// ------------------------------------------------------------
// Mirrors the reference gray_part `WebStage` 1:1 (see
// gray_part_flow_android-main/game/lib/veil/web_stage.dart) so warm
// push taps always land in a live WebView instead of getting
// swallowed by a stale "No Wi-Fi" panel:
//
//   • Forged User-Agent (same identity as tfFetcher).
//   • Third-party cookies + JS + inline media autoplay.
//   • Manual back-press walks page history before popping the route.
//   • Redirect-loop guard (max 3 same-frame retries).
//   • Keyboard scroll bump via visualViewport.
//   • Landscape safe-zone padding around display cut-outs.
//   • File picker channel for <input type="file"> uploads (see
//     MainActivity.kt).
//   • Live connectivity guard — on a drop we IMMEDIATELY route to
//     LinkDownStage via pushReplacement so the WebView is torn down
//     and the retry rebuilds a fresh PartnerCanvas. This matches the
//     reference "OfflineStage" flow and — critically — means warm
//     push taps that arrive while the panel is on screen always fire
//     into the freshly-mounted PartnerCanvas.onLink hook.
// ------------------------------------------------------------

const String _kFilePickerChannel = 'thundfruit/file_pick_bridge';

class PartnerCanvas extends StatefulWidget {
  const PartnerCanvas({super.key, required this.link});

  final String link;

  @override
  State<PartnerCanvas> createState() => _PartnerCanvasState();
}

class _PartnerCanvasState extends State<PartnerCanvas>
    with WidgetsBindingObserver {
  static const MethodChannel _picker = MethodChannel(_kFilePickerChannel);

  WebViewController? _ctrl;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _loadWatchdog;

  bool _spinner = true;
  bool _offlineShown = false;

  // Watchdog window. If onPageFinished doesn't fire within this
  // budget after a loadRequest (empty Cloudflare body, hung TLS,
  // ISP MITM stall, etc.) we route to LinkDownStage instead of
  // leaving the user staring at a blank WebView.
  static const Duration _kLoadBudget = Duration(seconds: 20);

  // Tracks the most recently committed main-frame URL so redirect-loop
  // errors and transient ERR_FAILED bounces can retry against a known
  // good target instead of the raw external scheme WebView just choked
  // on. Reference web_stage.dart:48/109-116.
  String? _lastMainFrame;
  int _redirectRetries = 0;

  // Redirect-loop tracker.
  final List<int> _hitTimes = <int>[];
  String? _lastHost;

  // Custom-scheme schemes we hand off to the OS instead of loading in
  // the WebView. Everything NOT in this allow-list (paytmmp://,
  // phonepe://, bankid://, upi://, tel:, mailto: ...) fires an
  // Intent so the appropriate installed app opens. Reference
  // web_stage.dart:126-138.
  static const Set<String> _kInWebSchemes = <String>{
    'http',
    'https',
    'about',
    'data',
    'blob',
    'file',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enterImmersive();
    _wireWebView();
    _wireConnectivity();
    _wireFilePickerBridge();
    // Live warm-push URL delivery: matches reference web_stage.dart:66.
    // Push URLs are one-time (see .cursor/rules/android_gray_guide.md
    // §"Push URL routing"), so we replace the current page in the
    // SAME WebView — no route swap, no state teardown.
    tfDock.onLink = _reloadIntoCurrentWebView;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (identical(tfDock.onLink, _reloadIntoCurrentWebView)) {
      tfDock.onLink = null;
    }
    _connSub?.cancel();
    _loadWatchdog?.cancel();
    super.dispose();
  }

  void _enterImmersive() {
    // Immersive-sticky hides both status and nav bars; the safe-area
    // Padding in build() still reserves room around display cut-outs.
    // Reference web_stage.dart:80-86.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _enterImmersive();
  }

  void _reloadIntoCurrentWebView(String link) {
    if (!mounted || _ctrl == null) return;
    final Uri? uri = Uri.tryParse(link);
    if (uri == null) return;
    _armWatchdog();
    _ctrl!.loadRequest(uri);
  }

  // Starts / restarts the "did the page finish?" watchdog. Cleared
  // by onPageFinished; fires _guardOffline if the WebView produced
  // no committed frame within _kLoadBudget (Cloudflare 1015 empty
  // body, TLS stall on the partner CDN, etc.).
  void _armWatchdog() {
    _loadWatchdog?.cancel();
    _loadWatchdog = Timer(_kLoadBudget, () {
      if (!mounted || _offlineShown) return;
      _guardOffline();
    });
  }

  Future<void> _launchExternal(Uri uri) async {
    try {
      // externalApplication forces the OS chooser to skip the browser
      // fallback and hand the URI to the app that owns the scheme.
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // App not installed. url_launcher throws; we silently swallow
      // so the WebView stays on the current page.
    }
  }

  void _wireFilePickerBridge() {
    _picker.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'pickFiles') {
        return null;
      }
      return null;
    });
  }

  void _wireConnectivity() {
    _connSub = Connectivity().onConnectivityChanged.listen(
      (List<ConnectivityResult> adapters) {
        final bool offline = adapters.isNotEmpty &&
            adapters.every((ConnectivityResult r) =>
                r == ConnectivityResult.none);
        if (offline) {
          // Reference web_stage.dart:70-77 — immediate switch on
          // connectivity drop, no probe.
          _openOffline();
        }
      },
    );
  }

  void _wireWebView() {
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      params = AndroidWebViewControllerCreationParams();
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final WebViewController controller =
        WebViewController.fromPlatformCreationParams(params);

    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(tfFetcher.userAgent)
      ..setBackgroundColor(const Color(0xFF000000))
      ..enableZoom(false)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int _) {},
          onPageStarted: (String url) {
            _guardLoop(url);
            _armWatchdog();
            _injectBotEvasion();
            if (mounted) setState(() => _spinner = true);
          },
          onPageFinished: (String url) async {
            _redirectRetries = 0;
            _loadWatchdog?.cancel();
            await _injectSafeCss();
            await _injectKeyboardBumper();
            if (mounted) setState(() => _spinner = false);
          },
          onHttpError: (HttpResponseError err) {
            // Only trip on the same origin as the current main frame
            // URL — sub-resources (analytics beacons, ad pixels)
            // frequently 4xx and should not tear the whole page down.
            final WebResourceRequest? req = err.request;
            final String? reqUrl = req?.uri.toString();
            if (reqUrl == null) return;
            if (_lastMainFrame != null && reqUrl != _lastMainFrame) {
              return;
            }
            final int? status = err.response?.statusCode;
            if (status == null) return;
            // 1015 (Cloudflare rate-limit), 429, 5xx and hard 4xx
            // that never render a usable body → offline stage with
            // a Retry button, matches reference "empty response"
            // recovery (gray_part web_stage.dart:109-122).
            if (status == 429 ||
                status == 403 ||
                status == 451 ||
                status >= 500) {
              _guardOffline();
            }
          },
          onWebResourceError: (WebResourceError err) {
            if (err.isForMainFrame != true) return;
            // ERR_UNKNOWN_URL_SCHEME can still slip through if the
            // page navigates to a custom scheme via meta refresh or
            // JS window.location before onNavigationRequest fires —
            // treat those as external hand-off failures, not offline.
            final String d = err.description.toLowerCase();
            if (d.contains('unknown_url_scheme') ||
                d.contains('err_unknown_url_scheme')) {
              return;
            }
            // Recover from same-URL redirect chains (max 3 attempts).
            final bool loop = d.contains('too_many_redirects') ||
                d.contains('too many redirects') ||
                err.errorCode == -1007 ||
                err.errorCode == -9;
            if (loop && _lastMainFrame != null && _redirectRetries < 3) {
              _redirectRetries++;
              _ctrl?.loadRequest(Uri.parse(_lastMainFrame!));
              return;
            }
            _guardOffline();
          },
          onNavigationRequest: (NavigationRequest req) {
            final Uri? uri = Uri.tryParse(req.url);
            if (uri == null) return NavigationDecision.prevent;
            if (_kInWebSchemes.contains(uri.scheme)) {
              if (req.isMainFrame) _lastMainFrame = req.url;
              return NavigationDecision.navigate;
            }
            _launchExternal(uri);
            return NavigationDecision.prevent;
          },
        ),
      );

    if (controller.platform is AndroidWebViewController) {
      final AndroidWebViewController android =
          controller.platform as AndroidWebViewController;
      android.setMediaPlaybackRequiresUserGesture(false);
      android.setOnPlatformPermissionRequest(
        (PlatformWebViewPermissionRequest req) => req.grant(),
      );
      AndroidWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      ).setAcceptThirdPartyCookies(android, true);
      android.setOnShowFileSelector(_handleFileSelector);
    }

    _armWatchdog();
    controller.loadRequest(Uri.parse(widget.link));
    _ctrl = controller;
  }

  // ── Redirect loop guard ──
  void _guardLoop(String url) {
    Uri? parsed;
    try {
      parsed = Uri.parse(url);
    } catch (_) {}
    if (parsed == null) return;
    final String host = parsed.host;

    final int now = DateTime.now().millisecondsSinceEpoch;
    _hitTimes.add(now);
    if (host == _lastHost) {
      _hitTimes.removeWhere((int ts) => now - ts > 2000);
      if (_hitTimes.length > 5) {
        _ctrl?.runJavaScript('window.stop();');
        _hitTimes.clear();
      }
    } else {
      _hitTimes
        ..clear()
        ..add(now);
    }
    _lastHost = host;
  }

  // Probe-then-show for WebView load errors (which can be transient).
  // Reference web_stage.dart:207-212.
  Future<void> _guardOffline() async {
    if (_offlineShown) return;
    final bool online = await NetPulse().alive();
    if (online) return;
    _openOffline();
  }

  // Immediately swaps to LinkDownStage. Retry rebuilds PartnerCanvas
  // at the last known main-frame URL — the widget.pushHub.onLink hook
  // is re-installed by the fresh initState(), so warm push taps that
  // arrive during the offline period land in the new WebView the
  // moment Retry is pressed. Reference web_stage.dart:216-232.
  void _openOffline() {
    if (_offlineShown || !mounted) return;
    _offlineShown = true;
    final String current = _lastMainFrame ?? widget.link;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext ctx) => LinkDownStage(
          onRetry: () {
            Navigator.of(ctx).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => PartnerCanvas(link: current),
              ),
            );
          },
        ),
      ),
    );
  }

  // Masks Android WebView bot-detection fingerprints so Cloudflare
  // Bot Fight Mode / 1015 rate-limit heuristics see a regular Chrome
  // browser rather than a headless WebView:
  //   • navigator.webdriver = false   (WebDriver flag used by bots/testers)
  //   • window.chrome                 (absent in WebView by default)
  //   • navigator.plugins.length > 0  (always 0 in WebView → bot signal)
  //   • navigator.languages           (real Chrome sends preferred locales)
  // Called in onPageStarted — fires before DOMContentLoaded so the
  // patch is in place before the page's own bot-check scripts run.
  void _injectBotEvasion() {
    const String js = r'''
(function(){
  try {
    if (window.__tfBotEvaded) return;
    window.__tfBotEvaded = true;

    // 1. Clear the webdriver flag that WebView sets to true.
    Object.defineProperty(navigator, 'webdriver', {
      get: function(){ return false; },
      configurable: true
    });

    // 2. Inject window.chrome — Chrome browser always has this object,
    //    WebView does not. Cloudflare checks chrome.runtime.
    if (!window.chrome) {
      window.chrome = {
        runtime: {
          onConnect: { addListener: function(){} },
          connect: function(){ return {}; }
        },
        loadTimes: function(){ return {}; },
        csi: function(){ return {}; },
        app: {}
      };
    }

    // 3. Spoof navigator.plugins so it looks non-empty (Chrome desktop
    //    typically exposes a few PPAPI plugins; mobile has fewer but > 0).
    if (!navigator.plugins || navigator.plugins.length === 0) {
      var fakeName = 'Chrome PDF Plugin';
      try {
        Object.defineProperty(navigator, 'plugins', {
          get: function(){
            var arr = [{ name: fakeName, filename: 'internal-pdf-viewer',
                         description: 'Portable Document Format', length: 1,
                         item: function(){ return null; },
                         namedItem: function(){ return null; } }];
            arr.item = function(i){ return arr[i] || null; };
            arr.namedItem = function(n){ return n === fakeName ? arr[0] : null; };
            arr.refresh = function(){};
            return arr;
          }, configurable: true
        });
      } catch(e){}
    }

    // 4. Ensure navigator.languages is set (WebView may leave it empty).
    try {
      if (!navigator.languages || navigator.languages.length === 0) {
        Object.defineProperty(navigator, 'languages', {
          get: function(){ return ['en-US', 'en']; },
          configurable: true
        });
      }
    } catch(e){}

  } catch(e){}
})();
''';
    try {
      _ctrl?.runJavaScript(js);
    } catch (_) {}
  }

  Future<void> _injectSafeCss() async {
    final EdgeInsets insets = MediaQuery.of(context).viewPadding;
    final String css =
        'body{padding-top:${insets.top}px !important;'
        'padding-bottom:${insets.bottom}px !important;'
        'box-sizing:border-box;}';
    final String js = "var s=document.createElement('style');"
        "s.innerHTML=${jsonEncode(css)};"
        "document.head.appendChild(s);";
    try {
      await _ctrl?.runJavaScript(js);
    } catch (_) {}
  }

  Future<void> _injectKeyboardBumper() async {
    const String js = '''
      (function(){
        if(window.__tfKbdWired) return;
        window.__tfKbdWired = true;
        function bring(){
          var t=document.activeElement;
          if(!t) return;
          var vp=window.visualViewport;
          if(vp){
            var r=t.getBoundingClientRect();
            var bottom=vp.offsetTop+vp.height;
            if(r.bottom>bottom-20||r.top<vp.offsetTop){
              try{t.scrollIntoView({behavior:'auto',block:'nearest'});}catch(_){}
            }
          } else {
            try{t.scrollIntoView({behavior:'auto',block:'nearest'});}catch(_){}
          }
        }
        document.addEventListener('focusin', function(e){
          if(!e.target) return;
          setTimeout(bring, 350);
        });
        if(window.visualViewport){
          var prev=window.visualViewport.height;
          window.visualViewport.addEventListener('resize', function(){
            var h=window.visualViewport.height;
            if(h<prev) setTimeout(bring,120);
            prev=h;
          });
        }
      })();
    ''';
    try {
      await _ctrl?.runJavaScript(js);
    } catch (_) {}
  }

  Future<List<String>> _handleFileSelector(
    FileSelectorParams params,
  ) async {
    try {
      final List<String>? picked = await _picker.invokeListMethod<String>(
        'pickFiles',
        <String, dynamic>{
          'multi': params.mode == FileSelectorMode.openMultiple,
          'accept': params.acceptTypes,
        },
      );
      if (picked == null || picked.isEmpty) return const <String>[];
      return picked
          .where((String p) => p.isNotEmpty)
          .map((String p) =>
              p.startsWith('content://') || p.startsWith('file://')
                  ? p
                  : Uri.file(p).toString())
          .toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  Future<bool> _backTap() async {
    if (_ctrl == null) return true;
    if (await _ctrl!.canGoBack()) {
      await _ctrl!.goBack();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final Orientation orient = MediaQuery.of(context).orientation;
    final EdgeInsets safe = MediaQuery.of(context).viewPadding;

    final EdgeInsets pad = orient == Orientation.landscape
        ? EdgeInsets.only(left: safe.left, right: safe.right)
        : EdgeInsets.zero;

    final NavigatorState nav = Navigator.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) async {
        if (didPop) return;
        final bool letPop = await _backTap();
        if (letPop && mounted) nav.maybePop();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: <Widget>[
            Padding(
              padding: pad,
              child: _ctrl == null
                  ? const SizedBox.shrink()
                  : SafeArea(
                      bottom: false,
                      child: WebViewWidget(controller: _ctrl!),
                    ),
            ),
            if (_spinner && orient == Orientation.portrait)
              const ColoredBox(
                color: Color(0x80000000),
                child: Center(
                  child: CircularProgressIndicator(
                    valueColor:
                        AlwaysStoppedAnimation<Color>(Color(0xFFFFD966)),
                    strokeWidth: 2.6,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
