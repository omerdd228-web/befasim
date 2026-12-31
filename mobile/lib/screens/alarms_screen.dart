import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../widgets/glass_ui.dart';
import 'fund_detail_screen.dart';

class AlarmsScreen extends StatefulWidget {
  final ApiClient api;
  const AlarmsScreen({super.key, required this.api});

  @override
  State<AlarmsScreen> createState() => _AlarmsScreenState();
}

class _AlarmsScreenState extends State<AlarmsScreen> {
  String? _userId;
  List<AlertRule> _alerts = [];
  Map<String, Fund> _fundMap = {};
  bool _loading = true;
  bool _weeklyDigestEnabled = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((sp) { if (mounted) setState(() => _weeklyDigestEnabled = sp.getBool('weeklyDigestEnabled') ?? false); });
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _userId ??= await widget.api.getOrCreateDeviceId();
      final cachedFunds = await widget.api.getCachedFunds();
      if (cachedFunds.isNotEmpty) {
        _fundMap = {for (final f in cachedFunds) f.code: f};
      }
      final list = await widget.api.fetchAlerts(_userId!);
      if (!mounted) return;
      setState(() {
        _alerts = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  String _condLabel(String type, double val) {
    switch (type) {
      case 'rise_30d':
        return '30G getiri +%${val.toStringAsFixed(1)} üstüne çıkarsa';
      case 'drop_30d':
        return '30G getiri -%${val.toStringAsFixed(1)} altına düşerse';
      case 'rank_outside':
        return 'Kategori ilk %${val.toStringAsFixed(0)} dışına çıkarsa';
      default:
        return '$type (${val.toStringAsFixed(1)})';
    }
  }

  bool _isTriggered(AlertRule a, Fund? f) {
    if (f == null) return false;
    if (a.conditionType == 'rise_30d' && f.ret30dPct != null) {
      return f.ret30dPct! >= a.thresholdValue;
    }
    if (a.conditionType == 'drop_30d' && f.ret30dPct != null) {
      return f.ret30dPct! <= -a.thresholdValue;
    }
    if (a.conditionType == 'rank_outside' && f.categoryRankPct != null) {
      return f.categoryRankPct! > a.thresholdValue;
    }
    return false;
  }

  void _openCreateSheet() {
    final codeCtrl = TextEditingController();
    final threshCtrl = TextEditingController(text: '5');
    String cond = 'drop_30d';
    int minRights = 1;
    String? err;
    bool saving = false;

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
                const Text('Yeni BEFAS Alarmı', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text('Kuralın Supabase hesabına gerçek olarak kaydedilir.', style: TextStyle(fontSize: 12, color: Colors.white54)),
                const SizedBox(height: 14),
                TextField(
                  controller: codeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Fon Kodu (ör. AFT, TI1, GAF)',
                    prefixIcon: Icon(Icons.tag_rounded, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Alarm Koşulu', style: TextStyle(fontSize: 12, color: Colors.white70)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _condChip('drop_30d', '30G Düşüş', cond, (v) => setModalState(() => cond = v)),
                    _condChip('rise_30d', '30G Yükseliş', cond, (v) => setModalState(() => cond = v)),
                    _condChip('rank_outside', 'Sıra Kaybı', cond, (v) => setModalState(() => cond = v)),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: threshCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: cond == 'rank_outside' ? 'İlk % sınırı (ör. 25)' : 'Eşik Yüzde (%) (ör. 5)',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('En az kalan hak (12-hak)', style: TextStyle(fontSize: 12, color: Colors.white70)),
                    Text('$minRights hak', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: BefasimColors.mint)),
                  ],
                ),
                Slider(
                  value: minRights.toDouble(),
                  min: 0,
                  max: 12,
                  divisions: 12,
                  activeColor: BefasimColors.mint,
                  onChanged: (v) => setModalState(() => minRights = v.round()),
                ),
                if (err != null) ...[
                  Text(err!, style: const TextStyle(color: BefasimColors.coral, fontSize: 12)),
                  const SizedBox(height: 8),
                ],
                ElevatedButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final code = codeCtrl.text.trim().toUpperCase();
                          final th = double.tryParse(threshCtrl.text.replaceAll(',', '.')) ?? 0;
                          if (code.length < 2) {
                            setModalState(() => err = 'Lütfen geçerli bir fon kodu gir.');
                            return;
                          }
                          if (th <= 0 || th > 100) {
                            setModalState(() => err = 'Eşik değer 1 ile 100 arasında olmalı.');
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            err = null;
                          });
                          try {
                            _userId ??= await widget.api.getOrCreateDeviceId();
                            await widget.api.createAlert(
                              userId: _userId!,
                              fundCode: code,
                              conditionType: cond,
                              thresholdValue: th,
                              requireMinRights: minRights,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            await _loadAll();
                          } catch (e) {
                            setModalState(() {
                              saving = false;
                              err = e.toString().replaceFirst('Exception: ', '');
                            });
                          }
                        },
                  child: saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Alarmı Kaydet'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _condChip(String val, String label, String current, ValueChanged<String> onTap) {
    final active = val == current;
    return GestureDetector(
      onTap: () => onTap(val),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: active ? BefasimColors.emerald.withOpacity(0.26) : Colors.white.withOpacity(0.06),
          border: Border.all(
            color: active ? BefasimColors.mint.withOpacity(0.7) : Colors.white.withOpacity(0.14),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: active ? BefasimColors.mint : Colors.white70,
          ),
        ),
      ),
    );
  }

  Future<void> _deleteAlert(AlertRule a) async {
    try {
      await widget.api.deleteAlert(a.id);
      if (!mounted) return;
      setState(() => _alerts.removeWhere((x) => x.id == a.id));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Silinemedi: $e'), backgroundColor: BefasimColors.coral),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: BefasimColors.mint,
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
        children: [
          GlassCard(
            glow: true,
            radius: 20,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.notifications_active_rounded, color: BefasimColors.mint, size: 26),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Koşullu BEFAS Alarmları', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                      Text('Supabase ile senkron · canlı kontrol', style: TextStyle(fontSize: 11, color: Colors.white60)),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _openCreateSheet,
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Ekle'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(86, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GlassCard(
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: BefasimColors.teal.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.summarize_rounded, size: 18, color: BefasimColors.mint),
                ),
                const SizedBox(width: 11),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Haftalık Özet Bildirimi', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      Text('Her Cuma 20:00 sakin piyasa özeti', style: TextStyle(fontSize: 10.5, color: Colors.white54)),
                    ],
                  ),
                ),
                Switch(
                  value: _weeklyDigestEnabled,
                  activeColor: BefasimColors.mint,
                  onChanged: (v) async {
                    setState(() => _weeklyDigestEnabled = v);
                    final sp = await SharedPreferences.getInstance();
                    await sp.setBool('weeklyDigestEnabled', v);
                    try {
                      _userId ??= await widget.api.getOrCreateDeviceId();
                      await widget.api.setWeeklyDigestPref(userId: _userId!, enabled: v);
                    } catch (_) {}
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator(color: BefasimColors.mint)),
            )
          else if (_error != null)
            GlassCard(
              radius: 18,
              padding: const EdgeInsets.all(16),
              child: Text(_error!, style: const TextStyle(color: BefasimColors.coral, fontSize: 13)),
            )
          else if (_alerts.isEmpty)
            GlassCard(
              radius: 20,
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  const Icon(Icons.notifications_none_rounded, size: 38, color: Colors.white38),
                  const SizedBox(height: 10),
                  const Text('Henüz aktif alarmın yok', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text(
                    'İzlediğin fonlar belirli bir düşüş, yükseliş veya sıra kaybı yaşadığında burada anında görebilirsin.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.white54, height: 1.45),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      GlassPillButton(
                        label: 'İlk Alarmı Kur',
                        icon: Icons.add_alert_rounded,
                        primary: true,
                        onPressed: _openCreateSheet,
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            ..._alerts.map((a) {
              final f = _fundMap[a.fundCode];
              final triggered = _isTriggered(a, f);
              final statusColor = triggered ? BefasimColors.amber : BefasimColors.mint;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  radius: 18,
                  padding: const EdgeInsets.all(14),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FundDetailScreen(
                          api: widget.api,
                          fundCode: a.fundCode,
                          initialName: f?.name ?? a.fundCode,
                        ),
                      ),
                    );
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
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: BefasimColors.emerald.withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: BefasimColors.mint.withOpacity(0.4)),
                                  ),
                                  child: Text(
                                    a.fundCode,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: BefasimColors.mint),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: statusColor.withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: statusColor.withOpacity(0.45)),
                                  ),
                                  child: Text(
                                    triggered ? 'Tetiklendi!' : 'İzleniyor',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: statusColor),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(_condLabel(a.conditionType, a.thresholdValue), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 3),
                            Text(
                              f != null && f.ret30dPct != null
                                  ? 'Şu an 30G: ${f.ret30dPct! >= 0 ? '+' : ''}%${f.ret30dPct!.toStringAsFixed(1)} · En az ${a.requireMinRights} hak'
                                  : 'En az ${a.requireMinRights} kalan hak şartı',
                              style: const TextStyle(fontSize: 11, color: Colors.white54),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _deleteAlert(a),
                        icon: const Icon(Icons.delete_outline_rounded, color: BefasimColors.coral, size: 21),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
