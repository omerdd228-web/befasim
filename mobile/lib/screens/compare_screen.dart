import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/inflation_util.dart';
import '../widgets/glass_ui.dart';
import 'ai_screen.dart';

class CompareScreen extends StatefulWidget {
  final ApiClient api;
  final String? initialCodeA;

  const CompareScreen({super.key, required this.api, this.initialCodeA});

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  List<Fund> _allFunds = [];
  String? _codeA;
  String? _codeB;
  int _days = 365;
  bool _showReal = false;

  FundDetailData? _detA;
  FundDetailData? _detB;
  BefasimScoreData? _scA;
  BefasimScoreData? _scB;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeA = widget.initialCodeA;
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final cached = await widget.api.getCachedFunds();
    List<Fund> funds = cached;
    if (funds.isEmpty) {
      try {
        funds = await widget.api.fetchFunds(sort: 'score');
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _allFunds = funds;
      if (_codeA == null && funds.isNotEmpty) _codeA = funds.first.code;
      if (_codeB == null && funds.length >= 2) {
        _codeB = funds.firstWhere((f) => f.code != _codeA, orElse: () => funds[1]).code;
      }
    });
    if (_codeA != null && _codeB != null) {
      await _loadComparison();
    }
  }

  Future<void> _loadComparison() async {
    if (_codeA == null || _codeB == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      Future<BefasimScoreData?> safeScore(String code) async {
        try {
          return await widget.api.fetchFundScore(code);
        } catch (_) {
          return null;
        }
      }
      final results = await Future.wait<Object?>([
        widget.api.fetchFundHistory(_codeA!, days: 1825),
        widget.api.fetchFundHistory(_codeB!, days: 1825),
        safeScore(_codeA!),
        safeScore(_codeB!),
      ]);
      if (!mounted) return;
      setState(() {
        _detA = results[0] as FundDetailData;
        _detB = results[1] as FundDetailData;
        _scA = results[2] as BefasimScoreData?;
        _scB = results[3] as BefasimScoreData?;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Karşılaştırma yüklenemedi: $e';
      });
    }
  }

  void _pickFund(bool isA) {
    final searchCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1A1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = _allFunds.where((f) {
            if (q.isEmpty) return true;
            return f.code.toLowerCase().contains(q) || f.name.toLowerCase().contains(q);
          }).take(40).toList();
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.68,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: TextField(
                    controller: searchCtrl,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      hintText: isA ? 'Fon A ara...' : 'Fon B ara...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final f = filtered[i];
                      return ListTile(
                        dense: true,
                        title: Text(
                          '${f.code} · ${f.category}',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: BefasimColors.mint, fontSize: 13),
                        ),
                        subtitle: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                        trailing: Text(
                          f.befasimScore != null ? '${f.befasimScore!.toStringAsFixed(0)} p' : '',
                          style: const TextStyle(fontSize: 11, color: Colors.white60),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() {
                            if (isA) {
                              _codeA = f.code;
                            } else {
                              _codeB = f.code;
                            }
                          });
                          _loadComparison();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<FlSpot> _normalize(List<FundPricePoint> all, int days) {
    if (all.length < 2) return [];
    final lastDate = DateTime.tryParse(all.last.priceDate);
    if (lastDate == null) return [];
    final cutoff = lastDate.subtract(Duration(days: days));
    final sliced = all.where((p) {
      final d = DateTime.tryParse(p.priceDate);
      return d != null && !d.isBefore(cutoff);
    }).toList();
    final pts = sliced.length >= 2 ? sliced : all;
    final base = pts.first.unitPrice;
    if (base <= 0) return [];
    return List.generate(
      pts.length,
      (i) => FlSpot(i.toDouble(), ((pts[i].unitPrice - base) / base) * 100.0),
    );
  }

  String _fmtPct(double? v) { final val = _showReal ? InflationUtil.toRealReturnPct(v, _days) : v; return val == null ? '—' : '${val >= 0 ? '+' : ''}%${val.toStringAsFixed(1)}'; }

  @override
  Widget build(BuildContext context) {
    final spotsA = _detA != null ? _normalize(_detA!.history, _days) : <FlSpot>[];
    final spotsB = _detB != null ? _normalize(_detB!.history, _days) : <FlSpot>[];

    double minY = 0, maxY = 1;
    final allY = [...spotsA.map((s) => s.y), ...spotsB.map((s) => s.y)];
    if (allY.isNotEmpty) {
      minY = allY.reduce(math.min);
      maxY = allY.reduce(math.max);
      final pad = math.max(1.0, (maxY - minY) * 0.12);
      minY -= pad;
      maxY += pad;
    }

    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Fon Kıyasla', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          children: [
            Row(
              children: [
                Expanded(
                  child: _selectorCard('FON A', _codeA, BefasimColors.mint, () => _pickFund(true)),
                ),
                const SizedBox(width: 10),
                const Icon(Icons.compare_arrows_rounded, color: Colors.white54),
                const SizedBox(width: 10),
                Expanded(
                  child: _selectorCard('FON B', _codeB, BefasimColors.amber, () => _pickFund(false)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator(color: BefasimColors.mint)),
              )
            else if (_error != null)
              GlassCard(
                padding: const EdgeInsets.all(16),
                child: Text(_error!, style: const TextStyle(color: BefasimColors.coral)),
              )
            else if (_detA != null && _detB != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _showReal ? InflationUtil.sourceLabel : 'Getiri görünümü: Nominal',
                    style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _showReal = !_showReal),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _showReal ? BefasimColors.amber.withOpacity(0.18) : Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _showReal ? BefasimColors.amber.withOpacity(0.5) : Colors.white12),
                      ),
                      child: Text(
                        _showReal ? 'Reel (TÜFE)' : 'Nominal',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _showReal ? BefasimColors.amber : Colors.white70),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              GlassCard(
                radius: 20,
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Göreceli Getiri (%0 başlangıç)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white70)),
                        Row(
                          children: [
                            _legend(_codeA ?? 'A', BefasimColors.mint),
                            const SizedBox(width: 10),
                            _legend(_codeB ?? 'B', BefasimColors.amber),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 190,
                      child: LineChart(
                        LineChartData(
                          minY: minY,
                          maxY: maxY,
                          gridData: FlGridData(
                            show: true,
                            drawVerticalLine: false,
                            getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withOpacity(0.06), strokeWidth: 1),
                          ),
                          borderData: FlBorderData(show: false),
                          titlesData: const FlTitlesData(
                            topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                            leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          ),
                          lineBarsData: [
                            if (spotsA.isNotEmpty)
                              LineChartBarData(
                                spots: spotsA,
                                isCurved: true,
                                color: BefasimColors.mint,
                                barWidth: 2.5,
                                dotData: const FlDotData(show: false),
                              ),
                            if (spotsB.isNotEmpty)
                              LineChartBarData(
                                spots: spotsB,
                                isCurved: true,
                                color: BefasimColors.amber,
                                barWidth: 2.5,
                                dotData: const FlDotData(show: false),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _rangePill('1A', 30),
                        _rangePill('3A', 90),
                        _rangePill('6A', 180),
                        _rangePill('1Y', 365),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              GlassCard(
                radius: 20,
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _cmpRow(
                      'Befasım Puanı',
                      _scA != null ? '${_scA!.totalScore.toStringAsFixed(1)}/100' : '—',
                      _scB != null ? '${_scB!.totalScore.toStringAsFixed(1)}/100' : '—',
                      _scA?.totalScore,
                      _scB?.totalScore,
                    ),
                    _cmpRow(
                      '1Y Getiri',
                      _fmtPct(_detA!.fund.ret365dPct),
                      _fmtPct(_detB!.fund.ret365dPct),
                      _detA!.fund.ret365dPct,
                      _detB!.fund.ret365dPct,
                    ),
                    _cmpRow(
                      '90G Getiri',
                      _fmtPct(_detA!.fund.ret90dPct),
                      _fmtPct(_detB!.fund.ret90dPct),
                      _detA!.fund.ret90dPct,
                      _detB!.fund.ret90dPct,
                    ),
                    _cmpRow(
                      '30G Getiri',
                      _fmtPct(_detA!.fund.ret30dPct),
                      _fmtPct(_detB!.fund.ret30dPct),
                      _detA!.fund.ret30dPct,
                      _detB!.fund.ret30dPct,
                    ),
                    _cmpRow(
                      'Risk (düşük iyi)',
                      '${_detA!.fund.riskValue}/7',
                      '${_detB!.fund.riskValue}/7',
                      _detA!.fund.riskValue > 0 ? -_detA!.fund.riskValue.toDouble() : null,
                      _detB!.fund.riskValue > 0 ? -_detB!.fund.riskValue.toDouble() : null,
                    ),
                    _cmpRow(
                      'Valör (Satış/Alış)',
                      'T+${_detA!.fund.sellValorDays}/T+${_detA!.fund.buyValorDays}',
                      'T+${_detB!.fund.sellValorDays}/T+${_detB!.fund.buyValorDays}',
                      null,
                      null,
                    ),
                    _cmpRow(
                      'Yatırımcı',
                      fmtDotInt(_detA!.fund.investorCount),
                      fmtDotInt(_detB!.fund.investorCount),
                      _detA!.fund.investorCount?.toDouble(),
                      _detB!.fund.investorCount?.toDouble(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  GlassPillButton(
                    label: 'Befasım AI ile Kıyasla',
                    icon: Icons.auto_awesome_rounded,
                    primary: true,
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => AiScreen(
                            api: widget.api,
                            asPage: true,
                            initialFundCode: _codeA,
                            autoPrompt:
                                '$_codeA ve $_codeB fonlarını 12 metrikli Befasım Puanı, risk değeri, 30G/90G/1Y getiri ve valör açısından yan yana objektif olarak kıyasla.',
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _selectorCard(String label, String? code, Color accent, VoidCallback onTap) {
    return GlassCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: onTap,
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 10, color: Colors.white54)),
                Text(code ?? 'Seç', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white54),
        ],
      ),
    );
  }

  Widget _legend(String code, Color c) => Row(
        children: [
          Container(width: 8, height: 3, color: c),
          const SizedBox(width: 4),
          Text(code, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c)),
        ],
      );

  Widget _rangePill(String label, int days) {
    final active = _days == days;
    return GestureDetector(
      onTap: () => setState(() => _days = days),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: active ? BefasimColors.emerald.withOpacity(0.26) : Colors.white.withOpacity(0.05),
          border: Border.all(color: active ? BefasimColors.mint.withOpacity(0.7) : Colors.transparent),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: active ? BefasimColors.mint : Colors.white60),
        ),
      ),
    );
  }

  Widget _cmpRow(String title, String aText, String bText, double? aVal, double? bVal) {
    final aWins = aVal != null && bVal != null && aVal > bVal;
    final bWins = aVal != null && bVal != null && bVal > aVal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              aText,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: aWins ? FontWeight.w800 : FontWeight.w500,
                color: aWins ? BefasimColors.mint : Colors.white70,
              ),
            ),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
          ),
          Expanded(
            child: Text(
              bText,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: bWins ? FontWeight.w800 : FontWeight.w500,
                color: bWins ? BefasimColors.amber : Colors.white70,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
