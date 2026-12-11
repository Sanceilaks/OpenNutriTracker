import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_const.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_payload_builder.dart';

void main() {
  group('LanSyncPayloadBuilder', () {
    test('filters by lookback and strips meal images', () {
      final now = DateTime.utc(2026, 4, 11, 12);
      final recent = _intake(
        id: 'recent',
        at: now.subtract(const Duration(days: 2)),
      );
      final old = _intake(
        id: 'old',
        at: now.subtract(const Duration(days: 40)),
      );

      final payload = LanSyncPayloadBuilder.build(
        deviceId: 'device-1',
        profileName: 'Me',
        profileId: 'profile-1',
        sentAt: now,
        lookbackDays: 30,
        intakes: [recent, old],
        activities: const [],
        trackedDays: const [],
        weightLog: const [],
        water: [
          WaterIntakeDBO(
            id: 'w1',
            dateTime: now.subtract(const Duration(days: 1)),
            amountMl: 250,
          ),
          WaterIntakeDBO(
            id: 'w-old',
            dateTime: now.subtract(const Duration(days: 60)),
            amountMl: 100,
          ),
        ],
        goalSettings: const {'version': 1},
        now: now,
      );

      expect(payload['schemaVersion'], LanSyncConst.schemaVersion);
      expect(payload['service'], LanSyncConst.expectedServiceName);
      expect(payload['deviceId'], 'device-1');
      expect(payload['profile'], {'id': 'profile-1', 'name': 'Me'});

      final snapshot = payload['snapshot'] as Map<String, dynamic>;
      final intakes = snapshot['intakes'] as List<dynamic>;
      expect(intakes, hasLength(1));
      expect(intakes.single['id'], 'recent');

      final meal = intakes.single['meal'] as Map<String, dynamic>;
      expect(meal['thumbnailImageUrl'], isNull);
      expect(meal['mainImageUrl'], isNull);
      expect(meal['localImagePath'], isNull);
      expect(meal['name'], 'Sample meal');

      final water = snapshot['water'] as List<dynamic>;
      expect(water, hasLength(1));
      expect(water.single['id'], 'w1');
    });
  });
}

IntakeDBO _intake({required String id, required DateTime at}) => IntakeDBO(
  id: id,
  unit: 'g',
  amount: 100,
  type: IntakeTypeDBO.snack,
  meal: MealDBO(
    code: null,
    name: 'Sample meal',
    brands: null,
    thumbnailImageUrl: 'https://example.com/t.webp',
    mainImageUrl: 'https://example.com/m.webp',
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    source: MealSourceDBO.custom,
    nutriments: MealNutrimentsDBO(
      energyKcal100: 100,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    localImagePath: 'meal_images/x.webp',
  ),
  dateTime: at,
);
