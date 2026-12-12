import 'package:intl/intl.dart';
import 'package:unified_esc_pos_printer/unified_esc_pos_printer.dart';

import '../../db/app_database.dart';

class ReceiptPrinterService {
  ReceiptPrinterService(this.db, {required this.deviceId});

  final AppDatabase db;
  final String deviceId;

  Future<String?> printReceipt({
    required String storeId,
    required String fallbackStoreName,
    required String invoice,
    required List<Map<String, dynamic>> items,
    required int subtotal,
    required int discount,
    required int total,
    required int paid,
    required int change,
    required String paymentMethod,
    DateTime? createdAt,
  }) async {
    final settings = await (db.select(db.printerSettings)
          ..where((p) => p.deviceId.equals(deviceId)))
        .getSingleOrNull();
    if (settings == null || settings.printerType == 'none') return null;

    final profile = await (db.select(db.storeProfiles)
          ..where((p) => p.storeId.equals(storeId)))
        .getSingleOrNull();
    final manager = PrinterManager();
    try {
      final devices = await manager.scanPrinters(timeout: const Duration(seconds: 5));
      PrinterDevice? device;
      for (final candidate in devices) {
        final address = switch (candidate) {
          NetworkPrinterDevice(host: final host) => host,
          BluetoothPrinterDevice(address: final value) => value,
          BlePrinterDevice(deviceId: final value) => value,
          UsbPrinterDevice(identifier: final value) => value,
          _ => '',
        };
        if ((settings.address != null && address == settings.address) ||
            candidate.name == settings.printerName) {
          device = candidate;
          break;
        }
      }
      if (device == null) return 'Printer tidak ditemukan atau sedang mati.';
      await manager.connect(device);
      final width = settings.paperWidth == 80 ? PaperSize.mm80 : PaperSize.mm58;
      final ticket = await Ticket.create(width);
      final money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
      ticket.text(profile?.storeName ?? fallbackStoreName,
          align: PrintAlign.center, style: const PrintTextStyle(bold: true));
      final addressText = profile?.address?.trim() ?? '';
      if (addressText.isNotEmpty) await ticket.textRaster(addressText, align: PrintAlign.center);
      ticket.separator();
      ticket.text('NOTA PENJUALAN', align: PrintAlign.center);
      ticket.text(invoice);
      ticket.text(DateFormat('dd/MM/yyyy HH:mm').format(createdAt ?? DateTime.now()));
      ticket.separator();
      for (final item in items) {
        ticket.text((item['name'] ?? '').toString());
        ticket.row([
          PrintColumn(text: '${item['qty']} x ${money.format(item['price'])}', flex: 2),
          PrintColumn(text: money.format(item['subtotal']), flex: 1, align: PrintAlign.right),
        ]);
      }
      ticket.separator();
      ticket.row([PrintColumn(text: 'Subtotal', flex: 2), PrintColumn(text: money.format(subtotal), flex: 1, align: PrintAlign.right)]);
      if (discount > 0) {
        ticket.row([PrintColumn(text: 'Diskon', flex: 2), PrintColumn(text: '-${money.format(discount)}', flex: 1, align: PrintAlign.right)]);
      }
      ticket.row([
        PrintColumn(text: 'TOTAL', flex: 2, style: const PrintTextStyle(bold: true)),
        PrintColumn(text: money.format(total), flex: 1, align: PrintAlign.right, style: const PrintTextStyle(bold: true)),
      ]);
      ticket.text('Bayar: ${money.format(paid)}');
      ticket.text('Kembali: ${money.format(change)}');
      ticket.text('Metode: ${_paymentLabel(paymentMethod)}');
      ticket.separator();
      ticket.text('Terima kasih telah berbelanja', align: PrintAlign.center);
      ticket.emptyLines();
      ticket.emptyLines();
      ticket.emptyLines();
      ticket.cut();
      await manager.printTicket(ticket);
      await manager.waitWriteComplete();
      return null;
    } catch (error) {
      return error.toString();
    } finally {
      try { await manager.disconnect(); } catch (_) {}
      manager.dispose();
    }
  }

  String _paymentLabel(String value) {
    switch (value) {
      case 'transfer': return 'Transfer bank';
      case 'qris': return 'QRIS';
      case 'debit': return 'Kartu debit';
      case 'other': return 'Lainnya';
      default: return 'Tunai';
    }
  }
}
