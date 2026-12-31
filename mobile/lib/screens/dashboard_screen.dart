import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/inflation_util.dart';
import '../services/motivation_generator.dart';
import '../services/rights_log_store.dart';
import '../widgets/glass_ui.dart';
import 'ai_screen.dart';
import 'exit_compare_screen.dart';
import 'fund_detail_screen.dart';



class DashboardScreen extends StatefulWidget {
  final ApiClient api;
  final VoidCallback? onOpenSimulator;

  const DashboardScreen({super.key, required this.api, this.onOpenSimulator});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Kullanıcı verileri telefonda kalıcı saklanır (sahte/demo veri yok)
  double _ownBalance = 0;
  double _ownPrincipal = 0;
  double _stateContrib = 0;
  double _monthlyPayment = 0;
  int _paymentDay = 15;
  bool _autoPay = true;
  int _yearsInSystem = 0;
  int _currentAge = 30;
  bool _age56 = false;
  double _expectedAnnualReturnPct = 28;

  // Fon dağılım oranları (%)
  double _pctHisse = 50;
  double _pctAltin = 30;
  double _pctTahvil = 20;

  ExitCalcResult? _exitResult;
  List<RightsLogEntry> _rightsLogs = [];
  double _paidThisYear = 0;
  List<Fund> _topFunds = [];
  bool _loadingTopFunds = true;
  Timer? _motivationTimer;
  String? _updateApkUrl;
  String? _updateTag;
  static const int _currentBuild = int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 0);
  int _motivationIndex = MotivationGenerator.initialStepNow();

  @override
  void initState() {
    super.initState();
    _loadTopFundsInstant();
    _loadSaved();
    _checkRemoteConfig();
    _motivationTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {
        _motivationIndex = (_motivationIndex + 1) % MotivationGenerator.totalCount;
      });
    });
  }

  @override
  void dispose() {
    _motivationTimer?.cancel();
    super.dispose();
  }


  String _trLower(String s) => s
      .replaceAll('İ', 'i')
      .replaceAll('I', 'ı')
      .toLowerCase();

  String _bucketLabel(Fund f) {
    final c = _trLower('${f.category} ${f.name}');
    if (c.contains('altın') || c.contains('altin') || c.contains('kıymetli') || c.contains('kiymetli')) {
      return 'ALTIN';
    }
    if (c.contains('hisse')) {
      return 'HİSSE';
    }
    return 'DEFANSİF';
  }

  List<Fund> _pickCategoryLeaders(List<Fund> all) {
    if (all.isEmpty) return [];
    final sorted = List<Fund>.from(all)
      ..sort((a, b) => (b.befasimScore ?? -1).compareTo(a.befasimScore ?? -1));

    Fund? bestHisse;
    Fund? bestAltin;
    Fund? bestDefansifStrict;
    Fund? bestDefansifFallback;

    for (final f in sorted) {
      final c = _trLower('${f.category} ${f.name}');
      final isAltin = c.contains('altın') || c.contains('altin') || c.contains('kıymetli') || c.contains('kiymetli');
      final isHisse = c.contains('hisse');

      if (isHisse) {
        bestHisse ??= f;
      } else if (isAltin) {
        bestAltin ??= f;
      } else {
        final isStrictDef = c.contains('para') || c.contains('borçlanma') || c.contains('borclanma') || c.contains('tahvil') || c.contains('likit');
        if (isStrictDef) {
          bestDefansifStrict ??= f;
        } else {
          bestDefansifFallback ??= f;
        }
      }
    }

    final picked = <Fund>[];
    if (bestHisse != null) picked.add(bestHisse);
    if (bestAltin != null) picked.add(bestAltin);
    final def = bestDefansifStrict ?? bestDefansifFallback;
    if (def != null) picked.add(def);

    // Eğer bir kategori boş kalırsa kalan en yüksek puanlı fonlarla tamamla
    for (final f in sorted) {
      if (picked.length >= 3) break;
      if (!picked.any((p) => p.code == f.code)) picked.add(f);
    }
    return picked;
  }

  Future<void> _loadTopFundsInstant() async {
    final cached = await widget.api.getCachedFunds();
    if (mounted && cached.isNotEmpty) {
      setState(() {
        _topFunds = _pickCategoryLeaders(cached);
        _loadingTopFunds = false;
      });
    }
    try {
      final fresh = await widget.api.fetchFunds(sort: 'score');
      if (mounted && fresh.isNotEmpty) {
        setState(() {
          _topFunds = _pickCategoryLeaders(fresh);
          _loadingTopFunds = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingTopFunds = false);
    }
  }

  Future<void> _checkRemoteConfig() async {
    await InflationUtil.loadSaved();
    final inf = await widget.api.fetchInflationConfig();
    if (inf != null && inf['annual_inflation_pct'] != null) {
      await InflationUtil.updateFromServer(
        (inf['annual_inflation_pct'] as num).toDouble(),
        inf['label'] as String?,
      );
    }
    final ver = await widget.api.fetchLatestAppVersion();
    if (ver != null && mounted) {
      final remoteBuild = (ver['build_number'] as num?)?.toInt() ?? 0;
      final apkUrl = (ver['apk_url'] ?? ver['release_url']) as String?;
      if (_currentBuild > 0 && remoteBuild > _currentBuild && apkUrl != null && apkUrl.isNotEmpty) {
        setState(() {
          _updateApkUrl = apkUrl;
          _updateTag = (ver['tag_name'] ?? 'yeni') as String;
        });
      }
    }
  }

  Future<void> _loadSaved() async {
    final sp = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _ownBalance = sp.getDouble('ownBalance') ?? 0;
      _ownPrincipal = sp.getDouble('ownPrincipal') ?? 0;
      _stateContrib = sp.getDouble('stateContrib') ?? 0;
      _monthlyPayment = sp.getDouble('monthlyPayment') ?? 0;
      _paymentDay = sp.getInt('paymentDay') ?? 15;
      _autoPay = sp.getBool('autoPay') ?? true;
      _yearsInSystem = sp.getInt('yearsInSystem') ?? 0;
      _currentAge = sp.getInt('currentAge') ?? 30;
      _age56 = sp.getBool('age56') ?? false;
      _expectedAnnualReturnPct = sp.getDouble('expectedReturn') ?? 28;
      _pctHisse = sp.getDouble('pctHisse') ?? 50;
      _pctAltin = sp.getDouble('pctAltin') ?? 30;
      _pctTahvil = sp.getDouble('pctTahvil') ?? 20;
      _paidThisYear = sp.getDouble('paidThisYear') ?? 0;
    });
    final logs = await RightsLogStore.load();
    if (mounted) setState(() => _rightsLogs = logs);
    _refreshExitCalc();
  }

  Future<void> _saveAll() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setDouble('ownBalance', _ownBalance);
    await sp.setDouble('ownPrincipal', _ownPrincipal);
    await sp.setDouble('stateContrib', _stateContrib);
    await sp.setDouble('monthlyPayment', _monthlyPayment);
    await sp.setInt('paymentDay', _paymentDay);
    await sp.setBool('autoPay', _autoPay);
    await sp.setInt('yearsInSystem', _yearsInSystem);
    await sp.setInt('currentAge', _currentAge);
    await sp.setBool('age56', _age56);
    await sp.setDouble('expectedReturn', _expectedAnnualReturnPct);
    await sp.setDouble('pctHisse', _pctHisse);
    await sp.setDouble('pctAltin', _pctAltin);
    await sp.setDouble('pctTahvil', _pctTahvil);
    await sp.setDouble('paidThisYear', _paidThisYear);
  }

  Future<void> _refreshExitCalc() async {
    if (_ownBalance <= 0 && _stateContrib <= 0) {
      setState(() => _exitResult = null);
      return;
    }
    try {
      final res = await widget.api.calcExit(
        ownBalance: _ownBalance,
        ownPrincipal: _ownPrincipal,
        stateContrib: _stateContrib,
        years: _yearsInSystem,
        age56: _age56,
      );
      if (mounted) setState(() => _exitResult = res);
    } catch (_) {
      // Bağlantı yoksa yerel 2026 mevzuat oranlarıyla anlık hesapla
      double vest = 0;
      double stopaj = 0.15;
      if (_yearsInSystem >= 10 && _age56) {
        vest = 1.0;
        stopaj = 0.05;
      } else if (_yearsInSystem >= 10) {
        vest = 0.60;
        stopaj = 0.10;
      } else if (_yearsInSystem >= 6) {
        vest = 0.35;
      } else if (_yearsInSystem >= 3) {
        vest = 0.15;
      }
      final vestedState = _stateContrib * vest;
      final gain = math.max(0.0, _ownBalance - _ownPrincipal);
      final tax = gain * stopaj;
      if (mounted) {
        setState(() {
          _exitResult = ExitCalcResult(
            vestRatePct: (vest * 100).round(),
            stopajRatePct: (stopaj * 100).round(),
            vestedStateContribTry: vestedState,
            stopajTaxTry: tax,
            netPayoutTry: _ownBalance + vestedState - tax,
          );
        });
      }
    }
  }

  double _calcVestRateLocal() {
    if (_yearsInSystem >= 10 && _age56) return 1.0;
    if (_yearsInSystem >= 10) return 0.60;
    if (_yearsInSystem >= 6) return 0.35;
    if (_yearsInSystem >= 3) return 0.15;
    return 0.0;
  }

  double _calcProjectionAt56() {
    final yearsLeft = math.max(0, 56 - _currentAge);
    final totalNow = _ownBalance + _stateContrib;
    if (yearsLeft == 0) return totalNow;
    final r = _expectedAnnualReturnPct / 100.0;
    final monthlyR = r / 12.0;
    final n = yearsLeft * 12;
    // Aylık katkı + 2026 %20 devlet katkısı ile bileşik büyüme
    final effectiveMonthly = _monthlyPayment * 1.20;
    if (monthlyR <= 0) return totalNow + effectiveMonthly * n;
    final compoundFactor = math.pow(1 + monthlyR, n).toDouble();
    return totalNow * compoundFactor + effectiveMonthly * ((compoundFactor - 1) / monthlyR);
  }

  List<double> _projectionBars() {
    if (_ownBalance <= 0 && _stateContrib <= 0 && _monthlyPayment <= 0) {
      return [0.0, 0.0, 0.0, 0.0, 0.0];
    }
    final yearsLeft = math.max(1, 56 - _currentAge);
    final totalNow = _ownBalance + _stateContrib;
    final r = _expectedAnnualReturnPct / 100.0;
    final effMonthly = _monthlyPayment * 1.20;
    return List.generate(5, (i) {
      final y = (yearsLeft * (i + 1)) / 5.0;
      final m = y * 12.0;
      final mr = r / 12.0;
      if (mr <= 0) return totalNow + effMonthly * m;
      final f = math.pow(1 + mr, m).toDouble();
      return totalNow * f + effMonthly * ((f - 1) / mr);
    });
  }

  String _fmtTL(double v) => '₺${fmtDotInt(v.round())}';

  String _fmtCompactTL(double v) {
    if (v >= 1e6) return '₺${(v / 1e6).toStringAsFixed(1)}M';
    if (v >= 1e3) return '₺${(v / 1e3).toStringAsFixed(0)}B';
    return _fmtTL(v);
  }

  void _openContributionSheet() {
    final addCtrl = TextEditingController(text: _monthlyPayment > 0 ? _monthlyPayment.toStringAsFixed(0) : '');
    final balCtrl = TextEditingController(text: _ownBalance > 0 ? _ownBalance.toStringAsFixed(0) : '');
    final prinCtrl = TextEditingController(text: _ownPrincipal > 0 ? _ownPrincipal.toStringAsFixed(0) : '');
    final stateCtrl = TextEditingController(text: _stateContrib > 0 ? _stateContrib.toStringAsFixed(0) : '');
    int tempYears = _yearsInSystem;
    bool temp56 = _age56;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1A1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Katkı Payı & Sözleşme Bilgileri', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text('Bilgilerin sadece telefonunda saklanır.', style: TextStyle(fontSize: 12, color: Colors.white54)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    GlassPillButton(
                      label: 'Görselden Aktar (AI)',
                      icon: Icons.document_scanner_rounded,
                      onPressed: () async {
                        final picker = ImagePicker();
                        final img = await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
                        if (img == null) return;
                        try {
                          final bytes = await img.readAsBytes();
                          final b64 = base64Encode(bytes);
                          final mime = img.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
                          final parsed = await widget.api.parsePortfolioImage(base64Image: b64, mimeType: mime);
                          setModalState(() {
                            if (parsed['own_balance_try'] != null) balCtrl.text = (parsed['own_balance_try'] as num).toStringAsFixed(0);
                            if (parsed['state_contrib_try'] != null) stateCtrl.text = (parsed['state_contrib_try'] as num).toStringAsFixed(0);
                            if (parsed['monthly_payment_try'] != null) addCtrl.text = (parsed['monthly_payment_try'] as num).toStringAsFixed(0);
                          });
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Tutarlar görselden okundu! Kontrol edip Kaydet diyebilirsin.'), backgroundColor: BefasimColors.emerald),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('$e'), backgroundColor: BefasimColors.coral),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(controller: balCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Mevcut Kendi Birikimin (TL)')),
                const SizedBox(height: 10),
                TextField(controller: prinCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Yatırılan Ana Para (TL)')),
                const SizedBox(height: 10),
                TextField(controller: stateCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Devlet Katkısı Bakiyesi (TL)')),
                const SizedBox(height: 10),
                TextField(controller: addCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Aylık Katkı Payı (TL)')),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Sistemde Geçen Süre', style: TextStyle(fontSize: 13, color: Colors.white70)),
                    Text('$tempYears Yıl', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                  ],
                ),
                Slider(
                  value: tempYears.toDouble(),
                  min: 0,
                  max: 25,
                  divisions: 25,
                  activeColor: BefasimColors.mint,
                  onChanged: (v) => setModalState(() => tempYears = v.round()),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: BefasimColors.mint,
                  title: const Text('56 yaşını doldurdum', style: TextStyle(fontSize: 13)),
                  value: temp56,
                  onChanged: (v) => setModalState(() => temp56 = v),
                ),
                const SizedBox(height: 10),
                ElevatedButton(
                  onPressed: () async {
                    setState(() {
                      _ownBalance = double.tryParse(balCtrl.text.replaceAll(',', '.')) ?? _ownBalance;
                      _ownPrincipal = double.tryParse(prinCtrl.text.replaceAll(',', '.')) ?? _ownPrincipal;
                      _stateContrib = double.tryParse(stateCtrl.text.replaceAll(',', '.')) ?? _stateContrib;
                      _monthlyPayment = double.tryParse(addCtrl.text.replaceAll(',', '.')) ?? _monthlyPayment;
                      _yearsInSystem = tempYears;
                      _age56 = temp56;
                    });
                    await _saveAll();
                    await _refreshExitCalc();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Kaydet ve Hesapla'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openAllocationSheet() {
    double h = _pctHisse;
    double a = _pctAltin;
    double t = _pctTahvil;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0E1A1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final total = (h + a + t).round();
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Fon Dağılımını Düzenle', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text('Toplam: %$total', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: total == 100 ? BefasimColors.mint : BefasimColors.amber)),
                  ],
                ),
                const SizedBox(height: 12),
                _allocSlider('Hisse', h, BefasimColors.mint, (v) => setModalState(() => h = v)),
                _allocSlider('Altın', a, BefasimColors.amber, (v) => setModalState(() => a = v)),
                _allocSlider('Tahvil / Likit', t, BefasimColors.teal, (v) => setModalState(() => t = v)),
                const SizedBox(height: 10),
                ElevatedButton(
                  onPressed: () async {
                    final sum = h + a + t;
                    if (sum <= 0) return;
                    setState(() {
                      _pctHisse = (h / sum) * 100;
                      _pctAltin = (a / sum) * 100;
                      _pctTahvil = (t / sum) * 100;
                    });
                    await _saveAll();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Kaydet'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _allocSlider(String label, double val, Color color, ValueChanged<double> onChanged) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13, color: Colors.white70)),
            Text('%${val.round()}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
        Slider(value: val, min: 0, max: 100, divisions: 20, activeColor: color, onChanged: onChanged),
      ],
    );
  }

  void _openProjectionSheet() {
    final ageCtrl = TextEditingController(text: '$_currentAge');
    final dayCtrl = TextEditingController(text: '$_paymentDay');
    double ret = _expectedAnnualReturnPct;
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
              const Text('Emeklilik Projeksiyonu Ayarları', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              TextField(controller: ageCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Mevcut Yaşınız')),
              const SizedBox(height: 10),
              TextField(controller: dayCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Aylık Ödeme Günü (1-28)')),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Tahmini Yıllık Getiri', style: TextStyle(fontSize: 13, color: Colors.white70)),
                  Text('%${ret.round()}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                ],
              ),
              Slider(value: ret, min: 5, max: 60, divisions: 55, activeColor: BefasimColors.mint, onChanged: (v) => setModalState(() => ret = v)),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () async {
                  setState(() {
                    _currentAge = (int.tryParse(ageCtrl.text) ?? _currentAge).clamp(18, 56);
                    _paymentDay = (int.tryParse(dayCtrl.text) ?? _paymentDay).clamp(1, 28);
                    _expectedAnnualReturnPct = ret;
                  });
                  await _saveAll();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Kaydet'),
              ),
            ],
          ),
        ),
      ),
    );
  }


  void _openRightsLogSheet() {
    final fromCtrl = TextEditingController();
    final toCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1A1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final used = RightsLogStore.usedThisYear(_rightsLogs);
          final left = (12 - used).clamp(0, 12);
          final daysLeft = RightsLogStore.daysUntilReset();
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Gerçek 12-Hak Günlüğü', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      Text('$left / 12 Hak', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text('1 Ocak yenilemesine $daysLeft gün kaldı.', style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: fromCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Çıkılan Fon', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: toCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Girilen Fon', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Kısa not (opsiyonel)', isDense: true)),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () async {
                      if (fromCtrl.text.trim().isEmpty || toCtrl.text.trim().isEmpty) return;
                      final today = DateTime.now().toIso8601String().substring(0, 10);
                      await RightsLogStore.add(fromCode: fromCtrl.text, toCode: toCtrl.text, dateIso: today, note: noteCtrl.text);
                      fromCtrl.clear();
                      toCtrl.clear();
                      noteCtrl.clear();
                      final fresh = await RightsLogStore.load();
                      if (mounted) setState(() => _rightsLogs = fresh);
                      setModalState(() {});
                    },
                    child: const Text('Değişikliği Kaydet'),
                  ),
                  const SizedBox(height: 14),
                  if (_rightsLogs.isEmpty)
                    const Text('Henüz gerçek fon değişim kaydı eklemedin.', style: TextStyle(fontSize: 12, color: Colors.white54))
                  else
                    ..._rightsLogs.take(8).map(
                      (e) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${e.fromCode} → ${e.toCode}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: BefasimColors.mint)),
                        subtitle: Text('${e.dateIso}${e.note.isNotEmpty ? ' · ${e.note}' : ''}', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: BefasimColors.coral),
                          onPressed: () async {
                            await RightsLogStore.delete(e.id);
                            final fresh = await RightsLogStore.load();
                            if (mounted) setState(() => _rightsLogs = fresh);
                            setModalState(() {});
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalBalance = _ownBalance + _stateContrib;
    final vestRate = _exitResult != null ? _exitResult!.vestRatePct / 100.0 : _calcVestRateLocal();
    final vestedPct = (vestRate * 100).round();
    final targetYear = DateTime.now().year + math.max(0, 56 - _currentAge);
    final projTotal = _calcProjectionAt56();
    final bars = _projectionBars();
    final maxBar = bars.reduce(math.max);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
      children: [
        if (_updateApkUrl != null) ...[
          GlassCard(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onTap: () async {
              final uri = Uri.tryParse(_updateApkUrl!);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: BefasimColors.mint.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.system_update_rounded, size: 17, color: BefasimColors.mint),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Yeni sürüm hazır ($_updateTag)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                      const Text('İndirip kurmak için dokun', style: TextStyle(fontSize: 10.5, color: Colors.white60)),
                    ],
                  ),
                ),
                const Icon(Icons.download_rounded, color: BefasimColors.mint, size: 19),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // 0. MOTİVASYON KARTI (Otomatik değişir)
        Builder(
          builder: (_) {
            final item = MotivationGenerator.at(_motivationIndex);
            return GlassCard(
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: BefasimColors.emerald.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: BefasimColors.mint.withOpacity(0.28)),
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, size: 17, color: BefasimColors.mint),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
                      transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
                      child: Column(
                        key: ValueKey(_motivationIndex),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.tag,
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: BefasimColors.mint,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.text,
                            style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 10),

        // 1. HERO GLASS CARD (#5 exact position)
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
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: BefasimColors.emerald.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: BefasimColors.mint.withOpacity(0.38)),
                    ),
                    child: const Text('+%20 Katkı', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: BefasimColors.mint)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fmtTL(totalBalance),
                          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _exitResult != null
                              ? 'Net Çıkış: ${_fmtTL(_exitResult!.netPayoutTry)}'
                              : 'Bilgilerini girmek için + Katkı Payı Ekle',
                          style: const TextStyle(fontSize: 12, color: BefasimColors.mint, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  // Sağ üst mini yükselen eğri (#5 exact visual)
                  Expanded(
                    flex: 4,
                    child: SizedBox(
                      height: 56,
                      child: LineChart(
                        LineChartData(
                          minY: bars.every((v) => v == 0) ? -1 : null,
                          maxY: bars.every((v) => v == 0) ? 1 : null,
                          gridData: const FlGridData(show: false),
                          titlesData: const FlTitlesData(show: false),
                          borderData: FlBorderData(show: false),
                          lineTouchData: const LineTouchData(enabled: false),
                          lineBarsData: [
                            LineChartBarData(
                              isCurved: true,
                              color: BefasimColors.mint,
                              barWidth: 2.5,
                              dotData: FlDotData(
                                show: true,
                                checkToShowDot: (spot, _) => spot.x == 4,
                                getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                                  radius: 4,
                                  color: BefasimColors.mint,
                                  strokeWidth: 2,
                                  strokeColor: Colors.white,
                                ),
                              ),
                              belowBarData: BarAreaData(
                                show: true,
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [BefasimColors.mint.withOpacity(0.32), BefasimColors.mint.withOpacity(0.0)],
                                ),
                              ),
                              spots: [
                                for (var i = 0; i < bars.length; i++) FlSpot(i.toDouble(), bars[i]),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Devlet Katkısı: ${_fmtTL(_stateContrib)} dahil', style: const TextStyle(fontSize: 12, color: Colors.white60)),
                  const SizedBox(width: 8),
                  if (_exitResult != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: BefasimColors.amber.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('Stopaj %${_exitResult!.stopajRatePct}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: BefasimColors.amber)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  GlassPillButton(
                    label: 'Katkı Payı Ekle',
                    icon: Icons.add_rounded,
                    primary: true,
                    onPressed: _openContributionSheet,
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

        // 2. ROW 1 BENTO: Fon Dağılımı (Donut) + Devlet Katkısı
        Row(
          children: [
            Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                onTap: _openAllocationSheet,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Fon Dağılımı', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        SizedBox(
                          width: 62,
                          height: 62,
                          child: PieChart(
                            PieChartData(
                              sectionsSpace: 2,
                              centerSpaceRadius: 19,
                              sections: [
                                PieChartSectionData(value: _pctHisse, color: BefasimColors.mint, radius: 10, showTitle: false),
                                PieChartSectionData(value: _pctAltin, color: BefasimColors.amber, radius: 10, showTitle: false),
                                PieChartSectionData(value: _pctTahvil, color: BefasimColors.teal, radius: 10, showTitle: false),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _legendDot(BefasimColors.mint, 'Hisse: %${_pctHisse.round()}'),
                              const SizedBox(height: 4),
                              _legendDot(BefasimColors.amber, 'Altın: %${_pctAltin.round()}'),
                              const SizedBox(height: 4),
                              _legendDot(BefasimColors.teal, 'Diğer: %${_pctTahvil.round()}'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                onTap: _openContributionSheet,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Devlet Katkısı', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: BefasimColors.emerald.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('+%20', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: BefasimColors.mint)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(_fmtTL(_exitResult?.vestedStateContribTry ?? _stateContrib), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: vestRate,
                        minHeight: 7,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation<Color>(BefasimColors.mint),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('Hak Ediş: %$vestedPct', style: const TextStyle(fontSize: 11, color: Colors.white60)),
                    const SizedBox(height: 6),
                    Builder(
                      builder: (_) {
                        final is2027 = DateTime.now().year >= 2027;
                        final capContrib = is2027 ? 515592.0 : 396360.0;
                        final capState = is2027 ? 103118.4 : 79272.0;
                        final estAnnual = _paidThisYear > 0 ? _paidThisYear : (_monthlyPayment * 12.0);
                        final fill = (estAnnual / capContrib).clamp(0.0, 1.0);
                        return Text(
                          '${DateTime.now().year} Tavan: %${(fill * 100).round()} · Max ₺${fmtDotInt(capState.round())}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.5, color: BefasimColors.mint),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // 3. ROW 2 BENTO: Aylık Ödeme + Emeklilik Projeksiyonu
        Row(
          children: [
            Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                onTap: _openProjectionSheet,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Aylık Ödeme', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        SizedBox(
                          height: 24,
                          child: Switch(
                            value: _autoPay,
                            activeColor: BefasimColors.mint,
                            onChanged: (v) async {
                              setState(() => _autoPay = v);
                              await _saveAll();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(_fmtTL(_monthlyPayment), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                      'Her ayın $_paymentDay. günü · ${_autoPay ? 'Otomatik' : 'Manuel'}',
                      style: const TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                onTap: _openProjectionSheet,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Emeklilik Tahmini', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_fmtCompactTL(projTotal), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                              const Text('Tahmini', style: TextStyle(fontSize: 10, color: Colors.white54)),
                              const SizedBox(height: 2),
                              Text('Yaş 56 · $targetYear', style: const TextStyle(fontSize: 10, color: BefasimColors.mint)),
                            ],
                          ),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: List.generate(bars.length, (i) {
                            final h = (maxBar > 0 ? (bars[i] / maxBar) : 0.2) * 34 + 6;
                            final barColor = i < 2 ? BefasimColors.teal : (i < 4 ? BefasimColors.mint : BefasimColors.amber);
                            return Container(
                              width: 6,
                              height: h,
                              margin: const EdgeInsets.only(left: 3),
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // 3.4 Çıkış Zamanı & Hak Ediş Karşılaştırıcısı
        GlassCard(
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ExitCompareScreen(
                  ownBalance: _ownBalance,
                  ownPrincipal: _ownPrincipal,
                  stateContrib: _stateContrib,
                  yearsInSystem: _yearsInSystem,
                  currentAge: _currentAge,
                  age56: _age56,
                ),
              ),
            );
          },
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: BefasimColors.amber.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.balance_rounded, size: 18, color: BefasimColors.amber),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Çıkış & Hak Ediş Karşılaştırması', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    Text('Bugün / 3Y / 6Y / 10Y / 56 yaş farkını gör', style: TextStyle(fontSize: 10, color: Colors.white54)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white38, size: 20),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 3.5 Gerçek 12-Hak Takvimi & İşlem Günlüğü
        Builder(
          builder: (_) {
            final used = RightsLogStore.usedThisYear(_rightsLogs);
            final left = (12 - used).clamp(0, 12);
            final daysLeft = RightsLogStore.daysUntilReset();
            return GlassCard(
              radius: 20,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              onTap: _openRightsLogSheet,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: BefasimColors.emerald.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(Icons.calendar_month_rounded, size: 19, color: BefasimColors.mint),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Gerçek 12-Hak Günlüğü', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        Text('1 Ocak yenilemesine $daysLeft gün · Kayıt eklemek için dokun', style: const TextStyle(fontSize: 10.5, color: Colors.white54)),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: BefasimColors.mint.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: BefasimColors.mint.withOpacity(0.4)),
                    ),
                    child: Text('$left / 12', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),

        // 4. BOTTOM CARD: Kategori Liderleri (12 Metrik) + AI'a Sor + SPK Notu
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Kategori Liderleri', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                        SizedBox(height: 1),
                        Text('12 metrik Befasım Puanına göre', style: TextStyle(fontSize: 10.5, color: Colors.white54)),
                      ],
                    ),
                  ),
                  if (_topFunds.isNotEmpty)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        final codes = _topFunds.map((f) => '${f.code} (${_bucketLabel(f)}, Puan: ${f.befasimScore?.round() ?? 0}/100)').join(', ');
                        final prompt = 'Ana sayfadaki kategori lideri BEFAS fonlarını objektif olarak değerlendir: $codes. Her birinin neden yüksek puan almış olabileceğini, risk ve düşüş hassasiyetini ve hangi yatırımcı profiline uygun olabileceğini açıkla. Yatırım tavsiyesi vermeden yalnızca veriye dayalı özetle.';
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AiScreen(api: widget.api, asPage: true, autoPrompt: prompt),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: BefasimColors.emerald.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: BefasimColors.mint.withOpacity(0.35)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.auto_awesome_rounded, size: 13, color: BefasimColors.mint),
                            SizedBox(width: 4),
                            Text("AI'a Sor", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: BefasimColors.mint)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  if (_loadingTopFunds && _topFunds.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator(color: BefasimColors.mint)),
                    );
                  }
                  final items = _topFunds;
                  if (items.isEmpty) {
                    return const Text('Canlı fon listesi yükleniyor veya henüz veri yok.', style: TextStyle(fontSize: 12, color: Colors.white54));
                  }
                  return Column(
                    children: items.map((f) {
                      final r = f.ret365dPct ?? f.ret30dPct;
                      final col = (r ?? 0) >= 0 ? BefasimColors.mint : BefasimColors.coral;
                      final bucket = _bucketLabel(f);
                      final bucketColor = bucket == 'ALTIN'
                          ? BefasimColors.amber
                          : (bucket == 'HİSSE' ? BefasimColors.mint : BefasimColors.teal);
                      final scoreVal = f.befasimScore != null ? f.befasimScore!.round() : null;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => FundDetailScreen(api: widget.api, fundCode: f.code, initialName: f.name),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.05),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white.withOpacity(0.08)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: bucketColor.withOpacity(0.16),
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(color: bucketColor.withOpacity(0.32)),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        scoreVal != null ? '$scoreVal' : '—',
                                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: bucketColor, height: 1.0),
                                      ),
                                      const Text('/100', style: TextStyle(fontSize: 7.5, color: Colors.white54, fontWeight: FontWeight.w600)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: bucketColor.withOpacity(0.16),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              bucket,
                                              style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: bucketColor, letterSpacing: 0.4),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(f.code, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                                          if (f.riskValue > 0) ...[
                                            const SizedBox(width: 6),
                                            Text('Risk ${f.riskValue}', style: const TextStyle(fontSize: 10, color: Colors.white54)),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      r != null ? '${r >= 0 ? '+' : ''}%${r.toStringAsFixed(1)}' : '—',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: col),
                                    ),
                                    Text(
                                      f.ret365dPct != null ? '1Y' : '30G',
                                      style: const TextStyle(fontSize: 9, color: Colors.white38),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: BefasimColors.amber.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: BefasimColors.amber.withOpacity(0.22)),
                ),
                child: const Text(
                  'Yatırım tavsiyesi değildir · yalnızca gerçek BEFAS verilerine dayalı 12 metrik analizidir.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9.5, color: BefasimColors.amber, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ),
      ],
    );
  }
}
