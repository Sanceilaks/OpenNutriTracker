import 'package:meta/meta.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_const.dart';

/// Assembles the JSON body POSTed to `/nutritracker`.
///
/// Row shapes reuse the export DBOs so a receiver can share parsers with
/// `docs/export-format.md`. Photos and local file paths are stripped — they
/// are useless for Grafana and dominate payload size on LAN.
class LanSyncPayloadBuilder {
  /// Builds a versioned envelope around the filtered diary rows.
  static Map<String, dynamic> build({
    required String deviceId,
    required String profileName,
    required String profileId,
    required DateTime sentAt,
    required int lookbackDays,
    required List<IntakeDBO> intakes,
    required List<UserActivityDBO> activities,
    required List<TrackedDayDBO> trackedDays,
    required List<WeightLogDBO> weightLog,
    required List<WaterIntakeDBO> water,
    required Map<String, dynamic> goalSettings,
    DateTime? now,
  }) {
    final cutoff = (now ?? sentAt).subtract(Duration(days: lookbackDays));

    return {
      'schemaVersion': LanSyncConst.schemaVersion,
      'service': LanSyncConst.expectedServiceName,
      'sentAt': sentAt.toUtc().toIso8601String(),
      'deviceId': deviceId,
      'profile': {'id': profileId, 'name': profileName},
      'lookbackDays': lookbackDays,
      'snapshot': {
        'intakes': intakes
            .where((row) => !row.dateTime.isBefore(cutoff))
            .map(_sanitiseIntake)
            .toList(growable: false),
        // Nested Hive objects are expanded by LanSyncClient.encodeJsonValue
        // at encode time — keeping raw toJson() maps here matches export.
        'activities': activities
            .where((row) => !row.date.isBefore(cutoff))
            .map((row) => row.toJson())
            .toList(growable: false),
        'trackedDays': trackedDays
            .where((row) => !row.day.isBefore(cutoff))
            .map((row) => row.toJson())
            .toList(growable: false),
        'weightLog': weightLog
            .where((row) => !row.date.isBefore(cutoff))
            .map((row) => row.toJson())
            .toList(growable: false),
        'water': water
            .where((row) => !row.dateTime.isBefore(cutoff))
            .map((row) => row.toJson())
            .toList(growable: false),
        'goalSettings': goalSettings,
      },
    };
  }

  /// Drops meal image URLs and any other binary-ish fields that would only
  /// bloat a metrics sink. Keeps nutriments and identity fields intact.
  @visibleForTesting
  static Map<String, dynamic> sanitiseIntake(IntakeDBO intake) =>
      _sanitiseIntake(intake);

  static Map<String, dynamic> _sanitiseIntake(IntakeDBO intake) {
    // IntakeDBO.toJson leaves `meal` as a MealDBO (no explicitToJson on the
    // generated code), so call meal.toJson() ourselves before jsonEncode.
    final json = Map<String, dynamic>.from(intake.toJson());
    final mealJson = Map<String, dynamic>.from(intake.meal.toJson());
    // Images are useless for a metrics sink and dominate payload size.
    mealJson['thumbnailImageUrl'] = null;
    mealJson['mainImageUrl'] = null;
    mealJson['localImagePath'] = null;
    json['meal'] = mealJson;
    return json;
  }
}
