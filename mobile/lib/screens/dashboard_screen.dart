import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';

class DashboardScreen extends StatefulWidget {
  final ApiClient api;
  const DashboardScreen({super.key, required this.api});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _balanceCtrl = TextEditingController();
  final _principalCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  double _years = 0;
  bool _age56 = false;
  ExitCalcResult? _result;
  String? _error;

  Future<void> _calculate() async {
    setState(() => _error = null);
    try {
      final res = await widget.api.calcExit(
        ownBalance: double.tryParse(_balanceCtrl.text.replaceAll(',', '.')) ?? 0,
        ownPrincipal: double.tryParse(_principalCtrl.text.replaceAll(',', '.')) ?? 0,
        stateContrib: double.tryParse(_stateCtrl.text.replaceAll(',', '.')) ?? 0,
        years: _years.round(),
        age56: _age56,
      );
      setState(() => _result = res);
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _balanceCtrl.dispose();
    _principalCtrl.dispose();
    _stateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Devlet Katkısı & Çıkış Hesabı (2026)',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        const Text(
          'Kendi sözleşme tutarlarınızı girerek canlı API üzerinden hak ediş ve stopaj kesintisini hesaplayın.',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _balanceCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Mevcut Kendi Birikiminiz (TL)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _principalCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Yatırılan Ana Para (TL)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _stateCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Devlet Katkısı Bakiyesi (TL)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        Text('Sistemde Geçen Süre: ${_years.round()} yıl'),
        Slider(
          value: _years,
          min: 0,
          max: 25,
          divisions: 25,
          onChanged: (v) => setState(() => _years = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('56 yaşını doldurdum'),
          value: _age56,
          onChanged: (v) => setState(() => _age56 = v),
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: _calculate,
          icon: const Icon(Icons.calculate),
          label: const Text('Hesapla'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        ],
        if (_result != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hak Edilen Devlet Katkısı (%${_result!.vestRatePct}): ₺${_result!.vestedStateContribTry.toStringAsFixed(2)}'),
                  const SizedBox(height: 6),
                  Text('Stopaj Kesintisi (%${_result!.stopajRatePct}): -₺${_result!.stopajTaxTry.toStringAsFixed(2)}'),
                  const Divider(height: 20),
                  Text(
                    'Net Ele Geçen: ₺${_result!.netPayoutTry.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF34D399)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
