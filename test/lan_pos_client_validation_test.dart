import 'package:flutter_test/flutter_test.dart';
import 'package:pos_warung_android/features/settings/lan_pos_client.dart';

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
        LanPosClient.normalizeServerUrl('http://172.20.0.5:8765'),
        'http://172.20.0.5:8765',
      );
      expect(
        LanPosClient.normalizeServerUrl('http://169.254.1.2:8765'),
        'http://169.254.1.2:8765',
      );
    });

    test('rejects public IPs and hostnames before credentials can be sent', () {
      for (final value in [
        'http://8.8.8.8:8765',
        'http://example.com:8765',
        'http://localhost:8765',
        'http://127.0.0.1:8765',
        'http://[::1]:8765',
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
}
