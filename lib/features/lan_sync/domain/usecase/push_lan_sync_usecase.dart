import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/lan_sync/data/lan_sync_client.dart';
import 'package:opennutritracker/features/lan_sync/data/lan_sync_discovery.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_const.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_payload_builder.dart';
import 'package:opennutritracker/features/settings/domain/goal_settings_backup.dart';
import 'package:uuid/uuid.dart';

/// Outcome of one push attempt. The settings screen maps these to copy;
/// automatic resume sync only cares about [LanSyncPushResult.success].
enum LanSyncPushResult { disabled, noSinkFound, pushFailed, success }

/// Discovers (or reuses) a LAN sink and posts the active profile's recent
/// diary as one JSON snapshot.
class PushLanSyncUsecase {
  final ConfigRepository _configRepository;
  final IntakeRepository _intakeRepository;
  final UserActivityRepository _userActivityRepository;
  final TrackedDayRepository _trackedDayRepository;
  final WeightLogRepository _weightLogRepository;
  final WaterIntakeRepository _waterIntakeRepository;
  final GetProfilesUsecase _getProfilesUsecase;
  final HiveDBProvider _hiveDBProvider;
  final LanSyncDiscovery _discovery;
  final LanSyncClient _client;
  final _log = Logger('PushLanSyncUsecase');

  PushLanSyncUsecase(
    this._configRepository,
    this._intakeRepository,
    this._userActivityRepository,
    this._trackedDayRepository,
    this._weightLogRepository,
    this._waterIntakeRepository,
    this._getProfilesUsecase,
    this._hiveDBProvider,
    this._discovery,
    this._client,
  );

  /// [force] skips the minimum auto-interval (used by the Sync now button).
  Future<LanSyncPushResult> push({bool force = false}) async {
    final config = await _configRepository.getConfig();
    if (!config.lanSyncEnabled) return LanSyncPushResult.disabled;

    if (!force) {
      final last = config.lanSyncLastSuccessAt;
      if (last != null &&
          DateTime.now().difference(last) < LanSyncConst.minAutoInterval) {
        _log.fine('Skipping auto LAN sync; last success was $last');
        return LanSyncPushResult.success;
      }
    }

    final port = config.effectiveLanSyncPort;
    final hostPort = await _discovery.findSink(
      port: port,
      preferredHost: config.lanSyncHost,
      lastHost: config.lanSyncLastHost,
    );
    if (hostPort == null) return LanSyncPushResult.noSinkFound;

    final deviceId = await _ensureDeviceId(config);
    final profiles = _getProfilesUsecase.getProfiles();
    final profile =
        _getProfilesUsecase.getActiveProfile() ??
        (profiles.isEmpty ? null : profiles.first);
    final profileName = profile?.name ?? 'default';
    final profileId = _hiveDBProvider.activeProfileId;

    final lookback = config.effectiveLanSyncLookbackDays;
    final intakes = await _intakeRepository.getAllIntakesDBO();
    final activities = await _userActivityRepository.getAllUserActivityDBO();
    final trackedDays = await _trackedDayRepository.getAllTrackedDaysDBO();
    final weightLog = await _weightLogRepository.getAllEntriesDBO();
    final water = await _waterIntakeRepository.getAllEntriesDBO();
    final configDBO = await _configRepository.getConfigDBO();
    final goals = GoalSettingsBackup.fromConfigDBO(configDBO).toJson();

    final payload = LanSyncPayloadBuilder.build(
      deviceId: deviceId,
      profileName: profileName,
      profileId: profileId,
      sentAt: DateTime.now().toUtc(),
      lookbackDays: lookback,
      intakes: intakes,
      activities: activities,
      trackedDays: trackedDays,
      weightLog: weightLog,
      water: water,
      goalSettings: goals,
    );

    final ok = await _client.pushSnapshot(hostPort: hostPort, payload: payload);
    if (!ok) return LanSyncPushResult.pushFailed;

    await _configRepository.setConfigLanSyncLastHost(hostPort);
    await _configRepository.setConfigLanSyncLastSuccessAt(DateTime.now());
    return LanSyncPushResult.success;
  }

  Future<String> _ensureDeviceId(ConfigEntity config) async {
    final existing = config.lanSyncDeviceId;
    if (existing != null && existing.isNotEmpty) return existing;
    final id = const Uuid().v4();
    await _configRepository.setConfigLanSyncDeviceId(id);
    return id;
  }
}
