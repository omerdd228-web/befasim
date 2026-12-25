import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';

class SimulatorScreen extends StatefulWidget {
  final ApiClient api;
  const SimulatorScreen({super.key, required this.api});

  @override
  State<SimulatorScreen> createState() => _SimulatorScreenState();
}

class _SimulatorScreenState extends State<SimulatorScreen> {
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  int _remainingRights = 12;
  SwitchSimulation? _sim;
  String? _error;

  Future<void> _run() async {
    setState(() => _error = null);
    try {
      final res = await widget.api.simulateSwitch(
        fromCode: _fromCtrl.text.trim(),
        toCode: _toCtrl.text.trim(),
        amountTry: double.tryParse(_amountCtrl.text.replaceAll(',', '.')) ?? 0,
        remainingRights: _remainingRights,
      );
      setState(() => _sim = res);
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Valör & 12-Hak Simülatörü', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        TextField(
          controller: _fromCtrl,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Çıkılacak Fon Kodu', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _toCtrl,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Geçilecek BEFAS Fon Kodu', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amountCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Aktarılacak Tutar (TL)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        Text('Kalan Yıllık Hak: $_remainingRights / 12'),
        Slider(
          value: _remainingRights.toDouble(),
          min: 0,
          max: 12,
          divisions: 12,
          onChanged: (v) => setState(() => _remainingRights = v.round()),
        ),
        ElevatedButton.icon(
          onPressed: _run,
          icon: const Icon(Icons.compare_arrows),
          label: const Text('Valör ve Maliyet Hesapla'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        ],
        if (_sim != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Valör Boşluğu: ${_sim!.valorGapDays} iş günü'),
                  Text('Tahmini Nakitte Kalma Riski: -₺${_sim!.estimatedCashCostTry.toStringAsFixed(2)}'),
                  Text('1Y Getiri Farkı: %${_sim!.retDiff1yPct.toStringAsFixed(2)}'),
                  Text('İşlem Sonrası Kalan Hak: ${_sim!.remainingRightsAfter} / 12'),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
