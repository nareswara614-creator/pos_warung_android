import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../db/app_database.dart';

/// Authenticated LAN API hosted by the primary POS phone.
class LanPosServer {
  LanPosServer(this.db);

  final AppDatabase db;
  static const int port = 8765;
  static const _tokenKey = 'pos_warung_lan_server_token';
  static const _secureStorage = FlutterSecureStorage();

  final List<HttpServer> _servers = [];
  final List<StreamSubscription<HttpRequest>> _subscriptions = [];
  String? _token;

  bool get isRunning => _servers.isNotEmpty;
  String? get token => _token;

  Future<String> ensureToken() async {
    final existing = await _secureStorage.read(key: _tokenKey);
    if (existing != null && existing.length >= 40) {
      _token = existing;
      return existing;
    }
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final generated = base64UrlEncode(bytes).replaceAll('=', '');
    await _secureStorage.write(key: _tokenKey, value: generated);
    _token = generated;
    return generated;
  }

  Future<List<String>> start() async {
    if (isRunning) return localAddresses();
    await ensureToken();
    final addresses = await localAddresses();
    if (addresses.isEmpty) {
      throw StateError('Tidak ada alamat Wi-Fi lokal. Aktifkan Wi-Fi atau hotspot terlebih dahulu.');
    }
    try {
      for (final ip in addresses) {
        final server = await HttpServer.bind(InternetAddress(ip), port, shared: false);
        _servers.add(server);
        _subscriptions.add(server.listen(_handleRequest, onError: (_) {}, cancelOnError: false));
      }
    } catch (_) {
      await stop();
      rethrow;
    }
    return addresses;
  }

