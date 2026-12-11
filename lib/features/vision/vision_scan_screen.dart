import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../db/app_database.dart';
import 'ai_vision_service.dart';

enum VisionScanMode { combined, barcode, aiLookup, productPhoto }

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
  final VisionScanMode mode;

  const VisionScanScreen({
    super.key,
    this.db,
    this.visionService,
    this.storeId,
    this.allowPhotoCapture = true,
    this.mode = VisionScanMode.combined,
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
    if (widget.mode == VisionScanMode.barcode || widget.mode == VisionScanMode.combined) {
      _controller.stop();
    }
    if (mounted) {
      Navigator.of(context).pop<ScanResult>(result);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isPopped || widget.mode == VisionScanMode.aiLookup || widget.mode == VisionScanMode.productPhoto) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _finishWith(ScanResult(barcode: raw));
        break;
      }
    }
  }

  Future<void> _capturePhoto() async {
    // Hentikan stream hanya pada mode gabungan yang menampilkan scanner.
    if (widget.mode == VisionScanMode.combined) await _controller.stop();
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 800,
      );
      if (!mounted) return;
      if (photo == null) {
        if (widget.mode == VisionScanMode.combined) await _controller.start();
        return;
      }

      // Simpan salinan permanen; path cache milik image_picker dapat dibersihkan OS.
      final appDir = widget.mode == VisionScanMode.aiLookup
          ? await getTemporaryDirectory()
          : await getApplicationDocumentsDirectory();
      final photoDir = Directory(p.join(appDir.path, widget.mode == VisionScanMode.aiLookup ? 'pos_ai_temp' : 'product_photos'));
      await photoDir.create(recursive: true);
      final extension = p.extension(photo.path).isEmpty ? '.jpg' : p.extension(photo.path);
      final savedPath = p.join(
        photoDir.path,
        '${widget.mode == VisionScanMode.aiLookup ? 'scan' : 'product'}_${DateTime.now().microsecondsSinceEpoch}$extension',
      );
      await File(photo.path).copy(savedPath);
      if (mounted) _finishWith(ScanResult(photoPath: savedPath));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengambil foto: $error')),
        );
        if (widget.mode == VisionScanMode.combined) await _controller.start();
      }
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
        title: Text(widget.mode == VisionScanMode.barcode ? 'Scan Barcode' : widget.mode == VisionScanMode.aiLookup ? 'Scan AI Barang' : widget.mode == VisionScanMode.productPhoto ? 'Foto Produk' : 'Scan Barcode / AI Kamera'),
        actions: [
          if (widget.mode == VisionScanMode.barcode || widget.mode == VisionScanMode.combined) IconButton(
            tooltip: 'Flash',
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: _toggleTorch,
          ),
          if (widget.mode == VisionScanMode.barcode || widget.mode == VisionScanMode.combined) IconButton(
            tooltip: 'Ganti Kamera',
            icon: const Icon(Icons.cameraswitch),
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.mode == VisionScanMode.barcode || widget.mode == VisionScanMode.combined)
            MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
            )
          else
            const ColoredBox(
              color: Colors.black,
              child: Center(child: Icon(Icons.camera_alt_outlined, color: Colors.white70, size: 72)),
            ),
          if (widget.mode == VisionScanMode.barcode || widget.mode == VisionScanMode.combined)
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
                if (widget.allowPhotoCapture && widget.mode != VisionScanMode.barcode)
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
                    widget.mode == VisionScanMode.barcode
                        ? 'Arahkan kamera ke barcode barang.'
                        : widget.mode == VisionScanMode.aiLookup
                            ? 'Ambil satu foto. POS akan langsung mencari barang yang cocok.'
                            : widget.mode == VisionScanMode.productPhoto
                                ? 'Ambil foto katalog barang untuk disimpan.'
                                : 'Arahkan ke barcode atau gunakan tombol foto untuk pencocokan visual barang.',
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
