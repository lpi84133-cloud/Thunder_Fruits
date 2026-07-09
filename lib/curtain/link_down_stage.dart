import 'package:flutter/material.dart';

import 'brass_button.dart';

// ------------------------------------------------------------
// LinkDownStage — orientation-aware No-Wi-Fi screen
// ------------------------------------------------------------
// Displayed:
//   • from the shell splash when connectivity check fails AND we don't
//     yet have a cached partner link,
//   • from the WebView when a page load returns a connection error and
//     no cached link is available (gray_part_pitfalls.md §3).
//
// The artwork itself already contains all copy — we intentionally do
// NOT overlay any text on top of it (per user feedback). Only the
// Try-again button is drawn.
//
// Landscape uses NO SafeArea horizontally so the button never drifts
// under a camera cut-out (TZ).
// ------------------------------------------------------------

class LinkDownStage extends StatelessWidget {
  const LinkDownStage({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final Orientation orient = MediaQuery.of(context).orientation;
    final bool portrait = orient == Orientation.portrait;
    final String art = portrait
        ? 'assets/Vertical_Nowifi_Screen.webp'
        : 'assets/Horizontal_Nowifi_Screen.webp';

    return Scaffold(
      backgroundColor: const Color(0xFF090410),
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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            BrassButton(label: 'Try again', onTap: onRetry, height: 58),
          ],
        ),
      ),
    );
  }

  Widget _landscape(BuildContext context) {
    final double bottomPad = MediaQuery.of(context).padding.bottom + 16;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, bottomPad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 260,
            child: BrassButton(
              label: 'Try again',
              onTap: onRetry,
              height: 52,
            ),
          ),
        ],
      ),
    );
  }
}
