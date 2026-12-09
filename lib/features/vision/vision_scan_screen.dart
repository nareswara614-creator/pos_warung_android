import 'package:flutter/material.dart';
import '../../db/app_database.dart';
import 'ai_vision_service.dart';

class VisionScanScreen extends StatelessWidget {
  final AppDatabase? db;
  final AiVisionService? visionService;
  final String? storeId;

  const VisionScanScreen({
    super.key,
    this.db,
    this.visionService,
    this.storeId,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan Label / Barang')),
      body: const Center(
        child: Text('Fitur pemindaian kamera siap dihubungkan.'),
      ),
    );
  }
}
