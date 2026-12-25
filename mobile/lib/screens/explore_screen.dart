import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';

class ExploreScreen extends StatefulWidget {
  final ApiClient api;
  const ExploreScreen({super.key, required this.api});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _searchCtrl = TextEditingController();
  late Future<List<Fund>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.fetchFunds();
  }

  void _reload() {
    setState(() {
      _future = widget.api.fetchFunds(query: _searchCtrl.text);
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
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: const InputDecoration(
                    hintText: 'BEFAS fon kodu veya adı...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _reload(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(onPressed: _reload, icon: const Icon(Icons.search)),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Fund>>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text('Bağlantı hatası: ${snap.error}', textAlign: TextAlign.center),
                  ),
                );
              }
              final items = snap.data ?? [];
              if (items.isEmpty) {
                return const Center(child: Text('Veritabanında henüz fon kaydı yok.'));
              }
              return ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final f = items[i];
                  return Card(
                    child: ListTile(
                      title: Text('${f.code} — ${f.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${f.category} · Risk ${f.riskValue}/7 · Satış T+${f.sellValorDays} / Alış T+${f.buyValorDays}'),
                      trailing: Text(
                        f.ret365dPct != null ? '%${f.ret365dPct!.toStringAsFixed(1)}' : '—',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF34D399)),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
