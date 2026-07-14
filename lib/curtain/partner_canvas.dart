import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../core/insight.dart';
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

  // Clarity funnel flags (clarity_analytics.mdc §4).
  bool _offerReached = false; // first successful main-frame load happened
  bool _pageHadError = false; // reset each navigation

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
    Insight.screen('web');
    Insight.event('web_open');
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
    if (state == AppLifecycleState.resumed) {
      _enterImmersive();
      Insight.event('web_foreground');
    } else if (state == AppLifecycleState.paused) {
      Insight.event('web_background');
    }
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
            _pageHadError = false;
            if (mounted) setState(() => _spinner = true);
          },
          onPageFinished: (String url) async {
            _redirectRetries = 0;
            _loadWatchdog?.cancel();
            await _injectSafeCss();
            await _injectKeyboardBumper();
            await _installInsightProbe();
            _trackWebPage(url);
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
            final String d = err.description.toLowerCase();
            if (d.contains('unknown_url_scheme') ||
                d.contains('err_unknown_url_scheme')) {
              return;
            }
            // Redirect-loop recovery (max 3 attempts).
            final bool loop = d.contains('too_many_redirects') ||
                d.contains('too many redirects') ||
                err.errorCode == -1007 ||
                err.errorCode == -9;
            if (loop && _lastMainFrame != null && _redirectRetries < 3) {
              _redirectRetries++;
              _ctrl?.loadRequest(Uri.parse(_lastMainFrame!));
              return;
            }
            // Clarity error tracking.
            _pageHadError = true;
            final String reason = _classifyWebError(err);
            final String failed = _lastMainFrame ?? widget.link;
            final String host = Uri.tryParse(failed)?.host ?? '';
            Insight.event('web_error');
            Insight.tag('web_error_reason', reason);
            Insight.tag('web_last_error', '${err.errorCode}:${err.description}');
            if (host.isNotEmpty) Insight.tag('web_error_host', host);
            if (!_offerReached) {
              Insight.event('web_offer_unreachable');
              Insight.tag('offer_reached', 'false');
              Insight.tag('offer_unreachable_reason', reason);
            } else {
              Insight.event('web_error_after_load');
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
            // External custom-scheme hand-off (paytmmp, phonepe, bankid…).
            Insight.event('web_external');
            Insight.tag('web_external_scheme', uri.scheme);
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

  // ── Clarity funnel helpers (clarity_analytics.mdc §4) ────────────

  static final RegExp _depositRx = RegExp(
    r'(deposit|cashier|top.?up|replenish|payment|checkout|wallet|пополн|депозит|касс|оплат|внести|платеж)',
    caseSensitive: false,
  );
  static final RegExp _registerRx = RegExp(
    r'(sign.?up|regist|create.?account|onboarding|регистрац|зарегистр)',
    caseSensitive: false,
  );
  static final RegExp _loginRx = RegExp(
    r'(sign.?in|log.?in|log.?on|/auth\b|authoriz|войти|вход|авториз)',
    caseSensitive: false,
  );

  void _trackWebPage(String url) {
    final Uri? uri = Uri.tryParse(url);
    Insight.screenName(
        'web:${uri == null ? url : '${uri.host}${uri.path}'}');
    Insight.event('web_page');
    Insight.tag('web_last_url', url);
    if (!_offerReached && !_pageHadError) {
      _offerReached = true;
      Insight.event('web_offer_reached');
      Insight.tag('offer_reached', 'true');
      if (uri?.host != null) {
        Insight.tag('offer_host', uri!.host);
      }
    }
    if (_depositRx.hasMatch(url)) {
      Insight.event('web_cashier_page');
      Insight.tag('reached_cashier', 'true');
    }
    _trackAuthPage(url);
  }

  void _trackAuthPage(String url) {
    if (_registerRx.hasMatch(url)) {
      Insight.event('web_register_page');
      Insight.tag('reached_register', 'true');
    } else if (_loginRx.hasMatch(url)) {
      Insight.event('web_login_page');
      Insight.tag('reached_login', 'true');
    }
  }

  static String _classifyWebError(WebResourceError err) {
    final String d = err.description.toLowerCase();
    final int c = err.errorCode;
    if (d.contains('connection_refused') || d.contains('connection refused')) {
      return 'connection_refused';
    }
    if (d.contains('too_many_redirects') || d.contains('too many redirects')) {
      return 'redirect_loop';
    }
    if (d.contains('name_not_resolved') ||
        d.contains('address_unreachable') ||
        d.contains('unknownhost') ||
        c == -2) {
      return 'dns_unresolved';
    }
    if (d.contains('timed out') || d.contains('timeout') || c == -8) {
      return 'timeout';
    }
    if (d.contains('internet_disconnected') ||
        d.contains('network_changed') ||
        c == -6) {
      return 'no_network';
    }
    if (d.contains('connection_reset')) {
      return 'connection_reset';
    }
    if (d.contains('connection_closed') || d.contains('empty_response')) {
      return 'connection_closed';
    }
    if (d.contains('ssl') || d.contains('cert') || c == -11) {
      return 'ssl_error';
    }
    if (d.contains('blocked')) {
      return 'blocked';
    }
    return 'other';
  }

  // [FINGERPRINT] JS channel renamed TFInsight (not AegisInsight).
  Future<void> _installInsightProbe() async {
    try {
      await _ctrl?.addJavaScriptChannel(
        'TFInsight',
        onMessageReceived: (JavaScriptMessage m) => _onWebSignal(m.message),
      );
    } catch (_) {}
    await _ctrl?.runJavaScript(r'''
(function(){
  if (window.__tfInsight) return; window.__tfInsight = true;
  function send(t){ try { TFInsight.postMessage(t); } catch(e){} }
  var DEP=/(deposit|cashier|top.?up|add funds|replenish|payment|pay now|checkout|withdraw|пополн|депозит|касс|оплат|внести|вывод|платеж)/i;
  var REG=/(sign.?up|regist|create.?account|регистрац|зарегистр)/i;
  var LOG=/(sign.?in|log.?in|log.?on|войти|вход|авториз)/i;
  var lastPath='';
  function reportPath(){ var p=location.pathname+location.search; if(p!==lastPath){ lastPath=p; send('path:'+p);} }
  reportPath();
  ['pushState','replaceState'].forEach(function(fn){ var o=history[fn]; history[fn]=function(){ var r=o.apply(this,arguments); setTimeout(reportPath,60); return r; }; });
  window.addEventListener('popstate',function(){ setTimeout(reportPath,60); });
  document.addEventListener('click',function(e){
    try{ var el=e.target;
      for(var i=0;i<4&&el;i++){
        var t=((el.innerText||el.value||(el.getAttribute&&el.getAttribute('aria-label'))||'')+'').trim();
        if(t){ if(DEP.test(t)){send('deposit_click:'+t.slice(0,60));return;}
               if(REG.test(t)){send('register_click:'+t.slice(0,60));return;}
               if(LOG.test(t)){send('login_click:'+t.slice(0,60));return;} }
        el=el.parentElement;
      }
    }catch(x){}
  },true);
  document.addEventListener('submit',function(e){
    try{ var f=e.target;
      var pw=f.querySelectorAll?f.querySelectorAll('input[type="password"]'):[];
      var blob=((f.innerText||'')+' '+(f.getAttribute('action')||'')+' '+(f.className||''));
      var confirm=f.querySelector&&(f.querySelector('input[name*="confirm" i]')||f.querySelector('input[name*="repeat" i]'));
      if(pw&&pw.length>=2){send('auth_submit:register');return;}
      if(pw&&pw.length===1){ send('auth_submit:'+((confirm||REG.test(blob))?'register':'login')); return; }
      if(REG.test(blob)){send('auth_submit:register');return;}
      if(LOG.test(blob)){send('auth_submit:login');return;}
      send('form_submit');
    }catch(x){ send('form_submit'); }
  },true);
})();
''');
  }

  void _onWebSignal(String raw) {
    final int i = raw.indexOf(':');
    final String type = i < 0 ? raw : raw.substring(0, i);
    final String data = i < 0 ? '' : raw.substring(i + 1);
    switch (type) {
      case 'path':
        Insight.event('web_spa_route');
        Insight.tag('web_last_path', data);
        if (_depositRx.hasMatch(data)) {
          Insight.event('web_cashier_page');
          Insight.tag('reached_cashier', 'true');
        }
        _trackAuthPage(data);
      case 'deposit_click':
        Insight.event('web_deposit_click');
        Insight.tag('deposit_intent', 'true');
          if (data.isNotEmpty) {
          Insight.tag('deposit_label', data);
        }
      case 'register_click':
        Insight.event('web_register_click');
        Insight.tag('register_intent', 'true');
      case 'login_click':
        Insight.event('web_login_click');
        Insight.tag('login_intent', 'true');
      case 'auth_submit':
        if (data == 'register') {
          Insight.event('web_register_submit');
          Insight.tag('attempted_register', 'true');
        } else {
          Insight.event('web_login_submit');
          Insight.tag('attempted_login', 'true');
        }
      case 'form_submit':
        Insight.event('web_form_submit');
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
