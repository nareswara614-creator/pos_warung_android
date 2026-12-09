import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

class WhatsAppHelper {
  static final _rupiah = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  static String normalizePhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('0')) {
      digits = '62${digits.substring(1)}';
    }
    return digits;
  }

  static Future<bool> sendDebtReminder({
    required String storeName,
    required String customerName,
    required String rawPhone,
    required int debtAmount,
  }) async {
    final phone = normalizePhone(rawPhone);
    if (phone.isEmpty || debtAmount <= 0) return false;

    final message = 'Halo Kak *$customerName*,\n'
        'Pengingat catatan kasbon belanja di *$storeName*:\n'
        'Total Sisa Kasbon: *${_rupiah.format(debtAmount)}*\n\n'
        'Mohon konfirmasinya bila berkenan dilunasi atau dicicil. Terima kasih!';

    final uri = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(message)}',
    );

    if (await canLaunchUrl(uri)) {
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return false;
  }
}
