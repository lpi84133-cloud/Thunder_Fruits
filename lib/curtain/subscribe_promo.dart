import 'package:flutter/material.dart';

import '../core/cellar.dart';
import '../core/insight.dart';
import '../core/signal_dock.dart';
import '../wire/thunder_config.dart';
import 'brass_button.dart';
import 'partner_canvas.dart';

// ------------------------------------------------------------
// SubscribePromo — orientation-aware Accept / Skip push invite
// ------------------------------------------------------------
// Rules from TZ / android_gray_guide.md §5:
//   • Uses orientation-specific artwork:
//       portrait  → assets/Vertical_Notifications_Screen.webp
//       landscape → assets/Horizontal_Notifications_Screen.webp
//     The artwork already contains all copy — do NOT overlay any text
//     on top of it (per user feedback).
//   • Buttons MUST be horizontally centred regardless of camera cut-outs
//     — SafeArea only guards the bottom system inset in landscape so
//     the horizontal midline stays true (TZ).
//   • Accept  → OS push dialog, then move to PartnerCanvas.
//     Skip    → record 3-day back-off, then move to PartnerCanvas.
//   • Both paths carry the SAME `link` argument, so a warm push tap
//     just bounces through here once and then loads the target.
// ------------------------------------------------------------

class SubscribePromo extends StatefulWidget {
  const SubscribePromo({
    super.key,
    required this.dock,
    required this.cellar,
    required this.link,
  });

  final SignalDock dock;
  final Cellar cellar;
  final String link;

  @override
  State<SubscribePromo> createState() => _SubscribePromoState();
}

class _SubscribePromoState extends State<SubscribePromo> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Insight.screen('push_invite');
  }

  Future<void> _accept() async {
    if (_busy) return;
    setState(() => _busy = true);
    Insight.event('push_invite_accept');
    try {
      final bool granted = await widget.dock.requestOsPermission();
      Insight.tag('notif_permission', granted ? 'granted' : 'denied');
      Insight.event(granted ? 'push_granted' : 'push_denied');
    } finally {
      if (mounted) _leaveForPartner();
    }
  }

  Future<void> _skip() async {
    if (_busy) return;
    Insight.event('push_invite_skip');
    Insight.tag('notif_permission', 'skipped');
    final int nextAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 +
        ThunderConfig.subscribeCooldownSecs;
    await widget.cellar.writeInviteBackoff(nextAt);
    if (mounted) _leaveForPartner();
  }

  void _leaveForPartner() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PartnerCanvas(link: widget.link),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Orientation orient = MediaQuery.of(context).orientation;
    final bool portrait = orient == Orientation.portrait;
    final String art = portrait
        ? 'assets/Vertical_Notifications_Screen.webp'
        : 'assets/Horizontal_Notifications_Screen.webp';

    return Scaffold(
      backgroundColor: const Color(0xFF12070E),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset(art, fit: BoxFit.cover, alignment: Alignment.center),
          portrait ? _portrait(context) : _landscape(context),
        ],
      ),
    );
  }

  Widget _portrait(BuildContext context) {
    // viewPadding.bottom — физический отступ навбара. Надёжнее, чем
    // SafeArea / padding.bottom, потому что в SystemUiMode.edgeToEdge
    // padding может быть 0, а viewPadding всегда содержит высоту навбара.
    final double navBar = MediaQuery.of(context).viewPadding.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(28, 0, 28, navBar + 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          BrassButton(
            label: 'Accept',
            onTap: _accept,
            busy: _busy,
            height: 60,
          ),
          const SizedBox(height: 14),
          SlateButton(
            label: 'Skip',
            onTap: _skip,
            height: 50,
          ),
        ],
      ),
    );
  }

  Widget _landscape(BuildContext context) {
    // Горизонтальный центр не трогаем (без left/right SafeArea).
    // Используем viewPadding.bottom — физический отступ навбара, всегда
    // корректный в edge-to-edge режиме.
    final double navBar = MediaQuery.of(context).viewPadding.bottom;
    const double btnWidth = 200;
    const double btnHeight = 54;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: navBar + 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            SizedBox(
              width: btnWidth,
              child: BrassButton(
                label: 'Accept',
                onTap: _accept,
                busy: _busy,
                height: btnHeight,
              ),
            ),
            const SizedBox(width: 20),
            SizedBox(
              width: btnWidth,
              child: SlateButton(
                label: 'Skip',
                onTap: _skip,
                height: btnHeight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
