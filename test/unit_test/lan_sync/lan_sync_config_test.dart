import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_const.dart';

void main() {
  group('ConfigEntity LAN sync defaults', () {
    test('effective port and lookback fall back to constants', () {
      const config = ConfigEntity(true, true, false, AppThemeEntity.system);
      expect(config.lanSyncEnabled, isFalse);
      expect(config.effectiveLanSyncPort, LanSyncConst.defaultPort);
      expect(
        config.effectiveLanSyncLookbackDays,
        LanSyncConst.defaultLookbackDays,
      );
    });

    test('rejects out-of-range stored port and lookback', () {
      const badPort = ConfigEntity(
        true,
        true,
        false,
        AppThemeEntity.system,
        lanSyncPort: 99999,
        lanSyncLookbackDays: 0,
      );
      expect(badPort.effectiveLanSyncPort, LanSyncConst.defaultPort);
      expect(
        badPort.effectiveLanSyncLookbackDays,
        LanSyncConst.defaultLookbackDays,
      );

      const good = ConfigEntity(
        true,
        true,
        false,
        AppThemeEntity.system,
        lanSyncPort: 2000,
        lanSyncLookbackDays: 7,
      );
      expect(good.effectiveLanSyncPort, 2000);
      expect(good.effectiveLanSyncLookbackDays, 7);
    });
  });
}
