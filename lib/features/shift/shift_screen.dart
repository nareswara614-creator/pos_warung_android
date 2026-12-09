import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';

class ShiftScreen extends StatefulWidget {
  final AppDatabase db;
  final String storeId;
  final String storeName;
  final String actorId;
  final String actorName;
  final Shift? activeShift;
  final ValueChanged<Shift?> onShiftChanged;

  const ShiftScreen({
    super.key,
    required this.db,
    required this.storeId,
    required this.storeName,
    required this.actorId,
    required this.actorName,
    required this.activeShift,
    required this.onShiftChanged,
  });

  @override
  State<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends State<ShiftScreen> {
  final _rupiah = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );
  final _openingCashCtrl = TextEditingController(text: '200000');
  final _actualCashCtrl = TextEditingController();
  int _previewVariance = 0;

  @override
  void initState() {
    super.initState();
    _actualCashCtrl.addListener(_recalculateVariance);
    _recalculateVariance();
  }

  @override
  void dispose() {
    _openingCashCtrl.dispose();
    _actualCashCtrl.dispose();
    super.dispose();
  }

  void _recalculateVariance() {
    final active = widget.activeShift;
    if (active == null) {
      setState(() => _previewVariance = 0);
      return;
    }
    final actual = int.tryParse(_actualCashCtrl.text.trim()) ?? 0;
    setState(() {
      _previewVariance = (actual - active.expectedCash).round();
    });
  }

  Future<void> _openShift() async {
    final opening = int.tryParse(_openingCashCtrl.text.trim()) ?? 0;
    final now = DateTime.now();
    final shiftId = 'SHF-${now.millisecondsSinceEpoch}';

    await widget.db.transaction(() async {
      await widget.db.into(widget.db.shifts).insert(
            ShiftsCompanion.insert(
              id: shiftId,
              storeId: widget.storeId,
              cashierId: widget.actorId,
              cashierName: widget.actorName,
              openingCash: opening,
              expectedCash: Value(opening),
              openedAt: now,
              updatedAt: now,
            ),
          );

      await widget.db.into(widget.db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: 'aud_${now.microsecondsSinceEpoch}',
              storeId: widget.storeId,
              actorId: widget.actorId,
              actorName: widget.actorName,
              actionType: 'OPEN_SHIFT',
              description: 'Buka shift $shiftId dengan modal laci ${_rupiah.format(opening)}',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final created = await (widget.db.select(widget.db.shifts)
          ..where((s) => s.id.equals(int.tryParse(shiftId) ?? 0))
        .getSingle();
    widget.onShiftChanged(created);
    setState(() {});
  }

  Future<void> _closeShift() async {
    final active = widget.activeShift;
    if (active == null) return;

    final actual = int.tryParse(_actualCashCtrl.text.trim()) ?? 0;
    final variance = actual - active.expectedCash;
    final now = DateTime.now();

    await widget.db.transaction(() async {
      await (widget.db.update(widget.db.shifts)
            ..where((s) => s.id.equals(active.id)))
          .write(
        ShiftsCompanion(
          actualCash: Value(actual),
          cashVariance: Value(variance),
          closedAt: Value(now),
          updatedAt: Value(now),
          isSynced: const Value(false),
        ),
      );

      await widget.db.into(widget.db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: 'aud_${now.microsecondsSinceEpoch}',
              storeId: widget.storeId,
              actorId: widget.actorId,
              actorName: widget.actorName,
              actionType: 'CLOSE_SHIFT',
              description:
                  'Tutup shift ${active.id} • Fisik: ${_rupiah.format(actual)} vs Sistem: ${_rupiah.format(active.expectedCash)} (Selisih: ${_rupiah.format(variance)})',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    _actualCashCtrl.clear();
    widget.onShiftChanged(null);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.activeShift;
    final historyQuery = widget.db.select(widget.db.shifts)
      ..where((s) => s.storeId.equals(widget.storeId))
      ..orderBy([(s) => OrderingTerm.desc(s.openedAt)]);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: active == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Buka Shift Baru • ${widget.storeName}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('Petugas: ${widget.actorName}'),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _openingCashCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Kas Awal Laci (Rp)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('MULAI SHIFT'),
                          onPressed: _openShift,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Shift Sedang Berjalan',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.teal,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('ID Shift: ${active.id}'),
                      Text('Kasir: ${active.cashierName}'),
                      Text('Modal Awal: ${_rupiah.format(active.openingCash)}'),
                      Text(
                        'Estimasi Uang Tunai Sistem: ${_rupiah.format(active.expectedCash)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _actualCashCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Hitung Uang Fisik Laci Saat Ini (Rp)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Selisih Fisik vs Sistem: ${_rupiah.format(_previewVariance)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _previewVariance == 0
                              ? Colors.teal
                              : Colors.redAccent,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.stop),
                          label: const Text('TUTUP SHIFT & REKONSILIASI LACI'),
                          onPressed: _closeShift,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Riwayat Shift Cabang',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        FutureBuilder<List<Shift>>(
          future: historyQuery.get(),
          builder: (context, snapshot) {
            final shifts = snapshot.data ?? [];
            if (shifts.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Belum ada riwayat shift di cabang ini.'),
              );
            }
            return Column(
              children: shifts.map((s) {
                final status = s.closedAt == null ? 'AKTIF' : 'DITUTUP';
                return Card(
                  child: ListTile(
                    title: Text('${s.cashierName} • $status'),
                    subtitle: Text(
                      'Sistem: ${_rupiah.format(s.expectedCash)}'
                      '${s.actualCash != null ? ' • Fisik: ${_rupiah.format(s.actualCash!)}' : ''}',
                    ),
                    trailing: Text(
                      'Selisih: ${_rupiah.format(s.cashVariance ?? 0)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: (s.cashVariance ?? 0) == 0
                            ? Colors.teal
                            : Colors.redAccent,
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}
