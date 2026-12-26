import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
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
  late Future<List<Fund>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchFunds();
  }

  void _reload() {
    setState(() {
      _future = widget.api.fetchFunds(
        category: _selectedCategory,
        query: _searchCtrl.text,
      );
    });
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
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: const InputDecoration(
                    hintText: 'BEFAS fon kodu veya adı...',
                    prefixIcon: Icon(Icons.search, size: 20),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _reload(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: const Color(0xFF022C22)),
                onPressed: _reload,
                icon: const Icon(Icons.search),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final cat = _categories[i];
              final selected = cat == _selectedCategory;
              return ChoiceChip(
                label: Text(cat),
                selected: selected,
                selectedColor: const Color(0xFF10B981),
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? const Color(0xFF022C22) : Colors.white70,
                ),
                onSelected: (_) {
                  _selectedCategory = cat;
                  _reload();
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => _reload(),
            child: FutureBuilder<List<Fund>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('Bağlantı hatası: ${snap.error}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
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
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final f = items[i];
                    final ret = f.ret365dPct;
                    final retColor = ret == null
                        ? Colors.white54
                        : ret >= 0
                            ? const Color(0xFF34D399)
                            : Colors.redAccent;
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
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
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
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
                                            color: const Color(0x2210B981),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            f.code,
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF34D399)),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(f.category, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      f.name,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      'Risk ${f.riskValue}/7 · Satış T+${f.sellValorDays} · Alış T+${f.buyValorDays}',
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
                                  const Icon(Icons.chevron_right, size: 18, color: Colors.white38),
                                ],
                              ),
                            ],
                          ),
                        ),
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
}
