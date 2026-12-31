import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/api_client.dart';
import 'services/push_service.dart';
import 'widgets/glass_ui.dart';
import 'screens/dashboard_screen.dart';
import 'screens/simulator_screen.dart';
import 'screens/explore_screen.dart';
import 'screens/ai_screen.dart';
import 'screens/alarms_screen.dart';
import 'screens/onboarding_guide_sheet.dart';

void main() {
  runApp(const BefasimApp());
}

class BefasimApp extends StatelessWidget {
  const BefasimApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: 'Befasım',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        scaffoldBackgroundColor: BefasimColors.bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: BefasimColors.emerald,
          brightness: Brightness.dark,
          surface: const Color(0xFF0E171B),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.black.withOpacity(0.28),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0x1FFFFFFF)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0x1FFFFFFF)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: BefasimColors.mint, width: 1.4),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: BefasimColors.emerald,
            foregroundColor: const Color(0xFF022C22),
            minimumSize: const Size.fromHeight(48),
            textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          ),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _api = ApiClient();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    PushService.init(_api);
    _maybeShowFirstRunGuide();
  }

  Future<void> _maybeShowFirstRunGuide() async {
    final sp = await SharedPreferences.getInstance();
    final seen = sp.getBool('has_seen_guide_v1') ?? false;
    if (!seen && mounted) {
      await sp.setBool('has_seen_guide_v1', true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) OnboardingGuideSheet.show(context);
      });
    }
  }

  void _goToTab(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(api: _api, onOpenSimulator: () => _goToTab(1)),
      SimulatorScreen(api: _api),
      ExploreScreen(api: _api),
      AiScreen(api: _api),
      AlarmsScreen(api: _api),
    ];

    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        appBar: AppBar(
          title: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset('assets/icon/app_icon.png', width: 34, height: 34),
              ),
              const SizedBox(width: 10),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Befasım', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                  Text('Emeklilik & BEFAS', style: TextStyle(fontSize: 11, color: Colors.white54)),
                ],
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => OnboardingGuideSheet.show(context),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: BefasimColors.emerald.withOpacity(0.18),
                    border: Border.all(color: BefasimColors.mint.withOpacity(0.45)),
                  ),
                  child: const Center(
                    child: Text(
                      '?',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: BefasimColors.mint,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: () => _goToTab(2),
              icon: const Icon(Icons.search, color: Colors.white70),
            ),
            IconButton(
              onPressed: () => _goToTab(4),
              icon: const Icon(Icons.notifications_outlined, color: Colors.white70),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: IndexedStack(index: _index, children: pages),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  height: 68,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    color: const Color(0xAA101B1F),
                    border: Border.all(color: Colors.white.withOpacity(0.14), width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.45),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _navItem(0, Icons.home_rounded, 'Ana Sayfa'),
                      _navItem(1, Icons.swap_horiz_rounded, 'Simülatör'),
                      _navItem(2, Icons.explore_rounded, 'Keşfet'),
                      _navItem(3, Icons.auto_awesome_rounded, 'Befasım AI'),
                      _navItem(4, Icons.notifications_rounded, 'Alarmlar'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem(int idx, IconData icon, String label) {
    final active = _index == idx;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _goToTab(idx),
      child: AnimatedContainer(
        duration: Duration.zero,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: active ? BefasimColors.emerald.withOpacity(0.18) : Colors.transparent,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: active ? BefasimColors.mint : Colors.white54),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 9.0,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? BefasimColors.mint : Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