  Future<void> stop() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    for (final server in _servers) {
      await server.close(force: true);
    }
    _servers.clear();
  }

  Future<List<String>> localAddresses() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    final addresses = <String>{};
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (!address.isLoopback && address.type == InternetAddressType.IPv4 && isAllowedLanIpv4(address.address)) {
          addresses.add(address.address);
        }
      }
    }
    return addresses.toList()..sort();
  }

  /// Returns true only for RFC 1918 private IPv4 addresses.
  ///
  /// Link-local (169.254.0.0/16), loopback, shared, documentation,
  /// multicast, reserved and public ranges are intentionally excluded.
  static bool isAllowedLanIpv4(String value) {
    final parts = value.split('.').map((part) => int.tryParse(part)).toList();
    if (parts.length != 4 ||
        parts.any((part) => part == null || part < 0 || part > 255)) {
      return false;
    }
    final a = parts[0]!;
    final b = parts[1]!;
    return a == 10 ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    response.headers.contentType = ContentType.json;
    response.headers.set('Cache-Control', 'no-store');
    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/health') {
        await _write(response, HttpStatus.ok, {'ok': true, 'service': 'POS Warung LAN'});
        return;
      }
      if (!_authorized(request)) {
        await _write(response, HttpStatus.unauthorized, {'error': 'unauthorized'});
        return;
      }
      if (request.method == 'GET' && path.startsWith('/v1/products/') && path.endsWith('/photo')) {
        final parts = path.split('/');
        final productId = parts.length == 5 ? int.tryParse(parts[3]) : null;
        if (productId == null) {
          await _write(response, HttpStatus.badRequest, {'error': 'invalid_product_id'});
          return;
        }
        final product = await (db.select(db.products)
              ..where((p) => p.id.equals(productId) & p.storeId.equals('store_01')))
            .getSingleOrNull();
        final photoPath = product?.photoPath;
        if (photoPath == null || photoPath.isEmpty) {
          await _write(response, HttpStatus.notFound, {'error': 'photo_not_found'});
          return;
        }
        final photo = File(photoPath);
        if (!await photo.exists()) {
          await _write(response, HttpStatus.notFound, {'error': 'photo_not_found'});
          return;
        }
        response.headers.contentType = ContentType.binary;
        response.add(await photo.readAsBytes());
        await response.close();
        return;
      }
      if (request.method == 'GET' && path == '/v1/store-profile') {
        final profile = await (db.select(db.storeProfiles)
              ..where((p) => p.storeId.equals('store_01')))
            .getSingleOrNull();
        await _write(response, HttpStatus.ok, {
          'storeName': profile?.storeName ?? 'Warung POS',
          'address': profile?.address,
          'phone': profile?.phone,
        });
        return;
      }
      if (request.method == 'GET' && path == '/v1/transactions/history') {
        await _write(response, HttpStatus.ok, await _transactionHistory());
        return;
      }
      if (request.method == 'GET' && path == '/v1/finance/snapshot') {
        await _write(response, HttpStatus.ok, await _financeSnapshot());
        return;
      }
      if (request.method == 'GET' && path == '/v1/products') {
        final products = await (db.select(db.products)
              ..where((p) => p.storeId.equals('store_01'))
              ..orderBy([(p) => OrderingTerm.asc(p.name)]))
            .get();
        await _write(response, HttpStatus.ok, {
          'products': products.map((p) {
            final path = p.photoPath;
            final photoFile = path == null || path.isEmpty ? null : File(path);
            final photoStamp = photoFile != null && photoFile.existsSync()
                ? photoFile.lastModifiedSync().millisecondsSinceEpoch
                : 0;
            return {
            'id': p.id,
            'name': p.name,
            'barcode': p.barcode,
            'sellPrice': p.sellPrice,
            'costPrice': p.costPrice,
            'stock': p.stock,
            'hasPhoto': photoStamp > 0,
            'photoStamp': photoStamp,
            'updatedAt': p.updatedAt.toIso8601String(),
          };
          }).toList(),
        });
        return;
      }
      if (request.method == 'POST' && path == '/v1/transactions') {
        await _createTransaction(request, response);
        return;
      }
      await _write(response, HttpStatus.notFound, {'error': 'not_found'});
    } catch (error) {
      try {
        await _write(response, HttpStatus.internalServerError, {'error': 'server_error'});
      } catch (_) {
        try { await response.close(); } catch (_) {}
      }
    }
  }

  Future<Map<String, dynamic>> _transactionHistory() async {
    return db.transaction(() async {
      const storeId = 'store_01';
      final transactions = await (db.select(db.transactions)
            ..where((t) => t.storeId.equals(storeId))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
            ..limit(100))
          .get();
      final ids = transactions.map((t) => t.id).toList();
      final items = ids.isEmpty
          ? <TransactionItem>[]
          : await (db.select(db.transactionItems)
                ..where((item) => item.transactionId.isIn(ids))
                ..orderBy([(item) => OrderingTerm.asc(item.id)]))
              .get();
      final grouped = <int, List<TransactionItem>>{};
      for (final item in items) {
        grouped.putIfAbsent(item.transactionId, () => []).add(item);
      }
      return {
        'schemaVersion': 1,
        'transactions': transactions.map((t) => {
          'id': t.id,
          'invoice': t.invoiceCode,
          'createdAt': t.createdAt.toIso8601String(),
          'status': t.status,
          'subtotal': (grouped[t.id] ?? []).fold<int>(0, (sum, item) => sum + item.subtotal),
          'discount': t.discountAmount,
          'total': t.totalAmount,
          'paid': t.paidAmount,
          'change': t.changeAmount,
          'receivable': (t.totalAmount - t.paidAmount).clamp(0, t.totalAmount),
          'paymentMethod': t.paymentMethod,
          'items': (grouped[t.id] ?? []).map((item) => {
            'name': item.productName,
            'qty': item.qty,
            'price': item.unitPrice,
            'subtotal': item.subtotal,
          }).toList(),
        }).toList(),
      };
    });
  }

  Future<Map<String, dynamic>> _financeSnapshot() async {
    return db.transaction(() async {
    // The LAN server currently exposes the active store only. Keep every
    // collection scoped to the same store so another store's records cannot
    // leak into the secondary cashier's finance view.
    const storeId = 'store_01';
    final products = await (db.select(db.products)
          ..where((v) => v.storeId.equals(storeId))).get();
    final suppliers = await (db.select(db.suppliers)
          ..where((v) => v.storeId.equals(storeId))).get();
    final purchases = await (db.select(db.purchases)
          ..where((v) => v.storeId.equals(storeId))).get();
    final purchaseIds = purchases.map((v) => v.id).toList();
    final purchaseItems = await (db.select(db.purchaseItems)
          ..where((v) => v.purchaseId.isIn(purchaseIds))).get();
    final supplierPayments = await (db.select(db.supplierPayments)
          ..where((v) => v.storeId.equals(storeId))).get();
    final expenses = await (db.select(db.expenses)
          ..where((v) => v.storeId.equals(storeId))).get();
    final customers = await (db.select(db.customers)
          ..where((v) => v.storeId.equals(storeId))).get();
    final receivables = await (db.select(db.receivables)
          ..where((v) => v.storeId.equals(storeId))).get();
    final receivablePayments = await (db.select(db.receivablePayments)
          ..where((v) => v.storeId.equals(storeId))).get();
    final cashMovements = await (db.select(db.cashMovements)
          ..where((v) => v.storeId.equals(storeId))).get();
    final stockMovements = await (db.select(db.stockMovements)
          ..where((v) => v.storeId.equals(storeId))).get();

    String? date(DateTime? value) => value?.toIso8601String();
    return {
      'schemaVersion': 1,
      'generatedAt': DateTime.now().toIso8601String(),
      'products': products.map((v) => {
        'id': v.id, 'name': v.name, 'stock': v.stock,
        'costPrice': v.costPrice, 'sellPrice': v.sellPrice,
        'updatedAt': date(v.updatedAt),
      }).toList(),
      'suppliers': suppliers.map((v) => {
        'id': v.id, 'name': v.name, 'phone': v.phone, 'address': v.address,
        'notes': v.notes, 'createdAt': date(v.createdAt),
      }).toList(),
      'purchases': purchases.map((v) => {
        'id': v.id, 'supplierId': v.supplierId, 'invoiceNumber': v.invoiceNumber,
        'paymentType': v.paymentType, 'status': v.status, 'totalAmount': v.totalAmount,
        'paidAmount': v.paidAmount, 'dueDate': date(v.dueDate), 'notes': v.notes,
        'createdAt': date(v.createdAt),
      }).toList(),
      'purchaseItems': purchaseItems.map((v) => {
        'id': v.id, 'purchaseId': v.purchaseId, 'productId': v.productId,
        'productName': v.productName, 'qty': v.qty, 'unitCost': v.unitCost,
        'subtotal': v.subtotal,
      }).toList(),
      'supplierPayments': supplierPayments.map((v) => {
        'id': v.id, 'supplierId': v.supplierId, 'purchaseId': v.purchaseId,
        'amount': v.amount, 'paymentMethod': v.paymentMethod, 'notes': v.notes,
        'createdAt': date(v.createdAt),
      }).toList(),
      'expenses': expenses.map((v) => {
        'id': v.id, 'category': v.category, 'amount': v.amount,
        'notes': v.notes, 'hasEvidence': v.evidencePath != null && v.evidencePath!.isNotEmpty,
        'createdAt': date(v.createdAt),
      }).toList(),
      'customers': customers.map((v) => {
        'id': v.id, 'name': v.name, 'phone': v.phone, 'address': v.address,
        'notes': v.notes, 'createdAt': date(v.createdAt),
      }).toList(),
      'receivables': receivables.map((v) => {
        'id': v.id, 'customerId': v.customerId, 'transactionId': v.transactionId,
        'invoiceCode': v.invoiceCode, 'originalAmount': v.originalAmount,
        'paidAmount': v.paidAmount, 'dueDate': date(v.dueDate),
        'status': v.status, 'createdAt': date(v.createdAt),
      }).toList(),
      'receivablePayments': receivablePayments.map((v) => {
        'id': v.id, 'receivableId': v.receivableId, 'amount': v.amount,
        'paymentMethod': v.paymentMethod, 'notes': v.notes,
        'createdAt': date(v.createdAt),
      }).toList(),
      'cashMovements': cashMovements.map((v) => {
        'id': v.id, 'movementType': v.movementType, 'category': v.category,
        'amount': v.amount, 'referenceType': v.referenceType,
        'referenceId': v.referenceId, 'notes': v.notes,
        'createdAt': date(v.createdAt),
      }).toList(),
      'stockMovements': stockMovements.map((v) => {
        'id': v.id, 'productId': v.productId, 'productName': v.productName,
        'qtyDelta': v.qtyDelta, 'stockBefore': v.stockBefore,
        'stockAfter': v.stockAfter, 'reason': v.reason,
        'deviceId': v.deviceId, 'createdAt': date(v.createdAt),
      }).toList(),
    };
    });
  }

  bool _authorized(HttpRequest request) {
    final expected = _token;
    final supplied = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (expected == null || !supplied.startsWith('Bearer ')) return false;
    final candidate = supplied.substring(7);
    if (candidate.length != expected.length) return false;
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected.codeUnitAt(i) ^ candidate.codeUnitAt(i);
    }
    return difference == 0;
  }

  Future<void> _createTransaction(HttpRequest request, HttpResponse response) async {
    const maxRequestBytes = 64 * 1024;
    final bodyBytes = <int>[];
    try {
      await for (final chunk in request.timeout(const Duration(seconds: 12))) {
        if (bodyBytes.length + chunk.length > maxRequestBytes) {
          await _write(response, HttpStatus.requestEntityTooLarge, {'error': 'payload_too_large'});
          return;
        }
        bodyBytes.addAll(chunk);
      }
    } on TimeoutException {
      await _write(response, HttpStatus.requestTimeout, {'error': 'request_timeout'});
      return;
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(bodyBytes));
    } on FormatException {
      await _write(response, HttpStatus.badRequest, {'error': 'invalid_payload'});
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      await _write(response, HttpStatus.badRequest, {'error': 'invalid_payload'});
      return;
    }
    final requestId = (decoded['requestId'] ?? '').toString().trim();
    final paid = decoded['paid'];
    final discount = decoded['discount'] ?? 0;
    final paymentMethod = (decoded['paymentMethod'] ?? 'cash').toString();
    final rawItems = decoded['items'];
    if (requestId.isEmpty || requestId.length > 100 ||
        paid is! int || paid < 0 || discount is! int || !const ['cash', 'transfer', 'qris', 'debit', 'other'].contains(paymentMethod) || rawItems is! List || rawItems.isEmpty) {
      await _write(response, HttpStatus.badRequest, {'error': 'invalid_transaction'});
      return;
    }

    final quantities = <int, int>{};
    for (final raw in rawItems) {
      if (raw is! Map || raw['productId'] is! int || raw['qty'] is! int || raw['qty'] <= 0) {
        await _write(response, HttpStatus.badRequest, {'error': 'invalid_item'});
        return;
      }
      final id = raw['productId'] as int;
      quantities[id] = (quantities[id] ?? 0) + (raw['qty'] as int);
    }
    if (quantities.values.any((qty) => qty <= 0 || qty > 10000)) {
      await _write(response, HttpStatus.badRequest, {'error': 'invalid_quantity'});
      return;
    }

    var duplicate = false;
    late String invoice;
    late int subtotal;
    late int total;
    late int finalPaid;
    late int finalChange;
    final responseItems = <Map<String, dynamic>>[];
    try {
      await db.transaction(() async {
        final prior = await (db.select(db.transactions)
              ..where((t) => t.requestId.equals(requestId)))
            .getSingleOrNull();
        if (prior != null) {
          final priorItems = await (db.select(db.transactionItems)
                ..where((item) => item.transactionId.equals(prior.id)))
              .get();
          subtotal = priorItems.fold<int>(0, (sum, item) => sum + item.subtotal);
          responseItems.addAll(priorItems.map((item) => {
            'productId': item.productId,
            'name': item.productName,
            'qty': item.qty,
            'price': item.unitPrice,
            'subtotal': item.subtotal,
          }));
          final priorQuantities = <int, int>{};
          for (final item in priorItems) {
            priorQuantities[item.productId] = (priorQuantities[item.productId] ?? 0) + item.qty;
          }
          final sameItems = priorQuantities.length == quantities.length &&
              quantities.entries.every((entry) => priorQuantities[entry.key] == entry.value);
          final samePayment = prior.paidAmount == paid &&
              prior.discountAmount == discount &&
              prior.paymentMethod == paymentMethod;
          if (!sameItems || !samePayment) {
            throw StateError('ID permintaan sudah digunakan untuk isi transaksi yang berbeda. Muat ulang kasir dan coba kembali.');
          }
          duplicate = true;
          invoice = prior.invoiceCode;
          total = prior.totalAmount;
          finalPaid = prior.paidAmount;
          finalChange = prior.changeAmount;
          return;
        }

        final products = <Product>[];
        for (final entry in quantities.entries) {
          final product = await (db.select(db.products)
                ..where((p) => p.id.equals(entry.key) & p.storeId.equals('store_01')))
              .getSingleOrNull();
          if (product == null) throw StateError('Barang tidak ditemukan: ${entry.key}');
          if (product.stock < entry.value) throw StateError('Stok ${product.name} tidak mencukupi.');
          products.add(product);
        }

        subtotal = products.fold<int>(
          0,
          (sum, product) => sum + product.sellPrice * quantities[product.id]!,
        );
        responseItems.addAll(products.map((product) => {
          'productId': product.id,
          'name': product.name,
          'qty': quantities[product.id]!,
          'price': product.sellPrice,
          'subtotal': product.sellPrice * quantities[product.id]!,
        }));
        if (discount < 0 || discount > subtotal) throw StateError('Diskon tidak valid.');
        total = subtotal - discount;
        if (paid < 0) throw StateError('Nominal pembayaran tidak valid.');
        if (paymentMethod != 'cash' && paid > total) {
          throw StateError('Pembayaran non-tunai tidak boleh melebihi total transaksi.');
        }

        invoice = 'INV-$requestId';
        final change = paid - total;
        finalPaid = paid;
        finalChange = change;
        final transactionId = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            storeId: const Value('store_01'),
            invoiceCode: invoice,
            requestId: Value(requestId),
            totalAmount: Value(total),
            paidAmount: Value(paid),
            changeAmount: Value(change),
            discountAmount: Value(discount),
            paymentMethod: Value(paymentMethod),
          ),
        );

        for (final product in products) {
          final qty = quantities[product.id]!;
          final nextStock = product.stock - qty;
          await db.into(db.transactionItems).insert(
            TransactionItemsCompanion.insert(
              transactionId: transactionId,
              productId: product.id,
              productName: product.name,
              qty: Value(qty),
              unitPrice: Value(product.sellPrice),
              subtotal: Value(product.sellPrice * qty),
              unitCost: Value(product.costPrice),
            ),
          );
          await (db.update(db.products)..where((p) => p.id.equals(product.id)))
              .write(ProductsCompanion(
                stock: Value(nextStock),
                updatedAt: Value(DateTime.now()),
              ));
          final rawDeviceId = (decoded['deviceId'] ?? 'kasir_lan').toString();
          final deviceId = rawDeviceId.substring(0, min(64, rawDeviceId.length));
          await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              storeId: const Value('store_01'),
              productId: product.id,
              productName: product.name,
              qtyDelta: -qty,
              stockBefore: product.stock,
              stockAfter: nextStock,
              reason: 'Penjualan $invoice',
              deviceId: Value(deviceId),
              requestId: Value('$requestId:stock:${product.id}'),
            ),
          );
        }
        if (paid > 0) {
          await db.into(db.cashMovements).insert(CashMovementsCompanion.insert(
            storeId: const Value('store_01'), movementType: 'in',
            category: 'Penjualan - $paymentMethod', amount: paid >= total ? total : paid,
            referenceType: const Value('transaction'), referenceId: Value(transactionId),
            requestId: Value('$requestId:cash'),
          ));
        }
        if (paid < total) {
          await db.into(db.receivables).insert(ReceivablesCompanion.insert(
            storeId: const Value('store_01'), transactionId: Value(transactionId),
            invoiceCode: invoice, originalAmount: total - paid,
            requestId: Value('$requestId:receivable'),
            dueDate: Value(DateTime.now().add(const Duration(days: 30))),
          ));
        }
      });

      await _write(response, HttpStatus.ok, {
        'ok': true,
        'duplicate': duplicate,
        'invoice': invoice,
        'subtotal': subtotal,
        'total': total,
        'paid': finalPaid,
        'change': finalChange,
        'items': responseItems,
      });
    } on StateError catch (error) {
      await _write(response, HttpStatus.conflict, {'error': error.message});
    }
  }

  Future<void> _write(HttpResponse response, int status, Object value) async {
    response.statusCode = status;
    response.write(jsonEncode(value));
    await response.close();
  }
}
