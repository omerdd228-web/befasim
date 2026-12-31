import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../widgets/glass_ui.dart';

class _ExitScenario {
  final String title;
  final String subtitle;
  final double vestRate;
  final double stopajRate;
  final bool isCurrent;

  const _ExitScenario({
    required this.title,
    required this.subtitle,
    required this.vestRate,
    required this.stopajRate,
    this.isCurrent = false,
  });
}

class ExitCompareScreen extends StatelessWidget {
  final double ownBalance;
  final double ownPrincipal;
  final double stateContrib;
  final int yearsInSystem;
  final int currentAge;
  final bool age56;

  const ExitCompareScreen({
    super.key,
    required this.ownBalance,
    required this.ownPrincipal,
    required this.stateContrib,
    required this.yearsInSystem,
    required this.currentAge,
    required this.age56,
  });

  String _fmtTL(double v) => '₺${fmtDotInt(v.round())}';

  double _currentVest() {
    if (yearsInSystem >= 10 && age56) return 1.0;
    if (yearsInSystem >= 10) return 0.60;
    if (yearsInSystem >= 6) return 0.35;
    if (yearsInSystem >= 3) return 0.15;
    return 0.0;
  }

  double _currentStopaj() {
    if (yearsInSystem >= 10 && age56) return 0.05;
    if (yearsInSystem >= 10) return 0.10;
    return 0.15;
  }

  double _netPayout(double vest, double stopaj) {
    final vestedState = stateContrib * vest;
    final gain = math.max(0.0, ownBalance - ownPrincipal);
    final tax = gain * stopaj;
    return ownBalance + vestedState - tax;
  }

  @override
  Widget build(BuildContext context) {
    final hasData = ownBalance > 0 || stateContrib > 0;
    final curVest = _currentVest();
    final curStopaj = _currentStopaj();
    final curNet = _netPayout(curVest, curStopaj);

    final scenarios = <_ExitScenario>[
      _ExitScenario(
        title: 'Bugün Çıkış',
        subtitle: '$yearsInSystem yıl · Hak ediş %${(curVest * 100).round()} · Stopaj %${(curStopaj * 100).round()}',
        vestRate: curVest,
        stopajRate: curStopaj,
        isCurrent: true,
      ),
      const _ExitScenario(
        title: '3. Yıl Sonrası',
        subtitle: 'Hak ediş %15 · Stopaj %15',
        vestRate: 0.15,
        stopajRate: 0.15,
      ),
      const _ExitScenario(
        title: '6. Yıl Sonrası',
        subtitle: 'Hak ediş %35 · Stopaj %15',
        vestRate: 0.35,
        stopajRate: 0.15,
      ),
      const _ExitScenario(
        title: '10. Yıl (56 Yaş Altı)',
        subtitle: 'Hak ediş %60 · Stopaj %10',
        vestRate: 0.60,
        stopajRate: 0.10,
      ),
      const _ExitScenario(
        title: '10+ Yıl ve 56 Yaş',
        subtitle: 'Hak ediş %100 · Stopaj %5',
        vestRate: 1.00,
        stopajRate: 0.05,
      ),
    ];

    final gain = math.max(0.0, ownBalance - ownPrincipal);

    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Çıkış & Hak Ediş Karşılaştırması', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            GlassCard(
              glow: true,
              radius: 22,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Mevcut Baz Tutarların', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _statBox('Kendi Birikimin', _fmtTL(ownBalance))),
                      const SizedBox(width: 8),
                      Expanded(child: _statBox('Devlet Katkısı', _fmtTL(stateContrib))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tahmini yatırım kazancı (stopaj matrahı): ${_fmtTL(gain)}',
                    style: const TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (!hasData)
              const GlassCard(
                radius: 20,
                padding: EdgeInsets.all(20),
                child: Text(
                  "Karşılaştırmayı görebilmek için önce Ana Sayfa'daki Katkı Payı Ekle bölümünden mevcut tutarlarını gir.",
                  style: TextStyle(fontSize: 12.5, color: Colors.white70, height: 1.4),
                  textAlign: TextAlign.center,
                ),
              )
            else
              ...scenarios.map((s) {
                final vested = stateContrib * s.vestRate;
                final tax = gain * s.stopajRate;
                final net = _netPayout(s.vestRate, s.stopajRate);
                final diff = net - curNet;
                final accent = s.isCurrent ? BefasimColors.amber : (diff > 0 ? BefasimColors.mint : Colors.white54);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassCard(
                    radius: 18,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 2),
                                  Text(s.subtitle, style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
                                ],
                              ),
                            ),
                            if (!s.isCurrent)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent.withOpacity(0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  diff >= 0 ? '+${_fmtTL(diff)}' : _fmtTL(diff),
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent),
                                ),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: BefasimColors.amber.withOpacity(0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text('MEVCUT', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: BefasimColors.amber)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Hak edilen devlet katkısı: ${_fmtTL(vested)}', style: const TextStyle(fontSize: 11, color: Colors.white70)),
                            Text('Stopaj: -${_fmtTL(tax)}', style: const TextStyle(fontSize: 11, color: BefasimColors.coral)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Tahmini Net Çıkış', style: TextStyle(fontSize: 12, color: Colors.white60)),
                            Text(_fmtTL(net), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: BefasimColors.amber.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: BefasimColors.amber.withOpacity(0.24)),
              ),
              child: const Text(
                'Bu tablo gelecekteki getiri tahmini yapmaz; yalnızca bugünkü tutarlarının farklı hak ediş ve stopaj kademelerindeki matematiksel karşılığını gösterir. Yatırım tavsiyesi değildir.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10, color: BefasimColors.amber, height: 1.35, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.white54)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
