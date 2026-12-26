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
  int _days = 90;
  late Future<FundDetailData> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchFundHistory(widget.fundCode, days: _days);
  }

  void _setRange(int days) {
    setState(() {
      _days = days;
      _future = widget.api.fetchFundHistory(widget.fundCode, days: _days);
    });
  }

  String _fmtPct(double? v) {
    if (v == null) return '—';
    return '${v >= 0 ? '+' : ''}%${v.toStringAsFixed(2)}';
  }

  String _fmtMoney(double? v) {
    if (v == null) return '—';
    if (v >= 1e9) return '₺${(v / 1e9).toStringAsFixed(2)} Mr';
    if (v >= 1e6) return '₺${(v / 1e6).toStringAsFixed(1)} Mn';
    return '₺${v.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.fundCode, style: const TextStyle(fontWeight: FontWeight.w800))),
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
          final pts = data.history;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x2210B981),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(f.code, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF34D399))),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
              Text(f.companyName, style: const TextStyle(fontSize: 13, color: Colors.white54)),
              const SizedBox(height: 16),

              // Unit price & returns card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Güncel Birim Fiyat', style: TextStyle(fontSize: 12, color: Colors.white54)),
                      const SizedBox(height: 4),
                      Text(
                        f.unitPrice != null ? '₺${f.unitPrice!.toStringAsFixed(6)}' : '—',
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _retBox('30G', f.ret30dPct),
                          const SizedBox(width: 8),
                          _retBox('90G', f.ret90dPct),
                          const SizedBox(width: 8),
                          _retBox('1Y', f.ret365dPct),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Interactive price chart card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Fiyat Grafiği', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                          Wrap(
                            spacing: 6,
                            children: [
                              _rangeChip('1A', 30),
                              _rangeChip('3A', 90),
                              _rangeChip('1Y', 365),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (pts.length < 2)
                        const SizedBox(
                          height: 160,
                          child: Center(
                            child: Text(
                              'Grafik için en az 2 günlük fiyat verisi gerekiyor.\nGünlük senkronizasyon çalıştıkça grafik otomatik dolacaktır.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.5),
                            ),
                          ),
                        )
                      else
                        SizedBox(
                          height: 190,
                          child: LineChart(
                            LineChartData(
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                getDrawingHorizontalLine: (_) => const FlLine(color: Color(0x14FFFFFF), strokeWidth: 1),
                              ),
                              titlesData: const FlTitlesData(
                                topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                                leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 52)),
                              ),
                              borderData: FlBorderData(show: false),
                              lineBarsData: [
                                LineChartBarData(
                                  isCurved: true,
                                  color: const Color(0xFF10B981),
                                  barWidth: 2.8,
                                  dotData: const FlDotData(show: false),
                                  belowBarData: BarAreaData(show: true, color: const Color(0x2210B981)),
                                  spots: [
                                    for (var i = 0; i < pts.length; i++) FlSpot(i.toDouble(), pts[i].unitPrice),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Fund details grid
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _infoRow('Yatırımcı Sayısı', f.investorCount != null ? '${f.investorCount}' : '—'),
                      _infoRow('Fon Büyüklüğü', _fmtMoney(f.totalValue)),
                      _infoRow('Risk Değeri', f.riskValue > 0 ? '${f.riskValue} / 7' : '—'),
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
            : Colors.redAccent;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x1FFFFFFF)),
        ),
        child: Column(
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54)),
            const SizedBox(height: 3),
            Text(_fmtPct(val), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c)),
          ],
        ),
      ),
    );
  }

  Widget _rangeChip(String label, int days) {
    final active = _days == days;
    return GestureDetector(
      onTap: () => _setRange(days),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF10B981) : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(8),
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
