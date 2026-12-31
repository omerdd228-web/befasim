import 'dart:convert';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/bes_helpers.dart';
import '../services/virtual_portfolio_store.dart';
import '../widgets/glass_ui.dart';
import 'fund_detail_screen.dart';
import 'ai_screen.dart';

class SimulatorScreen extends StatefulWidget {
  final ApiClient api;
  const SimulatorScreen({super.key, required this.api});

  @override
  State<SimulatorScreen> createState() => _SimulatorScreenState();
}

class _SimulatorScreenState extends State<SimulatorScreen> {
  int _mode = 0; // 0: Sanal Portföy, 1: Valör Simülatörü

  // Sanal Portföy state
  VirtualPortfolioState? _vp;
  Map<String, Fund> _liveFunds = {};
  bool _vpLoading = true;
  int _chartDays = 90;
  bool _chartLoading = false;
  List<FlSpot> _portfolioSpots = [];
  double? _portfolioPeriodPct;
  String _chartSignature = '';

  // Valör Simülatörü state
  final _fromCtrl = TextEditingController();
  final _toCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  int _remainingRights = 12;
  SwitchSimulation? _sim;
  String? _simError;
  bool _simLoading = false;

  @override
  void initState() {
    super.initState();
    _loadVirtualPortfolio();
  }

  Future<void> _loadVirtualPortfolio() async {
    final st = await VirtualPortfolioStore.load();
    final cached = await widget.api.getCachedFunds();
    if (cached.isNotEmpty) {
      _liveFunds = {for (final f in cached) f.code: f};
    }
    if (mounted) {
      setState(() {
        _vp = st;
        _vpLoading = false;
      });
    }
    try {
      final list = await widget.api.fetchFunds(sort: 'score');
      if (list.isNotEmpty && mounted) {
        setState(() {
          _liveFunds = {for (final f in list) f.code: f};
        });
      }
    } catch (_) {}
    if (_vp != null && _vp!.positions.isNotEmpty) {
      _loadPortfolioHistory(_vp!);
    } else if (mounted) {
      setState(() {
        _portfolioSpots = [];
        _portfolioPeriodPct = null;
        _chartSignature = '';
      });
    }
  }

