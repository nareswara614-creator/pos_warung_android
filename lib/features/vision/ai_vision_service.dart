import 'dart:io';
import 'package:drift/drift.dart';
import 'package:image/image.dart' as img;
import '../../db/app_database.dart';

class AiVisionService {
  final AppDatabase? db;

  const AiVisionService({this.db});

  /// Mencocokkan foto barang dengan barang tersimpan menggunakan perbandingan histogram warna lokal (offline).
  Future<Product?> matchProductByPhoto(
    String photoPath, {
    String storeId = 'store_01',
    List<Product>? candidates,
  }) async {
    if ((db == null && candidates == null) || photoPath.isEmpty) return null;

    try {
      final queryFile = File(photoPath);
      if (!await queryFile.exists()) return null;
      final queryImg = img.decodeImage(await queryFile.readAsBytes());
      if (queryImg == null) return null;

      final queryHist = _computeColorHistogram(queryImg);
      final products = candidates ?? await (db!.select(db!.products)
            ..where((p) => p.storeId.equals(storeId) & p.photoPath.isNotNull()))
          .get();

      Product? bestProduct;
      double bestScore = 0.0;

      for (final item in products) {
        final path = item.photoPath;
        if (path == null || path.isEmpty) continue;
        final candidateFile = File(path);
        if (!await candidateFile.exists()) continue;

        final candImg = img.decodeImage(await candidateFile.readAsBytes());
        if (candImg == null) continue;

        final candHist = _computeColorHistogram(candImg);
        final score = _histogramSimilarity(queryHist, candHist);
        if (score > bestScore) {
          bestScore = score;
          bestProduct = item;
        }
      }

      return bestScore >= 0.72 ? bestProduct : null;
    } catch (_) {
      // Foto rusak/tidak dapat dibaca tidak boleh membuat layar kasir crash.
      return null;
    }
  }

  List<double> _computeColorHistogram(img.Image image) {
    final resized = img.copyResize(image, width: 64, height: 64);
    const binsPerChannel = 4;
    const totalBins = binsPerChannel * binsPerChannel * binsPerChannel;
    final hist = List<double>.filled(totalBins, 0);

    for (final pixel in resized) {
      final rBin = (pixel.r.toInt() * binsPerChannel) ~/ 256;
      final gBin = (pixel.g.toInt() * binsPerChannel) ~/ 256;
      final bBin = (pixel.b.toInt() * binsPerChannel) ~/ 256;
      final idx = (rBin * binsPerChannel + gBin) * binsPerChannel + bBin;
      hist[idx] += 1;
    }

    final totalPixels = (resized.width * resized.height).toDouble();
    if (totalPixels > 0) {
      for (var i = 0; i < hist.length; i++) {
        hist[i] /= totalPixels;
      }
    }
    return hist;
  }

  double _histogramSimilarity(List<double> a, List<double> b) {
    double sum = 0;
    for (var i = 0; i < a.length; i++) {
      sum += a[i] < b[i] ? a[i] : b[i];
    }
    return sum.clamp(0.0, 1.0).toDouble();
  }
}
