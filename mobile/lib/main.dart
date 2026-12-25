import 'package:flutter/material.dart';
import 'services/api_client.dart';
import 'screens/dashboard_screen.dart';
import 'screens/simulator_screen.dart';
import 'screens/explore_screen.dart';
import 'screens/alarms_screen.dart';

void main() {
  runApp(const OnikiHakApp());
}

class OnikiHakApp extends StatelessWidget {
  const OnikiHakApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Befasım',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF10B981),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0F172A),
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
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(api: _api),
      SimulatorScreen(api: _api),
      ExploreScreen(api: _api),
      const AlarmsScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Befasım · BEFAS'),
        backgroundColor: const Color(0xFF0F172A),
      ),
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Kokpit'),
          NavigationDestination(icon: Icon(Icons.swap_horiz), label: 'Simülatör'),
          NavigationDestination(icon: Icon(Icons.explore_outlined), label: 'Keşfet'),
          NavigationDestination(icon: Icon(Icons.notifications_outlined), label: 'Alarmlar'),
        ],
      ),
    );
  }
}
