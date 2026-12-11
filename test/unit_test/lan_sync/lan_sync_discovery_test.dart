import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/lan_sync/data/lan_sync_client.dart';
import 'package:opennutritracker/features/lan_sync/data/lan_sync_discovery.dart';

void main() {
  group('LanSyncClient.encodeJsonValue', () {
    test('expands duck-typed toJson nests for jsonEncode', () {
      final encoded = jsonEncode(
        {
          'outer': _JsonBox({'inner': 1, 'when': DateTime.utc(2026, 1, 2)}),
        },
        toEncodable: LanSyncClient.encodeJsonValue,
      );
      expect(
        jsonDecode(encoded),
        {
          'outer': {'inner': 1, 'when': '2026-01-02T00:00:00.000Z'},
        },
      );
    });
  });

  group('LanSyncDiscovery.normaliseHostPort', () {
    test('fills the default port on a bare IP', () {
      expect(
        LanSyncDiscovery.normaliseHostPort('192.168.1.10', 1482),
        '192.168.1.10:1482',
      );
    });

    test('keeps an explicit port', () {
      expect(
        LanSyncDiscovery.normaliseHostPort('192.168.1.10:9000', 1482),
        '192.168.1.10:9000',
      );
    });

    test('strips an http URL down to host:port', () {
      expect(
        LanSyncDiscovery.normaliseHostPort(
          'http://pc.local:1482/nutritracker',
          1482,
        ),
        'pc.local:1482',
      );
    });

    test('rejects blank and garbage', () {
      expect(LanSyncDiscovery.normaliseHostPort('  ', 1482), isNull);
      expect(LanSyncDiscovery.normaliseHostPort(null, 1482), isNull);
      expect(LanSyncDiscovery.normaliseHostPort('host:notaport', 1482), isNull);
      expect(LanSyncDiscovery.normaliseHostPort('host:99999', 1482), isNull);
    });
  });

  group('LanSyncDiscovery.isPrivateIpv4', () {
    test('accepts RFC1918 ranges', () {
      expect(LanSyncDiscovery.isPrivateIpv4('10.0.0.1'), isTrue);
      expect(LanSyncDiscovery.isPrivateIpv4('192.168.0.1'), isTrue);
      expect(LanSyncDiscovery.isPrivateIpv4('172.16.5.5'), isTrue);
      expect(LanSyncDiscovery.isPrivateIpv4('172.31.255.255'), isTrue);
    });

    test('rejects public and link-local-ish values', () {
      expect(LanSyncDiscovery.isPrivateIpv4('8.8.8.8'), isFalse);
      expect(LanSyncDiscovery.isPrivateIpv4('172.32.0.1'), isFalse);
      expect(LanSyncDiscovery.isPrivateIpv4('127.0.0.1'), isFalse);
      expect(LanSyncDiscovery.isPrivateIpv4('not-an-ip'), isFalse);
    });
  });
}

class _JsonBox {
  _JsonBox(this._json);
  final Map<String, dynamic> _json;
  Map<String, dynamic> toJson() => _json;
}
