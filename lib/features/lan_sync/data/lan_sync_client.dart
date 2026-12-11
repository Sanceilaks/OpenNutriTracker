import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_const.dart';

/// Thin HTTP wrapper around the sink's POST /nutritracker endpoint.
class LanSyncClient {
  final http.Client _client;
  final _log = Logger('LanSyncClient');

  LanSyncClient(this._client);

  /// Pushes [payload] to `http://[hostPort]/nutritracker`. Returns true
  /// when the sink answers 2xx.
  Future<bool> pushSnapshot({
    required String hostPort,
    required Map<String, dynamic> payload,
  }) async {
    final uri = Uri.parse('http://$hostPort${LanSyncConst.pushPath}');
    try {
      final response = await _client
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json; charset=utf-8',
              'Accept': 'application/json',
            },
            // DBO.toJson() often leaves nested Hive objects as-is (no
            // explicitToJson). Walk them so the POST body is plain JSON.
            body: jsonEncode(payload, toEncodable: encodeJsonValue),
          )
          .timeout(LanSyncConst.pushTimeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return true;
      }
      _log.warning('LAN sync POST to $uri failed: HTTP ${response.statusCode}');
      return false;
    } on TimeoutException {
      _log.warning('LAN sync POST to $uri timed out');
      return false;
    } on SocketException catch (error) {
      _log.warning('LAN sync POST to $uri socket error: $error');
      return false;
    } on http.ClientException catch (error) {
      _log.warning('LAN sync POST to $uri client error: $error');
      return false;
    }
  }

  /// Turns nested DBOs / DateTimes into JSON-safe values for [jsonEncode].
  @visibleForTesting
  static Object? encodeJsonValue(Object? value) {
    if (value == null || value is num || value is String || value is bool) {
      return value;
    }
    if (value is DateTime) return value.toIso8601String();
    if (value is Iterable) {
      return value.map(encodeJsonValue).toList(growable: false);
    }
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): encodeJsonValue(entry.value),
      };
    }
    try {
      final dynamic dyn = value;
      return encodeJsonValue(dyn.toJson());
    } catch (_) {
      return value.toString();
    }
  }
}
