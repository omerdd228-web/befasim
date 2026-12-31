import 'package:flutter/material.dart';
import '../widgets/glass_ui.dart';

class AlarmsScreen extends StatelessWidget {
  const AlarmsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 108),
      child: Center(
        child: GlassCard(
          glow: true,
          radius: 26,
          padding: const EdgeInsets.all(24),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.notifications_active_outlined, size: 42, color: BefasimColors.mint),
              SizedBox(height: 14),
              Text('Koşullu Alarmlar', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              SizedBox(height: 8),
              Text(
                'Supabase oturum açma (Auth) ve Firebase Cloud Messaging (FCM) anahtarları bağlandığında özel BEFAS alarmlarınız gerçek push bildirim olarak çalışacaktır.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60, fontSize: 13, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
