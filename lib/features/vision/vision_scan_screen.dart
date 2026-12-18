import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:camera/camera.dart';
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
  CameraController? _cameraController;

  bool _isPopped = false;
  bool _torchOn = false;
  bool _takingPhoto = false;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    if (widget.photoOnly) _initializeDirectCamera();
  }

  Future<void> _initializeDirectCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('Kamera tidak ditemukan.');
      final backCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        backCamera,
        // Preset rendah lebih kompatibel dengan perangkat Android yang
        // bermasalah merender texture preview pada resolusi menengah.
        ResolutionPreset.low,
        enableAudio: false,
      );
      _cameraController = controller;
      await controller.initialize();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _cameraError = 'Kamera tidak dapat dibuka: $error');
    }
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _finishWith(ScanResult result) {
    if (_isPopped) return;
    _isPopped = true;
    if (!widget.photoOnly) _controller.stop();
    if (mounted) Navigator.of(context).pop<ScanResult>(result);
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
    if (_takingPhoto) return;
    setState(() => _takingPhoto = true);
    try {
      XFile photo;
      if (widget.photoOnly) {
        final camera = _cameraController;
        if (camera == null || !camera.value.isInitialized) {
          throw StateError('Kamera belum siap.');
        }
        // Ambil foto langsung dari preview aplikasi; tidak membuka aplikasi kamera
        // eksternal sehingga tidak ada layar konfirmasi centang/X.
        photo = await camera.takePicture();
      } else {
        await _controller.stop();
        final picked = await _picker.pickImage(
          source: ImageSource.camera,
          imageQuality: 75,
          maxWidth: 800,
        );
        if (picked == null) {
          if (mounted) await _controller.start();
          return;
        }
        photo = picked;
      }

      if (!mounted) return;
      if (!widget.persistPhoto) {
        _finishWith(ScanResult(photoPath: photo.path));
        return;
      }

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
        if (!widget.photoOnly) await _controller.start();
      }
    } finally {
      if (mounted && !_isPopped) setState(() => _takingPhoto = false);
    }
  }

  Future<void> _toggleTorch() async {
    if (widget.photoOnly) {
      final camera = _cameraController;
      if (camera == null || !camera.value.isInitialized) return;
      final enable = ! _torchOn;
      await camera.setFlashMode(enable ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = enable);
      return;
    }
    await _controller.toggleTorch();
    if (mounted) setState(() => _torchOn = !_torchOn);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.photoOnly ? 'Scan AI Barang' : (widget.allowPhotoCapture ? 'Scan Barcode / AI Kamera' : 'Scan Barcode')),
        actions: [
          if (widget.photoOnly)
            IconButton(
              tooltip: 'Flash',
              icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
              onPressed: _toggleTorch,
            )
          else ...[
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
        ],
      ),
      body: widget.photoOnly
          ? _buildDirectCamera()
          : Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(controller: _controller, onDetect: _onDetect),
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

  Widget _buildDirectCamera() {
    final camera = _cameraController;
    if (_cameraError != null) return Center(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(_cameraError!, textAlign: TextAlign.center),
    ));
    if (camera == null || !camera.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreview(camera),
        Positioned(
          left: 0,
          right: 0,
          bottom: 28,
          child: Center(
            child: GestureDetector(
              onTap: _takingPhoto ? null : _capturePhoto,
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: Colors.teal, width: 6),
                ),
                child: _takingPhoto
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.camera_alt, size: 32, color: Colors.black87),
              ),
            ),
          ),
        ),
        const Positioned(
          top: 18,
          left: 16,
          right: 16,
          child: Text(
            'Arahkan kamera ke barang, lalu tekan tombol putih. Foto langsung diproses AI.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 5, color: Colors.black)]),
          ),
        ),
      ],
    );
  }
}
