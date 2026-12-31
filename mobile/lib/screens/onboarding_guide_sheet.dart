import 'package:flutter/material.dart';
import '../widgets/glass_ui.dart';

class _GuideSlide {
  final IconData icon;
  final Color color;
  final String badge;
  final String title;
  final String body;

  const _GuideSlide({
    required this.icon,
    required this.color,
    required this.badge,
    required this.title,
    required this.body,
  });
}

class OnboardingGuideSheet extends StatefulWidget {
  const OnboardingGuideSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const OnboardingGuideSheet(),
    );
  }

  @override
  State<OnboardingGuideSheet> createState() => _OnboardingGuideSheetState();
}

class _OnboardingGuideSheetState extends State<OnboardingGuideSheet> {
  final _ctrl = PageController();
  int _page = 0;

  static const _slides = <_GuideSlide>[
    _GuideSlide(
      icon: Icons.home_rounded,
      color: BefasimColors.mint,
      badge: '1 / 5 · ANA SAYFA',
      title: 'Kişisel BES Kokpitin',
      body:
          'Toplam birikimini, %20 devlet katkısı tavanını, 12-hak günlüğünü ve Çıkış & Hak Ediş karşılaştırmasını tek ekranda görürsün. En altta da 12 metrik puanına göre kategori liderleri yer alır.',
    ),
    _GuideSlide(
      icon: Icons.explore_rounded,
      color: BefasimColors.amber,
      badge: '2 / 5 · KEŞFET',
      title: 'Tüm Fonlar & Şirket Karnesi',
      body:
          'BEFAS fonlarını Genel Puan, Kategori Liderleri, 30G, 90G, 1Y, 3Y, 5Y ve Düşük Risk ölçütlerine göre anında sırala. Üstteki Şirketler geçişiyle kurucu şirketlerin ortalama puanını kıyasla.',
    ),
    _GuideSlide(
      icon: Icons.swap_horiz_rounded,
      color: BefasimColors.teal,
      badge: '3 / 5 · SİMÜLATÖR',
      title: 'Sanal Portföy & Görselden Aktar',
      body:
          'Gerçek fiyatlarla risksiz sanal portföy dene, valör günlerini hesapla. İstersen BES ekran görüntünü Görselden Aktar ile seçip fonlarını tek dokunuşla aktarabilirsin.',
    ),
    _GuideSlide(
      icon: Icons.auto_awesome_rounded,
      color: BefasimColors.mint,
      badge: '4 / 5 · BEFASIM AI',
      title: 'Veriye Dayalı Fon Yorumu',
      body:
          'İlgilendiğin fonu, iki fon arasındaki farkı veya portföyünün risk yapısını Befasım AI ile sorabilirsin. Ayrıca Fon Detay ve Kıyasla ekranlarında Nominal / Reel (TÜFE) getiri geçişini kullanabilirsin.',
    ),
    _GuideSlide(
      icon: Icons.notifications_active_rounded,
      color: BefasimColors.amber,
      badge: '5 / 5 · ALARMLAR & NOT',
      title: 'Sakin Takip & Önemli Hatırlatma',
      body:
          'Alarmlar sekmesinden düşüş/yükseliş uyarısı ve Cuma 20:00 haftalık özet bildirimini açabilirsin. Bu uygulama yalnızca gerçek BEFAS verilerine dayalı analiz sunar; yatırım tavsiyesi değildir.',
    ),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < _slides.length - 1) {
      _ctrl.nextPage(duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _page == _slides.length - 1;
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: BoxDecoration(
          color: const Color(0xFF0E1A1E),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white.withOpacity(0.14)),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.55), blurRadius: 30, offset: const Offset(0, 12)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Nasıl Kullanılır?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Kapat', style: TextStyle(color: Colors.white54, fontSize: 12.5)),
                ),
              ],
            ),
            SizedBox(
              height: 235,
              child: PageView.builder(
                controller: _ctrl,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) {
                  final s = _slides[i];
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: s.color.withOpacity(0.16),
                          shape: BoxShape.circle,
                          border: Border.all(color: s.color.withOpacity(0.45)),
                        ),
                        child: Icon(s.icon, size: 28, color: s.color),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        s.badge,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: s.color),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.body,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12.5, color: Colors.white70, height: 1.45),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_slides.length, (i) {
                final active = i == _page;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: active ? 20 : 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: active ? BefasimColors.mint : Colors.white24,
                    borderRadius: BorderRadius.circular(6),
                  ),
                );
              }),
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: _next,
              child: Text(isLast ? 'Başlayalım' : 'İleri'),
            ),
          ],
        ),
      ),
    );
  }
}
