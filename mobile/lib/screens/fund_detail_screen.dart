import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';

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
  late Future<FundDetailData> _future;

  @override
  void initState() {
    super.initState();
    // Tüm geçmiş veriyi bir kez çek (5Y); sekme geçişleri ağa gitmeden 0 ms'de yapılır.
    _future = widget.api.fetchFundHistory(widget.fundCode, days: 1825);
  }

  void _setRange(int days) {
    if (_days == days) return;
    setState(() {
      _days = days;
    });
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

  String _fmtInt(int? v) {
    if (v == null) return '—';
    final s = v.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buf.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buf.write('.');
      }
    }
    return v < 0 ? '-${buf.toString()}' : buf.toString();
  }

  String _fmtMoney(double? v) {
    if (v == null) return '—';
    if (v >= 1e9) return '₺${(v / 1e9).toStringAsFixed(2)} Mr';
    if (v >= 1e6) return '₺${(v / 1e6).toStringAsFixed(1)} Mn';
    return '₺${_fmtInt(v.round())}';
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
    if (r <= 2) return const Color(0xFF10B981);
    if (r <= 4) return const Color(0xFFF59E0B);
    if (r == 5) return const Color(0xFFF97316);
    return const Color(0xFFF43F5E);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.fundCode, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: FutureBuilder<FundDetailData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Detay alınamadı: ${snap.error}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
              ),
            );
          }

          final data = snap.data!;
          final f = data.fund;
          final pts = _sliceHistory(data.history, _days);
          final periodRet = _calcPeriodReturn(pts);
          final isPositive = (periodRet ?? 0) >= 0;
          final lineColor = isPositive ? const Color(0xFF10B981) : const Color(0xFFF43F5E);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              // Badges & Full Name
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x2210B981),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(f.code, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF34D399))),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(f.category, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(f.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.3)),
              const SizedBox(height: 4),
              Text(f.companyName, style: const TextStyle(fontSize: 12, color: Colors.white54)),
              const SizedBox(height: 16),

              // Modern Price + Instant Interactive Chart Card
              Card(
                child: Padding(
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
                              const Text('Güncel Birim Fiyat', style: TextStyle(fontSize: 11, color: Colors.white54)),
                              const SizedBox(height: 3),
                              Text(
                                f.unitPrice != null ? '₺${f.unitPrice!.toStringAsFixed(6)}' : '—',
                                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                          if (periodRet != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: lineColor.withOpacity(0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _fmtPct(periodRet),
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: lineColor),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (pts.length < 2)
                        const SizedBox(
                          height: 170,
                          child: Center(
                            child: Text(
                              'Bu zaman aralığı için yeterli geçmiş veri yok.\nGitHub Actions → Backfill üzerinden 370 (1Y) veya 1830 (5Y) gün çalıştırabilirsiniz.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.5),
                            ),
                          ),
                        )
                      else ...[
                        SizedBox(
                          height: 200,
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
                                      FlLine(color: lineColor.withOpacity(0.5), strokeWidth: 1.2, dashArray: [4, 4]),
                                      FlDotData(
                                        show: true,
                                        getDotPainter: (spot, pct, bar, index) => FlDotCirclePainter(
                                          radius: 4.5,
                                          color: lineColor,
                                          strokeWidth: 2,
                                          strokeColor: Colors.white,
                                        ),
                                      ),
                                    );
                                  }).toList();
                                },
                                touchTooltipData: LineTouchTooltipData(
                                  getTooltipColor: (_) => const Color(0xFF1E293B),
                                  tooltipRoundedRadius: 10,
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
                                  barWidth: 2.5,
                                  isStrokeCapRound: true,
                                  dotData: const FlDotData(show: false),
                                  belowBarData: BarAreaData(
                                    show: true,
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [lineColor.withOpacity(0.28), lineColor.withOpacity(0.0)],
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
                      // Timeframe pills (instant local switch)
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
              ),
              const SizedBox(height: 12),

              // Return pills (30G / 90G / 1Y / 5Y)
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

              // Visual Risk Bar (1-7)
              Card(
                child: Padding(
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
                                color: active ? _riskColor(level) : const Color(0xFF1E293B),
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
              ),
              const SizedBox(height: 12),

              // Fund details
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _infoRow('Yatırımcı Sayısı', _fmtInt(f.investorCount)),
                      _infoRow('Fon Büyüklüğü', _fmtMoney(f.totalValue)),
                      _infoRow('Satış / Alış Valörü', 'T+${f.sellValorDays} / T+${f.buyValorDays}'),
                      _infoRow(
                        'Kategori Sıralaması',
                        f.categoryRankPct != null ? 'İlk %${f.categoryRankPct!.toStringAsFixed(1)}' : '—',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _retBox(String label, double? val) {
    final c = val == null
        ? Colors.white54
        : val >= 0
            ? const Color(0xFF34D399)
            : const Color(0xFFF43F5E);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF111C33),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x1FFFFFFF)),
        ),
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
          color: active ? const Color(0xFF10B981) : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? const Color(0xFF022C22) : Colors.white60,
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
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
