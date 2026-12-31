import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../widgets/glass_ui.dart';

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
  bool _loading = false;

  Future<void> _run() async {
    setState(() {
      _error = null;
      _loading = true;
    });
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
    } finally {
      if (mounted) setState(() => _loading = false);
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
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
      children: [
        GlassCard(
          glow: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Valör & 12-Hak Simülatörü', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Fon geçişi öncesi valör boşluğunu ve kalan yıllık hak etkisini gör.', style: TextStyle(fontSize: 12, color: Colors.white60)),
              const SizedBox(height: 16),
              TextField(
                controller: _fromCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Çıkılacak Fon Kodu'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _toCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Geçilecek BEFAS Fon Kodu'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Aktarılacak Tutar (TL)'),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Kalan Yıllık Hak', style: TextStyle(fontSize: 13, color: Colors.white70)),
                  Text('$_remainingRights / 12', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: BefasimColors.mint,
                  thumbColor: BefasimColors.mint,
                  inactiveTrackColor: Colors.white12,
                ),
                child: Slider(
                  value: _remainingRights.toDouble(),
                  min: 0,
                  max: 12,
                  divisions: 12,
                  onChanged: (v) => setState(() => _remainingRights = v.round()),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  GlassPillButton(
                    label: _loading ? 'Hesaplanıyor...' : 'Valör & Maliyet Hesapla',
                    icon: Icons.compare_arrows_rounded,
                    primary: true,
                    onPressed: _run,
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: BefasimColors.coral, fontSize: 12)),
              ],
            ],
          ),
        ),
        if (_sim != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Valör Boşluğu', style: TextStyle(fontSize: 11, color: Colors.white60)),
                      const SizedBox(height: 6),
                      Text('${_sim!.valorGapDays} İş Günü', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: BefasimColors.amber)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Nakitte Kalma Riski', style: TextStyle(fontSize: 11, color: Colors.white60)),
                      const SizedBox(height: 6),
                      Text('-₺${fmtDotInt(_sim!.estimatedCashCostTry.round())}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: BefasimColors.coral)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('1Y Getiri Farkı', style: TextStyle(fontSize: 11, color: Colors.white60)),
                      const SizedBox(height: 6),
                      Text(
                        '${_sim!.retDiff1yPct >= 0 ? '+' : ''}%${_sim!.retDiff1yPct.toStringAsFixed(1)}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: _sim!.retDiff1yPct >= 0 ? BefasimColors.mint : BefasimColors.coral,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Kalan Hak', style: TextStyle(fontSize: 11, color: Colors.white60)),
                      const SizedBox(height: 6),
                      Text('${_sim!.remainingRightsAfter} / 12', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
