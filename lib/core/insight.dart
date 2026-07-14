import 'package:clarity_flutter/clarity_flutter.dart';

import '../wire/insight_env.dart';

// ------------------------------------------------------------
// insight.dart — crash-safe Microsoft Clarity facade
// ------------------------------------------------------------
// Copy from clarity_analytics.mdc §1 with project-specific names.
// [FINGERPRINT] JS channel renamed TFInsight (not AegisInsight).
//
// RULE: Never call the Clarity SDK directly — always go through
// this class. A Clarity failure must NEVER crash the gray flow.
// ------------------------------------------------------------

class Insight {
  const Insight._();

  static ClarityConfig get config => ClarityConfig(
        projectId: kClarityProjectId,
        logLevel: LogLevel.None,
      );

  /// Group the session by AppsFlyer id + attach attribution tags.
  /// No-op on empty id so a missing af_id never wipes a good user id.
  static void identify(String? aid, {Map<String, String> tags = const {}}) {
    if (aid != null && aid.isNotEmpty) {
      _guard(() => Clarity.setCustomUserId(_clip(aid, 255)));
      tag('aid', aid);
    }
    tags.forEach(tag);
  }

  /// Sets screen label + emits stable per-screen event + mirrors to
  /// `last_screen` tag (shows drop-off screen in dashboard).
  static void screen(String name) {
    screenName(name);
    event('screen_$name');
  }

  static void screenName(String name) => _guard(() {
        Clarity.setCurrentScreenName(_clip(name, 255));
        Clarity.setCustomTag('last_screen', _clip(name, 255));
      });

  static void event(String name) =>
      _guard(() => Clarity.sendCustomEvent(_clip(name, 254)));

  static void tag(String key, String value) {
    if (value.isEmpty) return;
    _guard(() => Clarity.setCustomTag(key, _clip(value, 255)));
  }

  static String _clip(String v, int max) =>
      v.length <= max ? v : v.substring(0, max);

  static void _guard(void Function() body) {
    try {
      body();
    } catch (_) {}
  }
}
