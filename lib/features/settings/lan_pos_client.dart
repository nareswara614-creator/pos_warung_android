import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../../db/app_database.dart';

class LanPosClient {
  static const _secureStorage = FlutterSecureStorage();
  static const _urlKey = 'pos_warung_lan_server_url';
  static const _tokenKey = 'pos_warung_lan_client_token';

  Future<Map<String, String>?> loadConfig() async {
    final url = await _secureStorage.read(key: _urlKey);
    final token = await _secureStorage.read(key: _tokenKey);
    if (url == null || token == null || url.isEmpty || token.isEmpty) return null;
    return {'url': url, 'token': token};
  }

  static String normalizeServerUrl(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'/+    if (token.trim().length < 40) {
      throw const FormatException('Kode akses server tidak valid.');
    }
    await _secureStorage.write(key: _urlKey, value: normalized);
    await _secureStorage.write(key: _tokenKey, value: token.trim());
  }

  Future<void> clearConfig() async {
    await _secureStorage.delete(key: _urlKey);
    await _secureStorage.delete(key: _tokenKey);
  }

  Future<List<Product>> fetchProducts() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/products'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 8));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Server menolak permintaan (HTTP ${response.statusCode}).');
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      final rows = data['products'] as List<dynamic>;
      final documents = await getApplicationDocumentsDirectory();
      final photoDirectory = Directory('${documents.path}/lan_product_photos');
      await photoDirectory.create(recursive: true);
      final products = <Product>[];
      for (final raw in rows) {
        final item = raw as Map<String, dynamic>;
        final id = item['id'] as int;
        final updatedAt = DateTime.parse(item['updatedAt'] as String);
        String? photoPath;
        if (item['hasPhoto'] == true) {
          photoPath = await _downloadPhoto(config, id, (item['photoStamp'] as int?) ?? updatedAt.millisecondsSinceEpoch, photoDirectory);
        }
        products.add(Product(
          id: id,
          storeId: 'store_01',
          barcode: item['barcode'] as String?,
          photoPath: photoPath,
          name: item['name'] as String,
          sellPrice: item['sellPrice'] as int,
          costPrice: item['costPrice'] as int,
          stock: item['stock'] as int,
          updatedAt: updatedAt,
        ));
      }
      return products;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _downloadPhoto(
    Map<String, String> config,
    int productId,
    int photoStamp,
    Directory directory,
  ) async {
    final file = File('${directory.path}/product_${productId}_$photoStamp.bin');
    if (await file.exists() && await file.length() > 0) return file.path;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/products/$productId/photo'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 8));
      if (response.statusCode != HttpStatus.ok || (response.contentLength > 5 * 1024 * 1024)) {
        await response.drain<void>();
        return null;
      }
      final bytes = await response.fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) return null;
      await file.writeAsBytes(bytes, flush: true);
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File && entity.path.startsWith('${directory.path}/product_${productId}_') && entity.path != file.path) {
          try { await entity.delete(); } catch (_) {}
        }
      }
      return file.path;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> fetchStoreProfile() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/store-profile'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 8));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) throw HttpException('Profil toko tidak dapat dimuat.');
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Map<String, dynamic>>> fetchTransactionHistory() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/transactions/history'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Riwayat transaksi dari HP utama gagal dimuat (HTTP ${response.statusCode}).');
      }
      const maxBytes = 2 * 1024 * 1024;
      if (response.contentLength > maxBytes) {
        await response.drain<void>();
        throw const FormatException('Riwayat transaksi terlalu besar untuk dimuat.');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('Riwayat transaksi terlalu besar untuk dimuat.');
        }
        bytes.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic> || decoded['schemaVersion'] != 1 || decoded['transactions'] is! List) {
        throw const FormatException('Format riwayat transaksi dari HP utama tidak valid.');
      }
      return (decoded['transactions'] as List).map((raw) {
        if (raw is! Map<String, dynamic> || raw['items'] is! List) {
          throw const FormatException('Detail riwayat transaksi tidak lengkap.');
        }
        return raw;
      }).toList();
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> fetchFinanceSnapshot() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/finance/snapshot'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Data keuangan dari HP utama gagal dimuat (HTTP ${response.statusCode}).');
      }
      if (response.contentLength > 8 * 1024 * 1024) {
        await response.drain<void>();
        throw const FormatException('Data keuangan terlalu besar untuk disinkronkan sekaligus.');
      }
      // Enforce the response limit in bytes (not decoded characters), and
      // apply a timeout to the body stream as well as the response headers.
      const maxBytes = 8 * 1024 * 1024;
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('Data keuangan terlalu besar untuk disinkronkan sekaligus.');
        }
        bytes.addAll(chunk);
      }
      final body = utf8.decode(bytes);
      final data = jsonDecode(body);
      if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
        throw const FormatException('Format data keuangan dari HP utama tidak dikenali.');
      }
      const collections = [
        'products', 'suppliers', 'purchases', 'purchaseItems', 'supplierPayments',
        'expenses', 'customers', 'receivables', 'receivablePayments',
        'cashMovements', 'stockMovements',
      ];
      for (final key in collections) {
        if (data[key] is! List) {
          throw FormatException('Data keuangan tidak lengkap: $key.');
        }
      }
      return data;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> submitTransaction({
    required String requestId,
    required int paid,
    required int discount,
    required String paymentMethod,
    required List<Map<String, int>> items,
    required String deviceId,
  }) async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.postUrl(_serverUri(config, '/v1/transactions'));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}')
        ..contentType = ContentType.json;
      request.write(jsonEncode({
        'requestId': requestId,
        'paid': paid,
        'discount': discount,
        'paymentMethod': paymentMethod,
        'deviceId': deviceId,
        'items': items,
      }));
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.contentLength > 64 * 1024) {
        await response.drain<void>();
        throw const FormatException('Respons transaksi dari HP utama terlalu besar.');
      }
      const maxResponseBytes = 64 * 1024;
      final responseBytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        if (responseBytes.length + chunk.length > maxResponseBytes) {
          throw const FormatException('Respons transaksi dari HP utama terlalu besar.');
        }
        responseBytes.addAll(chunk);
      }
      final body = utf8.decode(responseBytes);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Format respons transaksi dari HP utama tidak valid.');
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException((decoded['error'] ?? 'Transaksi gagal di server pusat').toString());
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> testConnection(String url, String token) async {
    final normalized = normalizeServerUrl(url);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final healthRequest = await client.getUrl(Uri.parse('$normalized/health'));
      final healthResponse = await healthRequest.close().timeout(const Duration(seconds: 5));
      if (healthResponse.statusCode != HttpStatus.ok) {
        throw HttpException('HP utama belum merespons.');
      }
      final productsRequest = await client.getUrl(Uri.parse('$normalized/v1/products'));
      productsRequest.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
      final productsResponse = await productsRequest.close().timeout(const Duration(seconds: 8));
      if (productsResponse.statusCode != HttpStatus.ok) {
        throw HttpException('Kode akses salah atau akses ditolak.');
      }
    } finally {
      client.close(force: true);
    }
  }
}
), '');
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.scheme != 'http' || uri.host.isEmpty ||
        uri.port != 8765 || uri.userInfo.isNotEmpty || uri.hasQuery ||
        uri.hasFragment || (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException(
        'Alamat server harus berupa IP lokal, contoh http://192.168.1.10:8765',
      );
    }
    final address = InternetAddress.tryParse(uri.host);
    if (address == null || address.type != InternetAddressType.IPv4 ||
        !_isPrivateIpv4(address.address)) {
      throw const FormatException(
        'Server hanya boleh memakai alamat IPv4 lokal/private milik jaringan warung.',
      );
    }
    return 'http://${address.address}:8765';
  }

  static bool _isPrivateIpv4(String value) {
    final parts = value.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((part) => part == null || part < 0 || part > 255)) {
      return false;
    }
    final a = parts[0]!;
    final b = parts[1]!;
    return a == 10 ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168) ||
        (a == 169 && b == 254);
  }

  Uri _serverUri(Map<String, String> config, String path) =>
      Uri.parse('${normalizeServerUrl(config['url']!)}$path');

  Future<void> saveConfig(String url, String token) async {
    final normalized = normalizeServerUrl(url);
    if (token.trim().length < 40) {
      throw const FormatException('Kode akses server tidak valid.');
    }
    await _secureStorage.write(key: _urlKey, value: normalized);
    await _secureStorage.write(key: _tokenKey, value: token.trim());
  }

  Future<void> clearConfig() async {
    await _secureStorage.delete(key: _urlKey);
    await _secureStorage.delete(key: _tokenKey);
  }

  Future<List<Product>> fetchProducts() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/products'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 8));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Server menolak permintaan (HTTP ${response.statusCode}).');
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      final rows = data['products'] as List<dynamic>;
      final documents = await getApplicationDocumentsDirectory();
      final photoDirectory = Directory('${documents.path}/lan_product_photos');
      await photoDirectory.create(recursive: true);
      final products = <Product>[];
      for (final raw in rows) {
        final item = raw as Map<String, dynamic>;
        final id = item['id'] as int;
        final updatedAt = DateTime.parse(item['updatedAt'] as String);
        String? photoPath;
        if (item['hasPhoto'] == true) {
          photoPath = await _downloadPhoto(config, id, (item['photoStamp'] as int?) ?? updatedAt.millisecondsSinceEpoch, photoDirectory);
        }
        products.add(Product(
          id: id,
          storeId: 'store_01',
          barcode: item['barcode'] as String?,
          photoPath: photoPath,
          name: item['name'] as String,
          sellPrice: item['sellPrice'] as int,
          costPrice: item['costPrice'] as int,
          stock: item['stock'] as int,
          updatedAt: updatedAt,
        ));
      }
      return products;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _downloadPhoto(
    Map<String, String> config,
    int productId,
    int photoStamp,
    Directory directory,
  ) async {
    final file = File('${directory.path}/product_${productId}_$photoStamp.bin');
    if (await file.exists() && await file.length() > 0) return file.path;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/products/$productId/photo'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 8));
      if (response.statusCode != HttpStatus.ok || (response.contentLength > 5 * 1024 * 1024)) {
        await response.drain<void>();
        return null;
      }
      final bytes = await response.fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) return null;
      await file.writeAsBytes(bytes, flush: true);
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File && entity.path.startsWith('${directory.path}/product_${productId}_') && entity.path != file.path) {
          try { await entity.delete(); } catch (_) {}
        }
      }
      return file.path;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> fetchStoreProfile() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/store-profile'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 8));
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) throw HttpException('Profil toko tidak dapat dimuat.');
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Map<String, dynamic>>> fetchTransactionHistory() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/transactions/history'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Riwayat transaksi dari HP utama gagal dimuat (HTTP ${response.statusCode}).');
      }
      const maxBytes = 2 * 1024 * 1024;
      if (response.contentLength > maxBytes) {
        await response.drain<void>();
        throw const FormatException('Riwayat transaksi terlalu besar untuk dimuat.');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('Riwayat transaksi terlalu besar untuk dimuat.');
        }
        bytes.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic> || decoded['schemaVersion'] != 1 || decoded['transactions'] is! List) {
        throw const FormatException('Format riwayat transaksi dari HP utama tidak valid.');
      }
      return (decoded['transactions'] as List).map((raw) {
        if (raw is! Map<String, dynamic> || raw['items'] is! List) {
          throw const FormatException('Detail riwayat transaksi tidak lengkap.');
        }
        return raw;
      }).toList();
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> fetchFinanceSnapshot() async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(_serverUri(config, '/v1/finance/snapshot'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}');
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Data keuangan dari HP utama gagal dimuat (HTTP ${response.statusCode}).');
      }
      if (response.contentLength > 8 * 1024 * 1024) {
        await response.drain<void>();
        throw const FormatException('Data keuangan terlalu besar untuk disinkronkan sekaligus.');
      }
      // Enforce the response limit in bytes (not decoded characters), and
      // apply a timeout to the body stream as well as the response headers.
      const maxBytes = 8 * 1024 * 1024;
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('Data keuangan terlalu besar untuk disinkronkan sekaligus.');
        }
        bytes.addAll(chunk);
      }
      final body = utf8.decode(bytes);
      final data = jsonDecode(body);
      if (data is! Map<String, dynamic> || data['schemaVersion'] != 1) {
        throw const FormatException('Format data keuangan dari HP utama tidak dikenali.');
      }
      const collections = [
        'products', 'suppliers', 'purchases', 'purchaseItems', 'supplierPayments',
        'expenses', 'customers', 'receivables', 'receivablePayments',
        'cashMovements', 'stockMovements',
      ];
      for (final key in collections) {
        if (data[key] is! List) {
          throw FormatException('Data keuangan tidak lengkap: $key.');
        }
      }
      return data;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> submitTransaction({
    required String requestId,
    required int paid,
    required int discount,
    required String paymentMethod,
    required List<Map<String, int>> items,
    required String deviceId,
  }) async {
    final config = await loadConfig();
    if (config == null) throw StateError('Mode kasir jaringan belum diatur.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.postUrl(_serverUri(config, '/v1/transactions'));
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer ${config['token']}')
        ..contentType = ContentType.json;
      request.write(jsonEncode({
        'requestId': requestId,
        'paid': paid,
        'discount': discount,
        'paymentMethod': paymentMethod,
        'deviceId': deviceId,
        'items': items,
      }));
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.contentLength > 64 * 1024) {
        await response.drain<void>();
        throw const FormatException('Respons transaksi dari HP utama terlalu besar.');
      }
      const maxResponseBytes = 64 * 1024;
      final responseBytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        if (responseBytes.length + chunk.length > maxResponseBytes) {
          throw const FormatException('Respons transaksi dari HP utama terlalu besar.');
        }
        responseBytes.addAll(chunk);
      }
      final body = utf8.decode(responseBytes);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Format respons transaksi dari HP utama tidak valid.');
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException((decoded['error'] ?? 'Transaksi gagal di server pusat').toString());
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> testConnection(String url, String token) async {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final healthRequest = await client.getUrl(Uri.parse('$normalized/health'));
      final healthResponse = await healthRequest.close().timeout(const Duration(seconds: 5));
      if (healthResponse.statusCode != HttpStatus.ok) {
        throw HttpException('HP utama belum merespons.');
      }
      final productsRequest = await client.getUrl(Uri.parse('$normalized/v1/products'));
      productsRequest.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
      final productsResponse = await productsRequest.close().timeout(const Duration(seconds: 8));
      if (productsResponse.statusCode != HttpStatus.ok) {
        throw HttpException('Kode akses salah atau akses ditolak.');
      }
    } finally {
      client.close(force: true);
    }
  }
}
