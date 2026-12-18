import 'package:flutter_test/flutter_test.dart';
import 'package:pos_warung_android/features/settings/lan_pos_client.dart';
import 'package:pos_warung_android/features/settings/lan_pos_server.dart';

void main() {
  group('LanPosClient.normalizeServerUrl', () {
    test('accepts private IPv4 addresses used by local Wi-Fi and hotspots', () {
      expect(
        LanPosClient.normalizeServerUrl(' http://192.168.1.10:8765/ '),
        'http://192.168.1.10:8765',
      );
      expect(
        LanPosClient.normalizeServerUrl('http://10.0.0.2:8765'),
        'http://10.0.0.2:8765',
      );
      expect(
        LanPosClient.normalizeServerUrl('http://172.16.0.1:8765'),
        'http://172.16.0.1:8765',
      );
      expect(
        LanPosClient.normalizeServerUrl('http://172.20.0.5:8765'),
        'http://172.20.0.5:8765',
      );
      expect(
        LanPosClient.normalizeServerUrl('http://172.31.255.254:8765'),
        'http://172.31.255.254:8765',
      );
    });

    test('rejects public, loopback, link-local and non-private IPv4 ranges', () {
      for (final value in [
        'http://8.8.8.8:8765',
        'http://example.com:8765',
        'http://localhost:8765',
        'http://127.0.0.1:8765',
        'http://[::1]:8765',
        'http://169.254.1.2:8765',
        'http://100.64.0.1:8765',
        'http://172.15.255.255:8765',
        'http://172.32.0.1:8765',
        'http://192.0.2.1:8765',
        'http://198.18.0.1:8765',
        'http://224.0.0.1:8765',
        'http://255.255.255.255:8765',
        'http://0.0.0.0:8765',
      ]) {
        expect(
          () => LanPosClient.normalizeServerUrl(value),
          throwsA(isA<FormatException>()),
          reason: value,
        );
      }
    });

    test('rejects non-LAN schemes, ports, paths, credentials and URL parameters', () {
      for (final value in [
        'https://192.168.1.10:8765',
        'http://192.168.1.10',
        'http://192.168.1.10:8080',
        'http://192.168.1.10:8765/api',
        'http://user:pass@192.168.1.10:8765',
        'http://192.168.1.10:8765?token=secret',
        'http://192.168.1.10:8765#fragment',
      ]) {
        expect(
          () => LanPosClient.normalizeServerUrl(value),
          throwsA(isA<FormatException>()),
          reason: value,
        );
      }
    });
  });
  group('LanPosServer.isAllowedLanIpv4', () {
    test('accepts only RFC1918 private IPv4 ranges', () {
      for (final value in [
        '10.0.0.1',
        '10.255.255.254',
        '172.16.0.1',
        '172.31.255.254',
        '192.168.1.1',
      ]) {
        expect(LanPosServer.isAllowedLanIpv4(value), isTrue, reason: value);
      }
    });

    test('rejects link-local, loopback, shared, public and reserved ranges', () {
      for (final value in [
        '169.254.1.2',
        '127.0.0.1',
        '100.64.0.1',
        '172.15.255.255',
        '172.32.0.1',
        '192.0.2.1',
        '198.18.0.1',
        '8.8.8.8',
        '224.0.0.1',
        '255.255.255.255',
        '0.0.0.0',
        '256.1.1.1',
        '192.168.1',
        'not-an-ip',
      ]) {
        expect(LanPosServer.isAllowedLanIpv4(value), isFalse, reason: value);
      }
    });
  });

}
