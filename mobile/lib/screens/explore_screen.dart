import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/favorites_store.dart';
import '../widgets/glass_ui.dart';
import 'fund_detail_screen.dart';
import 'compare_screen.dart';

class ExploreScreen extends StatefulWidget {
  final ApiClient api;
  const ExploreScreen({super.key, required this.api});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _searchCtrl = TextEditingController();
  final _categories = const [
    'Tümü',
    '★ Favoriler',
    'Altın',
    'Hisse',
    'Yabancı',
    'Dış Borçlanma',
    'Para Piyasası',
    'Katılım',
    'Değişken',
  ];
  String _selectedCategory = 'Tümü';
  String _sortMode = 'score'; // 'score' | 'category_score' | 'ret_365d'

  // Tüm gerçek BEFAS fonları RAM'de tutulur; kategori/sıralama/arama 0 ms'de anında filtrelenir.
  List<Fund> _allFunds = [];
  List<Fund> _visibleFunds = [];
  Set<String> _favs = {};
  bool _loading = true;
  bool _showCompanies = false;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initInstant();
  }

  Future<void> _initInstant() async {
    _favs = await FavoritesStore.load();
    final cached = await widget.api.getCachedFunds();
    if (mounted && cached.isNotEmpty) {
      _allFunds = cached;
      _loading = false;
      _applyLocalFilter();
    }
    await _refreshFromServer(showSpinner: cached.isEmpty);
  }

  Future<void> _refreshFromServer({bool showSpinner = false}) async {
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else if (mounted) {
      setState(() => _refreshing = true);
    }
    try {
      final fresh = await widget.api.fetchFunds(sort: 'score');
      if (!mounted) return;
      _allFunds = fresh;
      _loading = false;
      _refreshing = false;
      _error = null;
      _applyLocalFilter();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        if (_allFunds.isEmpty) _error = e.toString();
      });
    }
  }

  /// Kategori, arama ve sıralama işlemlerini sıfır gecikmeyle (0 ms) RAM'de yapar.
  void _applyLocalFilter() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _allFunds.where((f) {
      if (_selectedCategory == '★ Favoriler') {
        if (!_favs.contains(f.code.toUpperCase())) return false;
      } else if (_selectedCategory != 'Tümü' && f.category != _selectedCategory) {
        return false;
      }
      if (q.isNotEmpty) {
        final matchCode = f.code.toLowerCase().contains(q);
        final matchName = f.name.toLowerCase().contains(q);
        if (!matchCode && !matchName) return false;
      }
      return true;
    }).toList();

    if (_sortMode == 'score') {
      filtered.sort((a, b) {
        final sa = a.befasimScore ?? -1.0;
        final sb = b.befasimScore ?? -1.0;
        final cmp = sb.compareTo(sa);
        if (cmp != 0) return cmp;
        return (b.ret365dPct ?? -9999.0).compareTo(a.ret365dPct ?? -9999.0);
      });
    } else if (_sortMode == 'category_score') {
      filtered.sort((a, b) {
        final sa = a.categoryScore ?? -1.0;
        final sb = b.categoryScore ?? -1.0;
        final cmp = sb.compareTo(sa);
        if (cmp != 0) return cmp;
        return (b.befasimScore ?? -1.0).compareTo(a.befasimScore ?? -1.0);
      });
    } else if (_sortMode == 'ret_30d') {
      filtered.sort((a, b) => (b.ret30dPct ?? -9999.0).compareTo(a.ret30dPct ?? -9999.0));
    } else if (_sortMode == 'ret_90d') {
      filtered.sort((a, b) => (b.ret90dPct ?? -9999.0).compareTo(a.ret90dPct ?? -9999.0));
    } else if (_sortMode == 'ret_3y') {
      filtered.sort((a, b) => (b.ret3yPct ?? -9999.0).compareTo(a.ret3yPct ?? -9999.0));
    } else if (_sortMode == 'ret_5y') {
      filtered.sort((a, b) => (b.ret5yPct ?? -9999.0).compareTo(a.ret5yPct ?? -9999.0));
    } else if (_sortMode == 'low_risk') {
      filtered.sort((a, b) {
        final ra = a.riskValue > 0 ? a.riskValue : 99;
        final rb = b.riskValue > 0 ? b.riskValue : 99;
        final cmp = ra.compareTo(rb);
        if (cmp != 0) return cmp;
        return (b.befasimScore ?? -1.0).compareTo(a.befasimScore ?? -1.0);
      });
    } else {
      filtered.sort((a, b) => (b.ret365dPct ?? -9999.0).compareTo(a.ret365dPct ?? -9999.0));
    }

    setState(() {
      _visibleFunds = filtered;
    });
  }

  Color _scoreColor(double score) {
    if (score >= 75) return BefasimColors.mint;
    if (score >= 55) return BefasimColors.teal;
    if (score >= 38) return BefasimColors.amber;
    return BefasimColors.coral;
  }

  List<Map<String, dynamic>> _buildCompanyStats() {
    final map = <String, List<Fund>>{};
    for (final f in _allFunds) {
      final key = f.companyName.trim().isEmpty ? 'Diğer' : f.companyName.trim();
      map.putIfAbsent(key, () => []).add(f);
    }
    final rows = <Map<String, dynamic>>[];
    map.forEach((company, funds) {
      final scored = funds.where((f) => f.befasimScore != null).toList();
      final avgScore = scored.isEmpty
          ? null
          : scored.map((f) => f.befasimScore!).reduce((a, b) => a + b) / scored.length;
      final totalAum = funds.fold<double>(0.0, (acc, f) => acc + (f.totalValue ?? 0.0));
      funds.sort((a, b) => (b.befasimScore ?? -1).compareTo(a.befasimScore ?? -1));
      rows.add({
        'company': company,
        'count': funds.length,
        'avgScore': avgScore,
        'totalAum': totalAum,
        'topFund': funds.first,
      });
    });
    rows.sort((a, b) => ((b['avgScore'] as double?) ?? -1).compareTo((a['avgScore'] as double?) ?? -1));
    return rows;
  }

  Widget _buildCompanyListView() {
    final rows = _buildCompanyStats();
    if (rows.isEmpty) {
      return const Center(child: Text('Şirket verisi henüz yüklenmedi.', style: TextStyle(color: Colors.white54)));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
      itemCount: rows.length,
      itemBuilder: (ctx, i) {
        final r = rows[i];
        final company = r['company'] as String;
        final count = r['count'] as int;
        final avgScore = r['avgScore'] as double?;
        final totalAum = r['totalAum'] as double;
        final topFund = r['topFund'] as Fund;
        final aumText = totalAum >= 1e9
            ? '₺${(totalAum / 1e9).toStringAsFixed(1)} Mr'
            : (totalAum >= 1e6 ? '₺${(totalAum / 1e6).toStringAsFixed(0)} Mn' : '₺${fmtDotInt(totalAum.round())}');

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GlassCard(
            radius: 16,
            padding: const EdgeInsets.all(13),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => FundDetailScreen(api: widget.api, fundCode: topFund.code, initialName: topFund.name),
                ),
              );
            },
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: BefasimColors.emerald.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        avgScore != null ? avgScore.round().toString() : '—',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: BefasimColors.mint, height: 1.0),
                      ),
                      const Text('ort.', style: TextStyle(fontSize: 8, color: Colors.white54)),
                    ],
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(company, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('$count fon · Büyüklük: $aumText', style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
                      Text('En yüksek puan: ${topFund.code}', style: const TextStyle(fontSize: 10, color: BefasimColors.mint, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white38, size: 19),
              ],
            ),
          ),
        );
      },
    );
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
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _showCompanies = false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: !_showCompanies ? BefasimColors.emerald.withOpacity(0.24) : Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: !_showCompanies ? BefasimColors.mint.withOpacity(0.55) : Colors.white12),
                    ),
                    child: Text(
                      'Fonlar',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: !_showCompanies ? BefasimColors.mint : Colors.white60),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _showCompanies = true),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _showCompanies ? BefasimColors.emerald.withOpacity(0.24) : Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _showCompanies ? BefasimColors.mint.withOpacity(0.55) : Colors.white12),
                    ),
                    child: Text(
                      'Şirketler',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _showCompanies ? BefasimColors.mint : Colors.white60),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'BEFAS fon kodu veya adı...',
                    prefixIcon: const Icon(Icons.search, size: 20, color: Colors.white54),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18, color: Colors.white54),
                            onPressed: () {
                              _searchCtrl.clear();
                              _applyLocalFilter();
                            },
                          )
                        : null,
                    isDense: true,
                  ),
                  onChanged: (_) => _applyLocalFilter(),
                  onSubmitted: (_) => _applyLocalFilter(),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => CompareScreen(api: widget.api)),
                  );
                },
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.white.withOpacity(0.06),
                    border: Border.all(color: BefasimColors.amber.withOpacity(0.55)),
                  ),
                  child: const Icon(Icons.compare_arrows_rounded, color: BefasimColors.amber),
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
                  if (_selectedCategory == cat) return;
                  _selectedCategory = cat;
                  _applyLocalFilter();
                },
                child: Container(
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
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            children: [
              const Center(child: Icon(Icons.sort_rounded, size: 15, color: Colors.white54)),
              const SizedBox(width: 8),
              _sortChip('score', 'Genel Puan', Icons.verified_rounded),
              const SizedBox(width: 8),
              _sortChip('category_score', 'Kategori Liderleri', Icons.emoji_events_rounded),
              const SizedBox(width: 8),
              _sortChip('ret_30d', '30G', Icons.bolt_rounded),
              const SizedBox(width: 8),
              _sortChip('ret_90d', '90G', Icons.show_chart_rounded),
              const SizedBox(width: 8),
              _sortChip('ret_365d', '1Y', Icons.trending_up_rounded),
              const SizedBox(width: 8),
              _sortChip('ret_3y', '3Y', Icons.timeline_rounded),
              const SizedBox(width: 8),
              _sortChip('ret_5y', '5Y', Icons.auto_graph_rounded),
              const SizedBox(width: 8),
              _sortChip('low_risk', 'Düşük Risk', Icons.shield_outlined),
              const SizedBox(width: 10),
              Center(
                child: Text(
                  _refreshing ? 'güncelleniyor…' : '${_visibleFunds.length} fon',
                  style: const TextStyle(fontSize: 10.5, color: Colors.white38),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _showCompanies
              ? _buildCompanyListView()
              : RefreshIndicator(
            color: BefasimColors.mint,
            onRefresh: () => _refreshFromServer(showSpinner: false),
            child: _buildList(),
          ),
        ),
      ],
    );
  }

  Widget _buildList() {
    if (_loading && _visibleFunds.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: BefasimColors.mint));
    }
    if (_error != null && _visibleFunds.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Bağlantı hatası: $_error',
            textAlign: TextAlign.center,
            style: const TextStyle(color: BefasimColors.coral),
          ),
        ),
      );
    }
    if (_visibleFunds.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _allFunds.isEmpty
                ? 'Henüz fon kaydı yok.\nGitHub → Actions → Günlük BEFAS Veri Senkronizasyonu iş akışını çalıştırarak gerçek fonları çekebilirsiniz.'
                : '"$_selectedCategory" kategorisinde eşleşen fon bulunamadı.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, height: 1.5),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 108),
      itemCount: _visibleFunds.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final f = _visibleFunds[i];
        final double? ret = _sortMode == 'ret_30d'
            ? f.ret30dPct
            : _sortMode == 'ret_90d'
                ? f.ret90dPct
                : _sortMode == 'ret_3y'
                    ? f.ret3yPct
                    : _sortMode == 'ret_5y'
                        ? f.ret5yPct
                        : f.ret365dPct;
        final String retLabel = _sortMode == 'ret_30d'
            ? '30G Getiri'
            : _sortMode == 'ret_90d'
                ? '90G Getiri'
                : _sortMode == 'ret_3y'
                    ? '3Y Getiri'
                    : _sortMode == 'ret_5y'
                        ? '5Y Getiri'
                        : '1Y Getiri';
        final retColor = ret == null
            ? Colors.white54
            : ret >= 0
                ? BefasimColors.mint
                : BefasimColors.coral;
        final shownScore = _sortMode == 'category_score' ? f.categoryScore : f.befasimScore;
        final scColor = shownScore != null ? _scoreColor(shownScore) : Colors.white38;
        final scLabel = _sortMode == 'category_score'
            ? (shownScore != null ? 'Kat ${shownScore.toStringAsFixed(0)}' : '')
            : (shownScore != null ? '${shownScore.toStringAsFixed(0)} · ${f.scoreGrade ?? ''}' : '');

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
                        if (shownScore != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: scColor.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: scColor.withOpacity(0.45)),
                            ),
                            child: Text(
                              scLabel,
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
                  Text(retLabel, style: const TextStyle(fontSize: 10, color: Colors.white38)),
                  const SizedBox(height: 4),
                  GestureDetector(
                    onTap: () async {
                      await FavoritesStore.toggle(f.code);
                      _favs = await FavoritesStore.load();
                      _applyLocalFilter();
                    },
                    child: Icon(
                      _favs.contains(f.code.toUpperCase()) ? Icons.star_rounded : Icons.star_outline_rounded,
                      size: 20,
                      color: _favs.contains(f.code.toUpperCase()) ? BefasimColors.amber : Colors.white38,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sortChip(String mode, String label, IconData icon) {
    final active = _sortMode == mode;
    return GestureDetector(
      onTap: () {
        if (_sortMode == mode) return;
        _sortMode = mode;
        _applyLocalFilter();
      },
      child: Container(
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
