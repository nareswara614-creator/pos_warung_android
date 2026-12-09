import 'package:flutter/material.dart';
import '../../db/app_database.dart';

class ReportsScreen extends StatelessWidget {
  final AppDatabase db;
  final UserRole viewerRole;
  final int? storeId;

  const ReportsScreen({
    super.key,
    required this.db,
    required this.viewerRole,
    this.storeId,
  });

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Text('Laporan Penjualan & Kas'),
      ),
    );
  }
}
