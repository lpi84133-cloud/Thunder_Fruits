import 'package:flutter/material.dart';

import '../core/insight.dart';
import 'brass_button.dart';

// ------------------------------------------------------------
// LinkDownStage — orientation-aware No-Wi-Fi screen
// ------------------------------------------------------------

class LinkDownStage extends StatefulWidget {
  const LinkDownStage({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  State<LinkDownStage> createState() => _LinkDownStageState();
}

class _LinkDownStageState extends State<LinkDownStage> {
  @override
  void initState() {
    super.initState();
    Insight.screen('offline');
  }

  void _retry() {
    Insight.event('offline_retry');
    widget.onRetry();
  }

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
            BrassButton(label: 'Try again', onTap: _retry, height: 58),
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
              onTap: _retry,
              height: 52,
            ),
          ),
        ],
      ),
    );
  }
}
