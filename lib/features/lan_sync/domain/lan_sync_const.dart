/// Wire contract for the optional LAN push to a user-run sink (Grafana, etc.).
///
/// The phone looks for a host that answers [healthPath] with
/// [expectedServiceName], then POSTs a snapshot to [pushPath]. Defaults and
/// path names live here so the settings UI, discovery, and the client docs
/// cannot drift apart.
class LanSyncConst {
  LanSyncConst._();

  /// Default TCP port the sink listens on. Overridable in Settings.
  static const int defaultPort = 1482;

  /// How many calendar days of diary rows to include in each snapshot.
  /// Full history is rarely needed for Grafana and keeps payloads small.
  static const int defaultLookbackDays = 30;

  /// Minimum gap between automatic pushes while the app is in the
  /// foreground. Manual "Sync now" ignores this.
  static const Duration minAutoInterval = Duration(minutes: 5);

  /// How long a single health/probe HTTP call may wait before we move on.
  static const Duration probeTimeout = Duration(milliseconds: 400);

  /// How long the snapshot POST may wait.
  static const Duration pushTimeout = Duration(seconds: 15);

  /// Concurrent probes while scanning the /24. Higher is faster but can
  /// trip cheap routers; 32 is a practical middle.
  static const int discoveryConcurrency = 32;

  static const String expectedServiceName = 'opennutritracker-lan-sink';

  /// Bumped only when the POST body shape breaks older receivers.
  static const int schemaVersion = 1;

  static const String healthPath = '/nutritracker/health';
  static const String pushPath = '/nutritracker';
}
