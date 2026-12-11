import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/features/lan_sync/domain/lan_sync_const.dart';

/// Finds a LAN sink that speaks the OpenNutriTracker health contract.
///
/// Order of attempts:
/// 1. an explicit host the user typed (if any);
/// 2. the last host that accepted a push;
/// 3. a /24 scan of the phone's IPv4 subnet for [LanSyncConst.healthPath].
///
/// The scan is opt-in (only when LAN sync is enabled) and never leaves the
/// local interface's prefix — it is not a general network crawl.
class LanSyncDiscovery {
  final http.Client _client;
  final _log = Logger('LanSyncDiscovery');

  /// Injected so tests can stub [NetworkInterface.list] without touching
  /// the real stack. Production leaves this null.
  final Future<List<NetworkInterface>> Function()? _listInterfaces;

  LanSyncDiscovery(
    this._client, {
    Future<List<NetworkInterface>> Function()? listInterfaces,
  }) : _listInterfaces = listInterfaces;

  /// Returns `host:port` (no scheme) for a live sink, or null when none
  /// answered. [preferredHost] may be a bare IP/hostname or `host:port`.
  Future<String?> findSink({
    required int port,
    String? preferredHost,
    String? lastHost,
  }) async {
    final candidates = <String>[];
    void addCandidate(String? raw) {
      final normalised = _normaliseHostPort(raw, port);
      if (normalised != null && !candidates.contains(normalised)) {
        candidates.add(normalised);
      }
    }

    addCandidate(preferredHost);
    addCandidate(lastHost);

    for (final candidate in candidates) {
      if (await isHealthy(candidate)) {
        _log.fine('LAN sink answered at $candidate');
        return candidate;
      }
    }

    final scanned = await _scanSubnet(port);
    if (scanned != null) {
      _log.info('Discovered LAN sink at $scanned');
    } else {
      _log.fine('No LAN sink found on port $port');
    }
    return scanned;
  }

  /// True when [hostPort] serves a matching health document.
  Future<bool> isHealthy(String hostPort) async {
    final uri = Uri.parse('http://$hostPort${LanSyncConst.healthPath}');
    try {
      final response = await _client
          .get(uri)
          .timeout(LanSyncConst.probeTimeout);
      if (response.statusCode != 200) return false;
      final body = jsonDecode(response.body);
      if (body is! Map) return false;
      return body['service'] == LanSyncConst.expectedServiceName;
    } on TimeoutException {
      return false;
    } on SocketException {
      return false;
    } on http.ClientException {
      return false;
    } on FormatException {
      return false;
    } catch (error, stackTrace) {
      _log.fine('Health probe failed for $hostPort', error, stackTrace);
      return false;
    }
  }

  Future<String?> _scanSubnet(int port) async {
    final local = await _localIpv4();
    if (local == null) return null;

    final parts = local.address.split('.');
    if (parts.length != 4) return null;
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    final selfOctet = int.tryParse(parts[3]);

    final hosts = <String>[
      for (var i = 1; i <= 254; i++)
        if (i != selfOctet) '$prefix.$i:$port',
    ];

    // Probe in waves so we do not open hundreds of sockets at once.
    for (
      var offset = 0;
      offset < hosts.length;
      offset += LanSyncConst.discoveryConcurrency
    ) {
      final slice = hosts.skip(offset).take(LanSyncConst.discoveryConcurrency);
      final futures = slice.map((hostPort) async {
        if (await isHealthy(hostPort)) return hostPort;
        return null;
      });
      final results = await Future.wait(futures);
      for (final hit in results) {
        if (hit != null) return hit;
      }
    }
    return null;
  }

  Future<InternetAddress?> _localIpv4() async {
    final list =
        _listInterfaces ??
        () => NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLinkLocal: false,
        );
    try {
      final interfaces = await list();
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          if (_isPrivateIpv4(addr.address)) return addr;
        }
      }
    } catch (error, stackTrace) {
      _log.warning('Could not list network interfaces', error, stackTrace);
    }
    return null;
  }

  /// RFC1918 only — discovery must not walk public addresses if the
  /// phone somehow exposes one on an interface.
  @visibleForTesting
  static bool isPrivateIpv4(String address) => _isPrivateIpv4(address);

  static bool _isPrivateIpv4(String address) {
    final parts = address.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;
    if (a == 10) return true;
    if (a == 192 && b == 168) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    return false;
  }

  /// Turns user input into `host:port`. Accepts `192.168.1.5`,
  /// `192.168.1.5:1482`, or `http://192.168.1.5:1482/…`.
  @visibleForTesting
  static String? normaliseHostPort(String? raw, int defaultPort) =>
      _normaliseHostPort(raw, defaultPort);

  static String? _normaliseHostPort(String? raw, int defaultPort) {
    if (raw == null) return null;
    var value = raw.trim();
    if (value.isEmpty) return null;

    if (value.contains('://')) {
      final uri = Uri.tryParse(value);
      if (uri == null || uri.host.isEmpty) return null;
      final p = uri.hasPort ? uri.port : defaultPort;
      return '${uri.host}:$p';
    }

    // IPv6 literals need brackets; this feature only targets IPv4 LANs.
    if (value.startsWith('[')) return null;

    final colon = value.lastIndexOf(':');
    if (colon > 0) {
      final host = value.substring(0, colon).trim();
      final portPart = value.substring(colon + 1).trim();
      final parsedPort = int.tryParse(portPart);
      if (host.isEmpty || parsedPort == null) return null;
      if (parsedPort < 1 || parsedPort > 65535) return null;
      return '$host:$parsedPort';
    }

    return '$value:$defaultPort';
  }
}
