import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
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
  final bool photoOnly;
  final bool persistPhoto;

  const VisionScanScreen({
    super.key,
    this.db,
    this.visionService,
    this.storeId,
    this.allowPhotoCapture = true,
    this.photoOnly = false,
    this.persistPhoto = true,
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
  void initState() {
    super.initState();
    if (widget.photoOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _capturePhoto();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finishWith(ScanResult result) {
    if (_isPopped) return;
    _isPopped = true;
    if (!widget.photoOnly) _controller.stop();
    if (mounted) {
      Navigator.of(context).pop<ScanResult>(result);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isPopped || widget.photoOnly) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _finishWith(ScanResult(barcode: raw));
        break;
      }
    }
  }

  Future<void> _capturePhoto() async {
    // Hentikan stream scanner sebelum membuka kamera dari image_picker.
    if (!widget.photoOnly) await _controller.stop();
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 800,
      );
      if (!mounted) return;
      if (photo == null) {
        if (widget.photoOnly) {
          if (mounted) Navigator.of(context).pop<ScanResult>();
        } else {
          await _controller.start();
        }
        return;
      }

      // Untuk scan kasir, gunakan file sementara agar foto tidak menumpuk di penyimpanan produk.
      if (!widget.persistPhoto) {
        if (mounted) _finishWith(ScanResult(photoPath: photo.path));
        return;
      }

      // Simpan salinan permanen; path cache milik image_picker dapat dibersihkan OS.
      final appDir = await getApplicationDocumentsDirectory();
      final photoDir = Directory(p.join(appDir.path, 'product_photos'));
      await photoDir.create(recursive: true);
      final extension = p.extension(photo.path).isEmpty ? '.jpg' : p.extension(photo.path);
      final savedPath = p.join(
        photoDir.path,
        'product_${DateTime.now().microsecondsSinceEpoch}$extension',
      );
      final originalBytes = await File(photo.path).readAsBytes();
      final decoded = img.decodeImage(originalBytes);
      if (decoded == null) throw StateError('Foto tidak dapat dibaca.');
      final resized = decoded.width > 800
          ? img.copyResize(decoded, width: 800)
          : decoded;
      final compressedBytes = img.encodeJpg(resized, quality: 65);
      await File(savedPath).writeAsBytes(compressedBytes, flush: true);
      if (mounted) _finishWith(ScanResult(photoPath: savedPath));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengambil foto: $error')),
        );
        if (widget.photoOnly) {
          Navigator.of(context).pop<ScanResult>();
        } else {
          await _controller.start();
        }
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
        title: Text(widget.photoOnly ? 'Scan AI Barang' : (widget.allowPhotoCapture ? 'Scan Barcode / AI Kamera' : 'Scan Barcode')),
        actions: widget.photoOnly ? const [] : [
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
      body: widget.photoOnly
          ? const Center(child: CircularProgressIndicator())
          : Stack(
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
