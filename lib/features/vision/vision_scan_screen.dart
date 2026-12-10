import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../db/app_database.dart';
import 'ai_vision_service.dart';

class ScanResult {
  final String? barcode;
  final String? photoPath;

  const ScanResult({this.barcode, this.photoPath});
}

class VisionScanScreen extends StatefulWidget {
  final AppDatabase? db;
  final AiVisionService? visionService;
  final String? storeId;
  final bool allowPhotoCapture;

  const VisionScanScreen({
    super.key,
    this.db,
    this.visionService,
    this.storeId,
    this.allowPhotoCapture = true,
  });

  @override
  State<VisionScanScreen> createState() => _VisionScanScreenState();
}

class _VisionScanScreenState extends State<VisionScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
    torchEnabled: false,
  );
  final ImagePicker _picker = ImagePicker();

  bool _isPopped = false;
  bool _torchOn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finishWith(ScanResult result) {
    if (_isPopped) return;
    _isPopped = true;
    _controller.stop();
    if (mounted) {
      Navigator.of(context).pop<ScanResult>(result);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isPopped) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _finishWith(ScanResult(barcode: raw));
        break;
      }
    }
  }

  Future<void> _capturePhoto() async {
    final photo = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 75,
      maxWidth: 800,
    );
    if (photo != null && mounted) {
      _finishWith(ScanResult(photoPath: photo.path));
    }
  }

  Future<void> _toggleTorch() async {
    await _controller.toggleTorch();
    if (mounted) {
      setState(() => _torchOn = !_torchOn);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Barcode / AI Kamera'),
        actions: [
          IconButton(
            tooltip: 'Flash',
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: _toggleTorch,
          ),
          IconButton(
            tooltip: 'Ganti Kamera',
            icon: const Icon(Icons.cameraswitch),
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
          ),
          Center(
            child: Container(
              width: 260,
              height: 150,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.greenAccent, width: 2.5),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.allowPhotoCapture)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FilledButton.icon(
                      onPressed: _capturePhoto,
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('Ambil Foto Barang (AI Scan)'),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Arahkan ke barcode atau gunakan tombol foto untuk pencocokan visual barang.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
