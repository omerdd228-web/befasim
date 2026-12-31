import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'api_client.dart';

class PushService {
  static bool _initialized = false;

  /// Uygulama açılışını yavaşlatmadan arka planda Firebase Push token'ını kaydeder.
  static Future<void> init(ApiClient api) async {
    if (_initialized) return;
    _initialized = true;
    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final userId = await api.getOrCreateDeviceId();
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await api.registerFcmToken(userId: userId, token: token);
      }

      messaging.onTokenRefresh.listen((newToken) async {
        try {
          await api.registerFcmToken(userId: userId, token: newToken);
        } catch (_) {}
      });
    } catch (_) {
      // google-services.json eksikse veya cihazda Play Services yoksa uygulama normal çalışmaya devam eder
    }
  }
}
