import 'package:flutter/material.dart';
import '../../db/app_database.dart';

class CrmScreen extends StatelessWidget {
  final AppDatabase db;
  final UserRole viewerRole;
  final String? storeId;
  final String? storeName;

  const CrmScreen({
    super.key,
    required this.db,
    required this.viewerRole,
    this.storeId,
    this.storeName,
  });

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Text('Pelanggan & Catatan Hutang'),
      ),
    );
  }
}
