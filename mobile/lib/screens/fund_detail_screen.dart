import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/virtual_portfolio_store.dart';
import '../services/favorites_store.dart';
import '../services/inflation_util.dart';
import '../widgets/glass_ui.dart';
import 'ai_screen.dart';
import 'compare_screen.dart';

class FundDetailScreen extends StatefulWidget {
  final ApiClient api;
  final String fundCode;
  final String initialName;

  const FundDetailScreen({
    super.key,
    required this.api,
    required this.fundCode,
    required this.initialName,
  });

  @override
  State<FundDetailScreen> createState() => _FundDetailScreenState();
}

class _FundDetailScreenState extends State<FundDetailScreen> {
  int _days = 365;

  bool _showRealReturn = false;
  late Future<FundDetailData> _future;
  late Future<BefasimScoreData> _scoreFuture;
  bool _showAllMetrics = false;
  bool _isFav = false;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchFundHistory(widget.fundCode, days: 1825);
    _scoreFuture = widget.api.fetchFundScore(widget.fundCode);
    FavoritesStore.load().then((s) { if (mounted) setState(() => _isFav = s.contains(widget.fundCode.toUpperCase())); });
  }

  void _setRange(int days) {
    if (_days == days) return;
    setState(() => _days = days);
  }

  List<FundPricePoint> _sliceHistory(List<FundPricePoint> all, int days) {
    if (all.isEmpty) return all;
    final lastDate = DateTime.tryParse(all.last.priceDate);
    if (lastDate == null) return all;
    final cutoff = lastDate.subtract(Duration(days: days));
    final sliced = all.where((p) {
      final d = DateTime.tryParse(p.priceDate);
      return d != null && !d.isBefore(cutoff);
    }).toList();
    return sliced.length >= 2 ? sliced : all;
  }

  double? _calcPeriodReturn(List<FundPricePoint> pts) {
    if (pts.length < 2) return null;
    final first = pts.first.unitPrice;
    final last = pts.last.unitPrice;
    if (first <= 0) return null;
    return ((last - first) / first) * 100.0;
  }

  String _fmtPct(double? v) {
    if (v == null) return '—';
    return '${v >= 0 ? '+' : ''}%${v.toStringAsFixed(1)}';
  }

  String _fmtMoney(double? v) {
    if (v == null) return '—';
    if (v >= 1e9) return '₺${(v / 1e9).toStringAsFixed(2)} Mr';
    if (v >= 1e6) return '₺${(v / 1e6).toStringAsFixed(1)} Mn';
    return '₺${fmtDotInt(v.round())}';
  }

  String _fmtShortDate(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    const months = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
    final m = int.tryParse(parts[1]) ?? 1;
    final y = parts[0].length == 4 ? parts[0].substring(2) : parts[0];
    return '${parts[2]} ${months[(m - 1).clamp(0, 11)]} $y';
  }

  Color _riskColor(int r) {
    if (r <= 2) return BefasimColors.mint;
    if (r <= 4) return BefasimColors.amber;
    if (r == 5) return const Color(0xFFF97316);
    return BefasimColors.coral;
  }

  void _openAddToVirtualSheet(Fund f) {
    final amtCtrl = TextEditingController(text: '25000');
    String? err;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1A1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${f.code} — Sanal Sepete Ekle', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'Güncel fiyat: ${f.unitPrice != null ? '₺${f.unitPrice!.toStringAsFixed(6)}' : '—'}',
                style: const TextStyle(fontSize: 12, color: BefasimColors.mint),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Sanal Alım Tutarı (TL)'),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: const TextStyle(color: BefasimColors.coral, fontSize: 12)),
              ],
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () async {
                  final amt = double.tryParse(amtCtrl.text.replaceAll(',', '.')) ?? 0;
                  final msg = await VirtualPortfolioStore.buy(
                    code: f.code,
                    name: f.name,
                    unitPrice: f.unitPrice ?? 0,
                    amountTry: amt,
                  );
                  if (msg != null) {
                    setModalState(() => err = msg);
                    return;
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('${f.code} sanal portföyüne eklendi!'),
                        backgroundColor: BefasimColors.emerald,
                      ),
                    );
                  }
                },
                child: const Text('Sanal Alım Yap'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(widget.fundCode, style: const TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            IconButton(
              tooltip: 'Favorilere ekle/çıkar',
              icon: Icon(
                _isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                color: _isFav ? BefasimColors.amber : Colors.white70,
              ),
              onPressed: () async {
                final added = await FavoritesStore.toggle(widget.fundCode);
                if (mounted) setState(() => _isFav = added);
              },
            ),
            IconButton(
              tooltip: 'Başka fonla kıyasla',
              icon: const Icon(Icons.compare_arrows_rounded, color: BefasimColors.mint),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CompareScreen(api: widget.api, initialCodeA: widget.fundCode),
                  ),
                );
              },
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: FutureBuilder<FundDetailData>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator(color: BefasimColors.mint));
            }
            if (snap.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Detay alınamadı: ${snap.error}', textAlign: TextAlign.center, style: const TextStyle(color: BefasimColors.coral)),
                ),
              );
            }

            final data = snap.data!;
            final f = data.fund;
            final pts = _sliceHistory(data.history, _days);
            final nominalRet = _calcPeriodReturn(pts);
            final periodRet = _showRealReturn ? InflationUtil.toRealReturnPct(nominalRet, _days) : nominalRet;
            final isPositive = (periodRet ?? 0) >= 0;
            final lineColor = isPositive ? BefasimColors.mint : BefasimColors.coral;

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: BefasimColors.emerald.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: BefasimColors.mint.withOpacity(0.4)),
                      ),
                      child: Text(f.code, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: BefasimColors.mint)),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(f.category, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(f.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.3)),
                const SizedBox(height: 4),
                Text(f.companyName, style: const TextStyle(fontSize: 12, color: Colors.white54)),
                const SizedBox(height: 14),

                // Hero Liquid Glass Chart Card
                GlassCard(
                  glow: true,
                  radius: 26,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Güncel Birim Fiyat', style: TextStyle(fontSize: 11, color: Colors.white60)),
                              const SizedBox(height: 3),
                              Text(
                                f.unitPrice != null ? '₺${f.unitPrice!.toStringAsFixed(6)}' : '—',
                                style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (periodRet != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: lineColor.withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: lineColor.withOpacity(0.45)),
                                  ),
                                  child: Text(
                                    _fmtPct(periodRet),
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: lineColor),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => setState(() => _showRealReturn = !_showRealReturn),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: _showRealReturn ? BefasimColors.amber.withOpacity(0.18) : Colors.white.withOpacity(0.08),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: _showRealReturn ? BefasimColors.amber.withOpacity(0.5) : Colors.white12),
                                  ),
                                  child: Text(
                                    _showRealReturn ? 'Reel (TÜFE)' : 'Nominal',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: _showRealReturn ? BefasimColors.amber : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (pts.length < 2)
                        const SizedBox(
                          height: 170,
                          child: Center(
                            child: Text(
                              'Bu zaman aralığı için yeterli geçmiş veri yok.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54, fontSize: 12),
                            ),
                          ),
                        )
                      else ...[
                        SizedBox(
                          height: 205,
                          child: LineChart(
                            duration: const Duration(milliseconds: 120),
                            LineChartData(
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                getDrawingHorizontalLine: (_) => const FlLine(color: Color(0x10FFFFFF), strokeWidth: 1),
                              ),
                              titlesData: const FlTitlesData(
                                topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              ),
                              borderData: FlBorderData(show: false),
                              lineTouchData: LineTouchData(
                                handleBuiltInTouches: true,
                                getTouchedSpotIndicator: (barData, spotIndexes) {
                                  return spotIndexes.map((idx) {
                                    return TouchedSpotIndicatorData(
                                      FlLine(color: lineColor.withOpacity(0.55), strokeWidth: 1.2, dashArray: [4, 4]),
                                      FlDotData(
                                        show: true,
                                        getDotPainter: (spot, pct, bar, index) => FlDotCirclePainter(
                                          radius: 5,
                                          color: lineColor,
                                          strokeWidth: 2,
                                          strokeColor: Colors.white,
                                        ),
                                      ),
                                    );
                                  }).toList();
                                },
                                touchTooltipData: LineTouchTooltipData(
                                  getTooltipColor: (_) => const Color(0xE6101B1F),
                                  tooltipRoundedRadius: 12,
                                  getTooltipItems: (spots) => spots.map((s) {
                                    final idx = s.x.round().clamp(0, pts.length - 1);
                                    final pt = pts[idx];
                                    return LineTooltipItem(
                                      '₺${pt.unitPrice.toStringAsFixed(6)}\n${_fmtShortDate(pt.priceDate)}',
                                      const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                    );
                                  }).toList(),
                                ),
                              ),
                              lineBarsData: [
                                LineChartBarData(
                                  isCurved: true,
                                  curveSmoothness: 0.25,
                                  color: lineColor,
                                  barWidth: 2.6,
                                  isStrokeCapRound: true,
                                  dotData: const FlDotData(show: false),
                                  belowBarData: BarAreaData(
                                    show: true,
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [lineColor.withOpacity(0.32), lineColor.withOpacity(0.0)],
                                    ),
                                  ),
                                  spots: [
                                    for (var i = 0; i < pts.length; i++) FlSpot(i.toDouble(), pts[i].unitPrice),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_fmtShortDate(pts.first.priceDate), style: const TextStyle(fontSize: 10, color: Colors.white38)),
                            Text(_fmtShortDate(pts.last.priceDate), style: const TextStyle(fontSize: 10, color: Colors.white38)),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _rangeChip('1A', 30),
                          _rangeChip('3A', 90),
                          _rangeChip('6A', 180),
                          _rangeChip('1Y', 365),
                          _rangeChip('3Y', 1095),
                          _rangeChip('5Y', 1825),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Bento return tiles
                Row(
                  children: [
                    _retBox('30G', f.ret30dPct),
                    const SizedBox(width: 6),
                    _retBox('90G', f.ret90dPct),
                    const SizedBox(width: 6),
                    _retBox('1Y', f.ret365dPct),
                    const SizedBox(width: 6),
                    _retBox('5Y', f.ret5yPct),
                  ],
                ),
                const SizedBox(height: 12),

                // 12-Metric Befasım Puanı Card
                FutureBuilder<BefasimScoreData>(
                  future: _scoreFuture,
                  builder: (context, scoreSnap) {
                    if (scoreSnap.connectionState == ConnectionState.waiting) {
                      return const GlassCard(
                        padding: EdgeInsets.all(16),
                        child: Row(
                          children: [
                            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: BefasimColors.mint)),
                            SizedBox(width: 12),
                            Text('12 metrikli Befasım Puanı hesaplanıyor...', style: TextStyle(fontSize: 12, color: Colors.white60)),
                          ],
                        ),
                      );
                    }
                    if (!scoreSnap.hasData) {
                      return const SizedBox.shrink();
                    }
                    final sc = scoreSnap.data!;
                    final scColor = sc.totalScore >= 75
                        ? BefasimColors.mint
                        : sc.totalScore >= 55
                            ? BefasimColors.teal
                            : sc.totalScore >= 38
                                ? BefasimColors.amber
                                : BefasimColors.coral;
                    return GlassCard(
                      glow: sc.totalScore >= 55,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Befasım Puanı (12 Metrik)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                                  SizedBox(height: 2),
                                  Text('Yatırım tavsiyesi değildir · veri analizi', style: TextStyle(fontSize: 10, color: Colors.white38)),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: scColor.withOpacity(0.18),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: scColor.withOpacity(0.45)),
                                ),
                                child: Text(sc.grade, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: scColor)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('${sc.totalScore.toStringAsFixed(1)}', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: scColor)),
                              const Padding(
                                padding: EdgeInsets.only(bottom: 5, left: 4),
                                child: Text('/ 100', style: TextStyle(fontSize: 14, color: Colors.white54, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: (sc.totalScore / 100.0).clamp(0.0, 1.0),
                              minHeight: 8,
                              backgroundColor: Colors.white12,
                              valueColor: AlwaysStoppedAnimation<Color>(scColor),
                            ),
                          ),
                          const SizedBox(height: 10),
                          GestureDetector(
                            onTap: () => setState(() => _showAllMetrics = !_showAllMetrics),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _showAllMetrics ? '12 metriği gizle' : '12 metrik detayını gör',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: BefasimColors.mint),
                                ),
                                Icon(_showAllMetrics ? Icons.expand_less : Icons.expand_more, size: 18, color: BefasimColors.mint),
                              ],
                            ),
                          ),
                          if (_showAllMetrics) ...[
                            const SizedBox(height: 10),
                            ...sc.metrics.map((m) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(m.name, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                                          Text(
                                            '${m.value}  ·  ${m.score.toStringAsFixed(1)}/${m.maxScore}',
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: m.maxScore > 0 ? (m.score / m.maxScore).clamp(0.0, 1.0) : 0,
                                          minHeight: 4,
                                          backgroundColor: Colors.white10,
                                          valueColor: AlwaysStoppedAnimation<Color>(scColor),
                                        ),
                                      ),
                                    ],
                                  ),
                                )),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),

                // Risk Bar inside Glass Card
                GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Risk Derecesi (Volatilite Bazlı)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                          Text(
                            f.riskValue > 0 ? '${f.riskValue} / 7' : 'Hesaplanıyor',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: f.riskValue > 0 ? _riskColor(f.riskValue) : Colors.white54,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: List.generate(7, (i) {
                          final level = i + 1;
                          final active = f.riskValue >= level;
                          return Expanded(
                            child: Container(
                              height: 9,
                              margin: EdgeInsets.only(right: i < 6 ? 4 : 0),
                              decoration: BoxDecoration(
                                color: active ? _riskColor(level) : Colors.white12,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 6),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('1 · Düşük', style: TextStyle(fontSize: 10, color: Colors.white38)),
                          Text('4 · Orta', style: TextStyle(fontSize: 10, color: Colors.white38)),
                          Text('7 · Yüksek', style: TextStyle(fontSize: 10, color: Colors.white38)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Details Glass Card (dot-formatted investor count)
                GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _infoRow('Yatırımcı Sayısı', fmtDotInt(f.investorCount)),
                      _infoRow('Fon Büyüklüğü', _fmtMoney(f.totalValue)),
                      _infoRow('Satış / Alış Valörü', 'T+${f.sellValorDays} / T+${f.buyValorDays}'),
                      _infoRow(
                        'Kategori Sıralaması',
                        f.categoryRankPct != null ? 'İlk %${f.categoryRankPct!.toStringAsFixed(1)}' : '—',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    GlassPillButton(
                      label: 'Sanal Sepete Ekle',
                      icon: Icons.add_chart_rounded,
                      primary: true,
                      onPressed: () => _openAddToVirtualSheet(f),
                    ),
                    const SizedBox(width: 10),
                    GlassPillButton(
                      label: "Befasım AI'a Sor",
                      icon: Icons.auto_awesome_rounded,
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AiScreen(
                              api: widget.api,
                              asPage: true,
                              initialFundCode: f.code,
                              autoPrompt:
                                  '${f.code} (${f.name}) fonunun 12 metrikli Befasım Puanını, güçlü ve zayıf yönlerini ve risk-getiri dengesini objektif analiz et.',
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _retBox(String label, double? val) {
    final c = val == null
        ? Colors.white54
        : val >= 0
            ? BefasimColors.mint
            : BefasimColors.coral;
    return Expanded(
      child: GlassCard(
        radius: 16,
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        child: Column(
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54)),
            const SizedBox(height: 3),
            Text(_fmtPct(val), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c)),
          ],
        ),
      ),
    );
  }

  Widget _rangeChip(String label, int days) {
    final active = _days == days;
    return GestureDetector(
      onTap: () => _setRange(days),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? BefasimColors.emerald.withOpacity(0.28) : Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? BefasimColors.mint.withOpacity(0.7) : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? BefasimColors.mint : Colors.white60,
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: Colors.white60)),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
