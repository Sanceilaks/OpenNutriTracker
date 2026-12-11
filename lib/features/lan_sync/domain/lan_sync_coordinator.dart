import 'dart:async';

import 'package:logging/logging.dart';
import 'package:opennutritracker/features/lan_sync/domain/usecase/push_lan_sync_usecase.dart';

/// Fire-and-forget entry point for automatic LAN sync.
///
/// Resume hooks and a lightweight foreground timer call [syncIfDue]; the
/// settings screen calls [PushLanSyncUsecase.push] directly when the user
/// taps Sync now. Overlapping calls share one in-flight future so a resume
/// storm cannot open parallel subnet scans.
class LanSyncCoordinator {
  final PushLanSyncUsecase _pushLanSyncUsecase;
  final _log = Logger('LanSyncCoordinator');

  Future<LanSyncPushResult>? _inFlight;
  Timer? _periodic;

  LanSyncCoordinator(this._pushLanSyncUsecase);

  /// Starts a quiet timer that retries while the app stays open. Safe to
  /// call more than once — subsequent calls are no-ops until [stop] runs.
  void startPeriodic() {
    if (_periodic != null) return;
    _periodic = Timer.periodic(const Duration(minutes: 15), (_) {
      unawaited(syncIfDue());
    });
  }

  void stop() {
    _periodic?.cancel();
    _periodic = null;
  }

  /// Runs an automatic push when enabled and the min interval has elapsed.
  Future<LanSyncPushResult> syncIfDue() {
    final existing = _inFlight;
    if (existing != null) return existing;

    final future = _pushLanSyncUsecase.push(force: false).whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    future.then((result) {
      if (result != LanSyncPushResult.success &&
          result != LanSyncPushResult.disabled) {
        _log.fine('Automatic LAN sync ended with $result');
      }
    });
    return future;
  }
}
