import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../widgets/glass_ui.dart';

class DashboardScreen extends StatefulWidget {
  final ApiClient api;
  final VoidCallback? onOpenSimulator;

  const DashboardScreen({super.key, required this.api, this.onOpenSimulator});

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
  bool _loading = false;

  Future<void> _calculate() async {
    setState(() {
      _error = null;
      _loading = true;
    });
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
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _balanceCtrl.dispose();
    _principalCtrl.dispose();
    _stateCtrl.dispose();
    super.dispose();
  }

  String _fmtTL(double v) => '₺${fmtDotInt(v.round())}';

  @override
  Widget build(BuildContext context) {
    final own = double.tryParse(_balanceCtrl.text.replaceAll(',', '.')) ?? 0;
    final stateB = double.tryParse(_stateCtrl.text.replaceAll(',', '.')) ?? 0;
    final displayTotal = _result != null ? _result!.netPayoutTry : (own + stateB);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
      children: [
        // Hero Glass Card (exact #5 vibe)
        GlassCard(
          glow: true,
          radius: 26,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '₺  TOPLAM BİRİKİM',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: Colors.white70),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: BefasimColors.emerald.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: BefasimColors.mint.withOpacity(0.35)),
                    ),
                    child: const Text(
                      '+%20 Katkı',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: BefasimColors.mint),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _fmtTL(displayTotal),
                style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: Colors.white),
              ),
              const SizedBox(height: 4),
              Text(
                _result != null
                    ? 'Stopaj (%${_result!.stopajRatePct}) ve hak ediş (%${_result!.vestRatePct}) sonrası net tutar'
                    : 'Aşağıdan sözleşme tutarlarını girip net çıkışını hesapla',
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  GlassPillButton(
                    label: _loading ? 'Hesaplanıyor...' : 'Hesapla',
                    icon: Icons.calculate_rounded,
                    primary: true,
                    onPressed: _calculate,
                  ),
                  const SizedBox(width: 10),
                  GlassPillButton(
                    label: 'Fon Değiştir',
                    icon: Icons.swap_horiz_rounded,
                    onPressed: () => widget.onOpenSimulator?.call(),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2x2 Bento Grid
        Row(
          children: [
            Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Devlet Katkısı', style: TextStyle(fontSize: 11, color: Colors.white60)),
                    const SizedBox(height: 6),
                    Text(
                      _result != null ? _fmtTL(_result!.vestedStateContribTry) : _fmtTL(stateB),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _result != null ? _result!.vestRatePct / 100.0 : 0,
                        minHeight: 6,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation<Color>(BefasimColors.mint),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _result != null ? 'Hak Ediş: %${_result!.vestRatePct}' : 'Hak Ediş: —',
                      style: const TextStyle(fontSize: 11, color: BefasimColors.mint, fontWeight: FontWeight.w600),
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
                    const Text('Stopaj Kesintisi', style: TextStyle(fontSize: 11, color: Colors.white60)),
                    const SizedBox(height: 6),
                    Text(
                      _result != null ? '-${_fmtTL(_result!.stopajTaxTry)}' : '—',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: BefasimColors.amber),
                    ),
                    const SizedBox(height: 11),
                    Text(
                      _result != null ? 'Oran: %${_result!.stopajRatePct}' : 'Süreye göre %5–%15',
                      style: const TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _age56 ? '56 yaş tamamlandı' : '${_years.round()} yıl sistemde',
                      style: const TextStyle(fontSize: 11, color: Colors.white38),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Inputs inside sleek Glass Card
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Sözleşme Bilgileri (2026 Mevzuatı)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(
                controller: _balanceCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Mevcut Kendi Birikiminiz (TL)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _principalCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Yatırılan Ana Para (TL)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _stateCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Devlet Katkısı Bakiyesi (TL)'),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Sistemde Geçen Süre', style: TextStyle(fontSize: 13, color: Colors.white70)),
                  Text('${_years.round()} Yıl', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: BefasimColors.mint,
                  thumbColor: BefasimColors.mint,
                  inactiveTrackColor: Colors.white12,
                ),
                child: Slider(
                  value: _years,
                  min: 0,
                  max: 25,
                  divisions: 25,
                  onChanged: (v) => setState(() => _years = v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: BefasimColors.mint,
                title: const Text('56 yaşını doldurdum', style: TextStyle(fontSize: 13)),
                value: _age56,
                onChanged: (v) => setState(() => _age56 = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(_error!, style: const TextStyle(color: BefasimColors.coral, fontSize: 12)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