  Future<void> _loadPortfolioHistory(VirtualPortfolioState st, {bool force = false}) async {
    if (st.positions.isEmpty) {
      if (mounted) {
        setState(() {
          _portfolioSpots = [];
          _portfolioPeriodPct = null;
          _chartSignature = '';
        });
      }
      return;
    }
    final sig = '${_chartDays}_${st.positions.map((e) => '${e.code}:${e.shares.toStringAsFixed(2)}').join(',')}';
    if (!force && sig == _chartSignature && _portfolioSpots.isNotEmpty) return;

    if (mounted) setState(() => _chartLoading = true);
    try {
      final results = await Future.wait(
        st.positions.map((pos) async {
          try {
            final det = await widget.api.fetchFundHistory(pos.code, days: _chartDays);
            return MapEntry(pos.code, det.history);
          } catch (_) {
            return MapEntry(pos.code, <FundPricePoint>[]);
          }
        }),
      );

      final Map<String, Map<String, double>> priceMaps = {};
      final Set<String> allDates = {};
      double totalWeight = 0.0;
      final Map<String, double> weights = {};

      for (final pos in st.positions) {
        final live = _liveFunds[pos.code]?.unitPrice ?? pos.avgBuyPrice;
        final val = pos.shares * live;
        weights[pos.code] = val > 0 ? val : 1.0;
        totalWeight += weights[pos.code]!;
      }

      for (final entry in results) {
        final pts = entry.value;
        if (pts.length < 2) continue;
        final m = <String, double>{};
        for (final pt in pts) {
          m[pt.priceDate] = pt.unitPrice;
          allDates.add(pt.priceDate);
        }
        priceMaps[entry.key] = m;
      }

      final sortedDates = allDates.toList()..sort();
      if (sortedDates.length < 2 || priceMaps.isEmpty || totalWeight <= 0) {
        if (mounted) {
          setState(() {
            _portfolioSpots = [];
            _portfolioPeriodPct = null;
            _chartLoading = false;
            _chartSignature = sig;
          });
        }
        return;
      }

      // Her fonun kendi penceresindeki ilk geçerli fiyatını baz (%0) al
      final Map<String, double> basePrices = {};
      final Map<String, double> lastPrices = {};
      for (final code in priceMaps.keys) {
        final m = priceMaps[code]!;
        for (final d in sortedDates) {
          if (m.containsKey(d) && m[d]! > 0) {
            basePrices[code] = m[d]!;
            lastPrices[code] = m[d]!;
            break;
          }
        }
      }

      final spots = <FlSpot>[];
      double activeWeightSum = 0;
      for (final code in basePrices.keys) {
        activeWeightSum += weights[code] ?? 0;
      }
      if (activeWeightSum <= 0) {
        if (mounted) {
          setState(() {
            _portfolioSpots = [];
            _portfolioPeriodPct = null;
            _chartLoading = false;
          });
        }
        return;
      }

      for (var i = 0; i < sortedDates.length; i++) {
        final d = sortedDates[i];
        double weightedRet = 0.0;
        for (final code in basePrices.keys) {
          final m = priceMaps[code]!;
          if (m.containsKey(d) && m[d]! > 0) {
            lastPrices[code] = m[d]!;
          }
          final base = basePrices[code]!;
          final cur = lastPrices[code] ?? base;
          final retPct = ((cur - base) / base) * 100.0;
          weightedRet += retPct * ((weights[code] ?? 0) / activeWeightSum);
        }
        spots.add(FlSpot(i.toDouble(), weightedRet));
      }

      if (mounted) {
        setState(() {
          _portfolioSpots = spots;
          _portfolioPeriodPct = spots.isNotEmpty ? spots.last.y : null;
          _chartLoading = false;
          _chartSignature = sig;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _chartLoading = false);
    }
  }

  Widget _chartChip(VirtualPortfolioState st, int days, String label) {
    final active = _chartDays == days;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        if (_chartDays == days) return;
        setState(() => _chartDays = days);
        _loadPortfolioHistory(st, force: true);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? BefasimColors.emerald.withOpacity(0.24) : Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? BefasimColors.mint.withOpacity(0.55) : Colors.white12),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: active ? BefasimColors.mint : Colors.white60),
        ),
      ),
    );
  }

  String _trLowerSim(String s) => BesHelpers.trLower(s);

  Widget _pieLegendRow(Color color, String label, double pct, double tlVal) {
    return Row(
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.white70, fontWeight: FontWeight.w600)),
        ),
        Text(
          '%${pct.round()} · ₺${fmtDotInt(tlVal.round())}',
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white),
        ),
      ],
    );
  }

  Widget _buildAllocationPieCard(VirtualPortfolioState st) {
    double hisse = 0, altin = 0, defansif = 0;
    for (final pos in st.positions) {
      final f = _liveFunds[pos.code];
      final live = f?.unitPrice ?? pos.avgBuyPrice;
      final val = pos.shares * live;
      if (val <= 0) continue;
      final cat = _trLowerSim('${f?.category ?? ''} ${f?.name ?? pos.name}');
      if (cat.contains('altın') || cat.contains('altin') || cat.contains('kıymetli') || cat.contains('kiymetli')) {
        altin += val;
      } else if (cat.contains('hisse')) {
        hisse += val;
      } else {
        defansif += val;
      }
    }
    final total = hisse + altin + defansif;
    if (total <= 0) return const SizedBox.shrink();

    final pH = (hisse / total) * 100.0;
    final pA = (altin / total) * 100.0;
    final pD = (defansif / total) * 100.0;

    final sections = <PieChartSectionData>[
      if (hisse > 0) PieChartSectionData(value: hisse, color: BefasimColors.mint, radius: 13, showTitle: false),
      if (altin > 0) PieChartSectionData(value: altin, color: BefasimColors.amber, radius: 13, showTitle: false),
      if (defansif > 0) PieChartSectionData(value: defansif, color: BefasimColors.teal, radius: 13, showTitle: false),
    ];

    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Sepet İçi Dağılım', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: 78,
                height: 78,
                child: PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 23,
                    sections: sections,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _pieLegendRow(BefasimColors.mint, 'Hisse', pH, hisse),
                    const SizedBox(height: 6),
                    _pieLegendRow(BefasimColors.amber, 'Altın', pA, altin),
                    const SizedBox(height: 6),
                    _pieLegendRow(BefasimColors.teal, 'Defansif / Diğer', pD, defansif),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPortfolioHistoryCard(VirtualPortfolioState st) {
    final pct = _portfolioPeriodPct;
    final positive = (pct ?? 0) >= 0;
    final lineCol = positive ? BefasimColors.mint : BefasimColors.coral;
    double minY = -1, maxY = 1;
    if (_portfolioSpots.isNotEmpty) {
      minY = _portfolioSpots.map((s) => s.y).reduce(math.min);
      maxY = _portfolioSpots.map((s) => s.y).reduce(math.max);
      final pad = math.max(0.8, (maxY - minY) * 0.14);
      minY -= pad;
      maxY += pad;
    }

    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sepet Geçmiş Performansı', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    Text('Gerçek birim fiyatlarla ağırlıklı getiri', style: TextStyle(fontSize: 10, color: Colors.white54)),
                  ],
                ),
              ),
              if (pct != null && !_chartLoading)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: lineCol.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: lineCol.withOpacity(0.4)),
                  ),
                  child: Text(
                    '${pct >= 0 ? '+' : ''}%${pct.toStringAsFixed(1)}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: lineCol),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _chartChip(st, 30, '30G'),
              const SizedBox(width: 6),
              _chartChip(st, 90, '90G'),
              const SizedBox(width: 6),
              _chartChip(st, 365, '1Y'),
            ],
          ),
          const SizedBox(height: 12),
          if (_chartLoading)
            const SizedBox(
              height: 130,
              child: Center(child: CircularProgressIndicator(color: BefasimColors.mint, strokeWidth: 2.2)),
            )
          else if (_portfolioSpots.length < 2)
            const SizedBox(
              height: 100,
              child: Center(
                child: Text(
                  'Seçilen dönem için yeterli geçmiş fiyat verisi bulunamadı.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: Colors.white54),
                ),
              ),
            )
          else
            SizedBox(
              height: 145,
              child: LineChart(
                LineChartData(
                  minY: minY,
                  maxY: maxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => const FlLine(color: Color(0x12FFFFFF), strokeWidth: 1),
                  ),
                  titlesData: const FlTitlesData(show: false),
                  borderData: FlBorderData(show: false),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipColor: (_) => const Color(0xEE0E1A1E),
                      getTooltipItems: (items) => items
                          .map((s) => LineTooltipItem(
                                '${s.y >= 0 ? '+' : ''}%${s.y.toStringAsFixed(1)}',
                                TextStyle(color: lineCol, fontSize: 11, fontWeight: FontWeight.w800),
                              ))
                          .toList(),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      isCurved: true,
                      color: lineCol,
                      barWidth: 2.4,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [lineCol.withOpacity(0.28), lineCol.withOpacity(0.0)],
                        ),
                      ),
                      spots: _portfolioSpots,
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          const Text(
            'Yatırım tavsiyesi değildir · geçmiş fiyat performansı gelecek getiri garantisi değildir.',
            style: TextStyle(fontSize: 9.5, color: Colors.white38),
          ),
        ],
      ),
    );
  }

  Color _scoreCol(double s) {
    if (s >= 75) return BefasimColors.mint;
    if (s >= 55) return BefasimColors.teal;
    if (s >= 38) return BefasimColors.amber;
    return BefasimColors.coral;
  }

  String _scoreGrade(double s) {
    if (s >= 75) return 'Güçlü';
    if (s >= 55) return 'Dengeli';
    if (s >= 38) return 'İzlenmeli';
    return 'Yüksek Risk';
  }

  Future<void> _runValorSim() async {
    setState(() {
      _simError = null;
      _simLoading = true;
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
      setState(() => _simError = e.toString());
    } finally {
      if (mounted) setState(() => _simLoading = false);
    }
  }

  Future<void> _importFromImage() async {
    final picker = ImagePicker();
    final img = await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (img == null) return;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Görsel AI ile okunuyor...'), duration: Duration(seconds: 2)),
      );
    }
    try {
      final bytes = await img.readAsBytes();
      final b64 = base64Encode(bytes);
      final mime = img.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
      final parsed = await widget.api.parsePortfolioImage(base64Image: b64, mimeType: mime);
      final rawHoldings = (parsed['holdings'] as List<dynamic>?) ?? [];
      if (rawHoldings.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Görselde net bir fon kodu bulunamadı. Daha net bir ekran görüntüsü dene.'), backgroundColor: BefasimColors.amber),
          );
        }
        return;
      }

      if (_liveFunds.isEmpty) {
        final list = await widget.api.fetchFunds(sort: 'score');
        _liveFunds = {for (final f in list) f.code: f};
      }

      final totalTry = ((parsed['own_balance_try'] as num?)?.toDouble() ?? 100000.0);
      final budget = totalTry > 0 ? totalTry : 100000.0;
      await VirtualPortfolioStore.reset(initialBudget: budget);

      int added = 0;
      for (final h in rawHoldings) {
        final m = h as Map<String, dynamic>;
        final code = (m['code'] ?? '').toString().trim().toUpperCase();
        final weight = (m['weight_pct'] as num?)?.toDouble() ?? (100.0 / rawHoldings.length);
        final fund = _liveFunds[code];
        if (fund != null && (fund.unitPrice ?? 0) > 0 && weight > 0) {
          final amt = (budget * (weight / 100.0)).clamp(1.0, budget);
          await VirtualPortfolioStore.buy(
            code: fund.code,
            name: fund.name,
            unitPrice: fund.unitPrice!,
            amountTry: amt,
          );
          added++;
        }
      }
      await _loadVirtualPortfolio();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(added > 0 ? '$added fon görselden Simülatör portföyüne aktarıldı!' : 'Okunan fon kodları canlı listede eşleşmedi.'),
            backgroundColor: added > 0 ? BefasimColors.emerald : BefasimColors.amber,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Aktarım hatası: $e'), backgroundColor: BefasimColors.coral),
        );
      }
    }
  }

  void _openResetDialog() {
    final budgetCtrl = TextEditingController(text: '100000');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1A1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sanal Portföyü Sıfırla', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Yeni başlangıç sanal bütçeni belirle; hak sayacı 12/12 olur.', style: TextStyle(fontSize: 12, color: Colors.white60)),
            const SizedBox(height: 14),
            TextField(controller: budgetCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Başlangıç Bütçesi (TL)')),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: () async {
                final b = double.tryParse(budgetCtrl.text.replaceAll(',', '.')) ?? 100000;
                await VirtualPortfolioStore.reset(initialBudget: b > 0 ? b : 100000);
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadVirtualPortfolio();
              },
              child: const Text('Sıfırla ve Yeniden Başlat'),
            ),
          ],
        ),
      ),
    );
  }

  void _openQuickBuySheet() {
    final codeCtrl = TextEditingController();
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
              const Text('Sanal Sepete Fon Ekle', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'Kullanılabilir sanal nakit: ₺${fmtDotInt((_vp?.cashBudgetTry ?? 0).round())}',
                style: const TextStyle(fontSize: 12, color: BefasimColors.mint),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'BEFAS Fon Kodu (örn: AET, VGA)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Alım Tutarı (TL)'),
              ),
              if (err != null) ...[
                const SizedBox(height: 8),
                Text(err!, style: const TextStyle(color: BefasimColors.coral, fontSize: 12)),
              ],
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () async {
                  final code = codeCtrl.text.trim().toUpperCase();
                  final amt = double.tryParse(amtCtrl.text.replaceAll(',', '.')) ?? 0;
                  final fund = _liveFunds[code];
                  if (fund == null || fund.unitPrice == null || fund.unitPrice! <= 0) {
                    setModalState(() => err = 'Bu kodla güncel fiyatı olan bir BEFAS fonu bulunamadı.');
                    return;
                  }
                  final msg = await VirtualPortfolioStore.buy(
                    code: fund.code,
                    name: fund.name,
                    unitPrice: fund.unitPrice!,
                    amountTry: amt,
                  );
                  if (msg != null) {
                    setModalState(() => err = msg);
                    return;
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadVirtualPortfolio();
                },
                child: const Text('Canlı Fiyattan Sanal Al'),
              ),
            ],
          ),
        ),
      ),
    );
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
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 110),
      children: [
        // Top segmented pill toggle
        GlassCard(
          radius: 18,
          padding: const EdgeInsets.all(5),
          child: Row(
            children: [
              _modeTab(0, 'Sanal Portföy'),
              _modeTab(1, 'Valör Simülatörü'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_mode == 0) _buildVirtualPortfolio() else _buildValorSimulator(),
      ],
    );
  }

  Widget _modeTab(int idx, String label) {
    final active = _mode == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _mode = idx);
          if (idx == 0 && _vp == null) _loadVirtualPortfolio();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: active ? BefasimColors.emerald.withOpacity(0.25) : Colors.transparent,
            border: Border.all(color: active ? BefasimColors.mint.withOpacity(0.55) : Colors.transparent),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: active ? BefasimColors.mint : Colors.white60,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVirtualPortfolio() {
    if (_vpLoading || _vp == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 60),
        child: Center(child: CircularProgressIndicator(color: BefasimColors.mint)),
      );
    }

    final st = _vp!;
    double positionsValue = 0;
    double positionsCost = 0;
    double scoreWeightSum = 0;
    double weightedScore = 0;
    double riskWeightSum = 0;
    double weightedRisk = 0;
    for (final p in st.positions) {
      final fund = _liveFunds[p.code];
      final live = fund?.unitPrice ?? p.avgBuyPrice;
      final val = p.shares * live;
      positionsValue += val;
      positionsCost += p.costTry;
      if (fund?.befasimScore != null) {
        weightedScore += val * fund!.befasimScore!;
        scoreWeightSum += val;
      }
      if (fund != null && fund.riskValue > 0) {
        weightedRisk += val * fund.riskValue;
        riskWeightSum += val;
      }
    }
    final avgScore = scoreWeightSum > 0 ? (weightedScore / scoreWeightSum) : null;
    final avgRisk = riskWeightSum > 0 ? (weightedRisk / riskWeightSum) : null;
    final totalValue = st.cashBudgetTry + positionsValue;
    final totalPnL = positionsValue - positionsCost;
    final pnlPct = positionsCost > 0 ? (totalPnL / positionsCost) * 100 : 0.0;
    final pnlColor = totalPnL >= 0 ? BefasimColors.mint : BefasimColors.coral;

    return Column(
      children: [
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
                  const Text('SANAL PORTFÖY DEĞERİ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: Colors.white70)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: BefasimColors.emerald.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: BefasimColors.mint.withOpacity(0.35)),
                    ),
                    child: Text('Sanal: ${st.remainingRights}/12 Hak', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: BefasimColors.mint)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('₺${fmtDotInt(totalValue.round())}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
              const SizedBox(height: 4),
              Text(
                'Kâr/Zarar: ${totalPnL >= 0 ? '+' : '-'}₺${fmtDotInt(totalPnL.abs().round())} (${pnlPct >= 0 ? '+' : ''}%${pnlPct.toStringAsFixed(2)})',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pnlColor),
              ),
              const SizedBox(height: 4),
              Text('Boşta Sanal Nakit: ₺${fmtDotInt(st.cashBudgetTry.round())}', style: const TextStyle(fontSize: 12, color: Colors.white54)),
              if (avgScore != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.black.withOpacity(0.24),
                    border: Border.all(color: _scoreCol(avgScore).withOpacity(0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Portföy Befasım Puanı',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white70),
                          ),
                          Text(
                            '${avgScore.toStringAsFixed(1)}/100 · ${_scoreGrade(avgScore)}',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _scoreCol(avgScore)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: (avgScore / 100.0).clamp(0.0, 1.0),
                          minHeight: 6,
                          backgroundColor: Colors.white.withOpacity(0.08),
                          valueColor: AlwaysStoppedAnimation<Color>(_scoreCol(avgScore)),
                        ),
                      ),
                      if (avgRisk != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          'Ağırlıklı Ortalama Risk: ${avgRisk.toStringAsFixed(1)} / 7',
                          style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  GlassPillButton(label: 'Fon Ekle', icon: Icons.add_rounded, primary: true, onPressed: _openQuickBuySheet),
                  const SizedBox(width: 8),
                  GlassPillButton(label: 'Sıfırla', icon: Icons.refresh_rounded, onPressed: _openResetDialog),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  GlassPillButton(label: 'Fonları Görselden Aktar', icon: Icons.document_scanner_rounded, onPressed: _importFromImage),
                ],
              ),
              if (st.positions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    GlassPillButton(
                      label: 'Portföyümü AI ile Yorumla',
                      icon: Icons.auto_awesome_rounded,
                      onPressed: () {
                        final totalPos = positionsValue > 0 ? positionsValue : 1.0;
                        final summary = st.positions.map((p) {
                          final live = _liveFunds[p.code]?.unitPrice ?? p.avgBuyPrice;
                          final val = p.shares * live;
                          final w = (val / totalPos) * 100.0;
                          final pnl = p.costTry > 0 ? ((val - p.costTry) / p.costTry) * 100.0 : 0.0;
                          final sc = _liveFunds[p.code]?.befasimScore;
                          return '${p.code} (%${w.toStringAsFixed(0)}, K/Z: ${pnl >= 0 ? '+' : ''}%${pnl.toStringAsFixed(1)}${sc != null ? ', Puan: ${sc.toStringAsFixed(0)}' : ''})';
                        }).join(', ');
                        final prompt =
                            'Sanal portföyümdeki fon dağılımını objektif değerlendir: $summary. '
                            '${avgScore != null ? 'Ağırlıklı Befasım Puanım: ${avgScore.toStringAsFixed(1)}/100. ' : ''}'
                            '${avgRisk != null ? 'Ortalama Risk: ${avgRisk.toStringAsFixed(1)}/7. ' : ''}'
                            'Kalan değiştirme hakkım: ${st.remainingRights}/12. Çeşitlendirme, risk dengesi ve dikkat edilmesi gereken noktaları madde madde özetle.';
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AiScreen(
                              api: widget.api,
                              asPage: true,
                              initialFundCode: st.positions.first.code,
                              autoPrompt: prompt,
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
        const SizedBox(height: 12),
        if (st.positions.isNotEmpty) ...[
          _buildAllocationPieCard(st),
          const SizedBox(height: 12),
          _buildPortfolioHistoryCard(st),
          const SizedBox(height: 12),
        ],
        if (st.positions.isEmpty)
          GlassCard(
            padding: const EdgeInsets.all(22),
            child: const Column(
              children: [
                Icon(Icons.pie_chart_outline_rounded, size: 36, color: BefasimColors.mint),
                SizedBox(height: 10),
                Text('Sanal sepetin henüz boş', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                SizedBox(height: 6),
                Text(
                  'Yukarıdaki "Fon Ekle" butonundan veya Keşfet → Fon Detay ekranındaki "Sanal Sepete Ekle" butonuyla gerçek BEFAS fonlarını sıfır riskle test edebilirsin.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.45),
                ),
              ],
            ),
          )
        else
          Column(
            children: st.positions.map((p) {
              final live = _liveFunds[p.code]?.unitPrice ?? p.avgBuyPrice;
              final currVal = p.shares * live;
              final pnl = currVal - p.costTry;
              final pct = p.costTry > 0 ? (pnl / p.costTry) * 100 : 0.0;
              final col = pnl >= 0 ? BefasimColors.mint : BefasimColors.coral;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  radius: 20,
                  padding: const EdgeInsets.all(14),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FundDetailScreen(api: widget.api, fundCode: p.code, initialName: p.name),
                      ),
                    ).then((_) => _loadVirtualPortfolio());
                  },
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: BefasimColors.emerald.withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(p.code, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                                ),
                                if (_liveFunds[p.code]?.befasimScore != null) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _scoreCol(_liveFunds[p.code]!.befasimScore!).withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: _scoreCol(_liveFunds[p.code]!.befasimScore!).withOpacity(0.4)),
                                    ),
                                    child: Text(
                                      '${_liveFunds[p.code]!.befasimScore!.toStringAsFixed(0)} p',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: _scoreCol(_liveFunds[p.code]!.befasimScore!),
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 6),
                                Text('Alış: ${p.addedDate}', style: const TextStyle(fontSize: 10, color: Colors.white38)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 3),
                            Text('₺${fmtDotInt(currVal.round())} · ${pnl >= 0 ? '+' : '-'}₺${fmtDotInt(pnl.abs().round())} (${pct >= 0 ? '+' : ''}%${pct.toStringAsFixed(1)})', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: col)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sanal Sat',
                        onPressed: () async {
                          await VirtualPortfolioStore.sellPosition(p.code, live);
                          await _loadVirtualPortfolio();
                        },
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.white54),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildValorSimulator() {
    return Column(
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
              TextField(controller: _fromCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Çıkılacak Fon Kodu')),
              const SizedBox(height: 10),
              TextField(controller: _toCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Geçilecek BEFAS Fon Kodu')),
              const SizedBox(height: 10),
              TextField(controller: _amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Aktarılacak Tutar (TL)')),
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
                    label: _simLoading ? 'Hesaplanıyor...' : 'Valör & Maliyet Hesapla',
                    icon: Icons.compare_arrows_rounded,
                    primary: true,
                    onPressed: _runValorSim,
                  ),
                ],
              ),
              if (_simError != null) ...[
                const SizedBox(height: 10),
                Text(_simError!, style: const TextStyle(color: BefasimColors.coral, fontSize: 12)),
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
