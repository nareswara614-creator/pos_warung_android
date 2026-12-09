class ThermalPrinterService {
  bool isConnected = false;

  Future<bool> connect(String address) async {
    isConnected = true;
    return isConnected;
  }

  Future<void> disconnect() async {
    isConnected = false;
  }

  Future<void> printText(String text) async {
    // Kirim data ke printer thermal Bluetooth / ESC-POS
  }

  void dispose() {
    isConnected = false;
  }
}
