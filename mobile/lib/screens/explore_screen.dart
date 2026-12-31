import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../widgets/glass_ui.dart';
import 'fund_detail_screen.dart';

class ExploreScreen extends StatefulWidget {
  final ApiClient api;
  const ExploreScreen({super.key, required this.api});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _searchCtrl = TextEditingController();
  final _categories = const ['Tümü', 'Altın', 'Hisse', 'Yabancı', 'Dış Borçlanma', 'Para Piyasası', 'Katılım'];
  String _selectedCategory = 'Tümü';
  String _sortMode = 'score'; // 'score' | 'ret_365d'
  late Future<List<Fund>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchFunds(sort: _sortMode);
  }

  void _reload() {
    setState(() {
      _future = widget.api.fetchFunds(
        category: _selectedCategory,
        query: _searchCtrl.text,
        sort: _sortMode,
      );
    });
  }

  Color _scoreColor(double score) {
    if (score >= 75) return BefasimColors.mint;
    if (score >= 55) return BefasimColors.teal;
    if (score >= 38) return BefasimColors.amber;
    return BefasimColors.coral;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: const InputDecoration(
                    hintText: 'BEFAS fon kodu veya adı...',
                    prefixIcon: Icon(Icons.search, size: 20, color: Colors.white54),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _reload(),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _reload,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: BefasimColors.emerald.withOpacity(0.22),
                    border: Border.all(color: BefasimColors.mint.withOpacity(0.5)),
                  ),
                  child: const Icon(Icons.search_rounded, color: BefasimColors.mint),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final cat = _categories[i];
              final selected = cat == _selectedCategory;
              return GestureDetector(
                onTap: () {
                  _selectedCategory = cat;
                  _reload();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    color: selected ? BefasimColors.emerald.withOpacity(0.25) : Colors.white.withOpacity(0.06),
                    border: Border.all(
                      color: selected ? BefasimColors.mint.withOpacity(0.7) : Colors.white.withOpacity(0.12),
                    ),
                  ),
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? BefasimColors.mint : Colors.white70,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              const Icon(Icons.sort_rounded, size: 15, color: Colors.white54),
              const SizedBox(width: 6),
              const Text('Sırala:', style: TextStyle(fontSize: 11, color: Colors.white54)),
              const SizedBox(width: 8),
              _sortChip('score', 'En Yüksek Puanlılar', Icons.verified_rounded),
              const SizedBox(width: 8),
              _sortChip('ret_365d', '1Y Getiri', Icons.trending_up_rounded),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: BefasimColors.mint,
            onRefresh: () async => _reload(),
            child: FutureBuilder<List<Fund>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: BefasimColors.mint));
                }
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Bağlantı hatası: ${snap.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: BefasimColors.coral),
                      ),
                    ),
                  );
                }
                final items = snap.data ?? [];
                if (items.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Henüz fon kaydı yok.\nGitHub → Actions → Günlük BEFAS Veri Senkronizasyonu iş akışını çalıştırarak gerçek fonları çekebilirsiniz.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60, height: 1.5),
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 108),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final f = items[i];
                    final ret = f.ret365dPct;
                    final retColor = ret == null
                        ? Colors.white54
                        : ret >= 0
                            ? BefasimColors.mint
                            : BefasimColors.coral;
                    final score = f.befasimScore;
                    final scColor = score != null ? _scoreColor(score) : Colors.white38;
                    return GlassCard(
                      radius: 20,
                      padding: const EdgeInsets.all(14),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => FundDetailScreen(
                              api: widget.api,
                              fundCode: f.code,
                              initialName: f.name,
                            ),
                          ),
                        );
                      },
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: BefasimColors.emerald.withOpacity(0.18),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: BefasimColors.mint.withOpacity(0.35)),
                                      ),
                                      child: Text(
                                        f.code,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: BefasimColors.mint,
                                        ),
                                      ),
                                    ),
                                    if (score != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: scColor.withOpacity(0.15),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: scColor.withOpacity(0.45)),
                                        ),
                                        child: Text(
                                          '${score.toStringAsFixed(0)} · ${f.scoreGrade ?? ''}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: scColor,
                                          ),
                                        ),
                                      ),
                                    Text(f.category, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                                  ],
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  f.name,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  'Risk ${f.riskValue > 0 ? '${f.riskValue}/7' : '—'} · Satış T+${f.sellValorDays} · Alış T+${f.buyValorDays}',
                                  style: const TextStyle(fontSize: 11, color: Colors.white54),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                ret != null ? '${ret >= 0 ? '+' : ''}%${ret.toStringAsFixed(1)}' : '—',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: retColor),
                              ),
                              const Text('1Y Getiri', style: TextStyle(fontSize: 10, color: Colors.white38)),
                              const SizedBox(height: 8),
                              const Icon(Icons.chevron_right_rounded, size: 18, color: Colors.white38),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _sortChip(String mode, String label, IconData icon) {
    final active = _sortMode == mode;
    return GestureDetector(
      onTap: () {
        if (_sortMode == mode) return;
        _sortMode = mode;
        _reload();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: active ? BefasimColors.mint.withOpacity(0.18) : Colors.white.withOpacity(0.05),
          border: Border.all(
            color: active ? BefasimColors.mint.withOpacity(0.6) : Colors.white.withOpacity(0.12),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: active ? BefasimColors.mint : Colors.white54),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? BefasimColors.mint : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
