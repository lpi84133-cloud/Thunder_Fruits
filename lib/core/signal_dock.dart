import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'cellar.dart';
import 'masked_fetcher.dart';

// ------------------------------------------------------------
// SignalDock — Firebase Messaging + local notification renderer
// ------------------------------------------------------------
// Handles three tap scenarios:
//   • Cold tap (app killed)      → link stashed in Cellar for boot to pick up
//   • Warm tap (backgrounded)    → onLink live callback (not persisted)
//   • Foreground push arrives    → local notification shown, tap → onLink
//
// The notification channel id / name must EXACTLY match the meta-data
// in AndroidManifest.xml so FCM background messages land in the right
// bucket.
// ------------------------------------------------------------

// [FINGERPRINT] Project-unique channel id and small-icon reference.
// The literal value must match the value of the
// `com.google.firebase.messaging.default_notification_channel_id`
// meta-data entry in AndroidManifest.xml.
const String kThunderChannelId = 'tf_pulse_ch';
const String kThunderChannelName = 'Thunder Fruits alerts';
const String _kSmallIconRes = '@drawable/ic_thunder_notif';

@pragma('vm:entry-point')
Future<void> _bgSink(RemoteMessage message) async {
  // The OS renders background pushes; taps are processed on resume /
  // boot from the other handlers.
}

/// Global singleton. Lives for the whole app process so warm push
/// taps and token rotations aren't tied to any State's lifetime.
/// Bound to a [Cellar] once, in main.dart, via [attach].
final SignalDock tfDock = SignalDock._();

class SignalDock {
  SignalDock._();

  Cellar? _cellar;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  FirebaseMessaging? _fm;
  String? _token;
  bool _lit = false;

  /// Called once (main.dart, after runApp Cellar hydrate) to give the
  /// dock its persistence handle. Safe to call before or after spark().
  void attach(Cellar c) => _cellar = c;

  /// Live URL delivery on WARM push taps and tapping a foreground
  /// local notification. Set by [PartnerCanvas] so the currently-
  /// visible WebView calls `_ctrl.loadRequest(uri)` — 1:1 with the
  /// reference [WebStage] pattern (gray_part_pitfalls.md §17). Push
  /// URLs are one-time per TZ contract, so we never persist here.
  ///
  /// When PartnerCanvas isn't on screen (game / offline / splash)
  /// this stays null and the warm tap becomes a no-op — matching
  /// reference behaviour. Cold taps land in Cellar instead.
  void Function(String link)? onLink;

  /// Called when FCM rotates the token — re-POST the gate body so the
  /// backend can reach this device.
  void Function(String token)? onTokenRotated;

  String? get token => _token;

  Future<void> spark() async {
    if (_lit) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _fm = FirebaseMessaging.instance;
      FirebaseMessaging.onBackgroundMessage(_bgSink);

      await _installLocal();

      _token = await _fm!.getToken();
      _fm!.onTokenRefresh.listen((String t) {
        _token = t;
        onTokenRotated?.call(t);
      });

      FirebaseMessaging.onMessage.listen(_onLive);
      FirebaseMessaging.onMessageOpenedApp.listen(_onWarm);

      final RemoteMessage? cold = await _fm!.getInitialMessage();
      if (cold != null) _onCold(cold);

      _lit = true;
    } catch (_) {
      // Firebase not configured yet — push subsystem stays dormant.
    }
  }

  Future<void> _installLocal() async {
    const AndroidInitializationSettings android =
        AndroidInitializationSettings(_kSmallIconRes);
    const DarwinInitializationSettings ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    await _local.initialize(
      InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (NotificationResponse resp) {
        final String? raw = resp.payload;
        if (raw == null || raw.isEmpty) return;
        try {
          final Map<String, dynamic> data =
              jsonDecode(raw) as Map<String, dynamic>;
          final String? link = _pickLink(data);
          if (link != null && link.isNotEmpty) onLink?.call(link);
        } catch (_) {}
      },
    );

    if (Platform.isAndroid) {
      final AndroidFlutterLocalNotificationsPlugin? androidPlug =
          _local.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlug?.createNotificationChannel(
        const AndroidNotificationChannel(
          kThunderChannelId,
          kThunderChannelName,
          description: 'Zeus\'s messages and offers',
          importance: Importance.high,
        ),
      );
    }
  }

  /// Asks for the Android 13+ system notification dialog and records
  /// the OS-denied state so the subscribe screen stops re-appearing.
  Future<bool> requestOsPermission() async {
    if (_fm == null) return false;
    final NotificationSettings settings = await _fm!.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final AuthorizationStatus status = settings.authorizationStatus;
    final bool granted = status == AuthorizationStatus.authorized ||
        status == AuthorizationStatus.provisional;

    await _cellar?.markPushAllowed(granted);
    if (status == AuthorizationStatus.denied) {
      await _cellar?.markPushBlockedByOs();
    }
    return granted;
  }

  void _onLive(RemoteMessage message) async {
    final RemoteNotification? note = message.notification;
    if (note == null || !Platform.isAndroid) return;

    AndroidNotificationDetails? details;
    final String? imageUrl = note.android?.imageUrl;
    if (imageUrl != null && imageUrl.isNotEmpty) {
      final Uint8List? bytes = await _grabImage(imageUrl);
      if (bytes != null) {
        details = AndroidNotificationDetails(
          kThunderChannelId,
          kThunderChannelName,
          importance: Importance.high,
          priority: Priority.high,
          icon: _kSmallIconRes,
          styleInformation: BigPictureStyleInformation(
            ByteArrayAndroidBitmap(bytes),
            largeIcon:
                const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
          ),
        );
      }
    }

    details ??= const AndroidNotificationDetails(
      kThunderChannelId,
      kThunderChannelName,
      importance: Importance.high,
      priority: Priority.high,
      icon: _kSmallIconRes,
    );

    await _local.show(
      note.hashCode,
      note.title,
      note.body,
      NotificationDetails(android: details),
      payload: message.data.isNotEmpty ? jsonEncode(message.data) : null,
    );
  }

  void _onCold(RemoteMessage message) {
    final String? link = _pickLink(message.data);
    if (link != null && link.isNotEmpty) {
      _cellar?.stashPendingPushLink(link);
    }
  }

  void _onWarm(RemoteMessage message) {
    final String? link = _pickLink(message.data);
    if (link != null && link.isNotEmpty) onLink?.call(link);
  }

  /// Reads the target URL from a push payload. Accepts several common
  /// field names so QA can configure the sender either through the
  /// Firebase Console (`Additional options` custom data), a curl
  /// request, or a backend service without changing app code:
  ///
  ///   • `url` (recommended)
  ///   • `link`
  ///   • `deep_link` / `deeplink`
  static String? _pickLink(Map<String, dynamic> data) {
    for (final String key in const <String>[
      'url',
      'link',
      'deep_link',
      'deeplink',
    ]) {
      final Object? v = data[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  Future<Uint8List?> _grabImage(String url) async {
    try {
      final dynamic res =
          await tfFetcher.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) return res.bodyBytes as Uint8List;
    } catch (_) {}
    return null;
  }
}
