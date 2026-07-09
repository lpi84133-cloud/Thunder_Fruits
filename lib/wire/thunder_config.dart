import 'masked_values.dart';
import 'public_links.dart';

// ------------------------------------------------------------
// ThunderConfig — single lookup facade for app-wide constants
// ------------------------------------------------------------
// Plain identity values are exposed as-is; endpoints / credentials
// resolve lazily through the masker so plaintext never lands in the
// binary. Consumers must always deref through here rather than
// touching masked_values directly — a single call-site edit propagates
// everywhere.
// ------------------------------------------------------------

class ThunderConfig {
  ThunderConfig._();

  // Identity — must match android/app/build.gradle.kts +
  // AndroidManifest android:label + store listing.
  static const String packageId = 'com.thundfruit.thunderfruits';
  static const String storeListingId = 'com.thundfruit.thunderfruits';
  static const String displayLabel = 'Thunder Fruits';

  // iOS numeric App Store id — Android-only build, kept empty on purpose.
  static const String appStoreNumeric = '';

  // Endpoints / credentials (all masked at rest).
  static String get gateEndpoint => openGateEndpoint();
  static String get attributionKey => openAttribKey();
  static String get messagingProject => openMessagingProject();

  // Legal / marketing pages (plain strings).
  static const String siteHome = kSiteHome;
  static const String privacyUrl = kPrivacyPolicyPage;
  static const String supportUrl = kSupportPage;

  // ── Timing knobs ──
  /// Re-prompt the push invite this many seconds after a Skip (3 days).
  static const int subscribeCooldownSecs = 3 * 24 * 60 * 60;

  /// Delay before rechecking attribution when the first callback lies
  /// about an install being organic (SDK first-launch race). Short so
  /// the whole virgin+online boot stays within the loading budget.
  static const int organicRecheckSecs = 2;

  /// Max seconds we spend waiting for AppsFlyer to deliver the install
  /// conversion payload on the very first launch. Generous because on
  /// the "install offline → tap retry after Wi-Fi on" flow, the Google
  /// Play Install Referrer often takes 5-12 s to reach the SDK after
  /// connectivity comes back. If we cut this short we deliver a blank
  /// dossier to the gate and everyone looks organic.
  static const int firstLaunchAttribBudget = 15;

  /// Max seconds we spend waiting on returning launches. Short — the
  /// SDK already has the referrer cached from the first launch.
  static const int returnLaunchAttribBudget = 4;
}
