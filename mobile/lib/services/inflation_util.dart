import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';

/// Resmi referans: varsayılan TÜİK Kasım 2026 yıllık TÜFE (%30,08).
/// Backend'den (/config/inflation) APK güncellemesi olmadan güncellenebilir.
class InflationUtil {
  static double annualInflationPct = 30.08;
  static String sourceLabel = 'TÜİK Kasım 2026 Yıllık TÜFE: %30,08';

  static const _kRate = 'inflation_rate_pct_v1';
  static const _kLabel = 'inflation_label_v1';

  static Future<void> loadSaved() async {
    final sp = await SharedPreferences.getInstance();
    final savedRate = sp.getDouble(_kRate);
    final savedLabel = sp.getString(_kLabel);
    if (savedRate != null && savedRate > 0) {
      annualInflationPct = savedRate;
    }
    if (savedLabel != null && savedLabel.isNotEmpty) {
      sourceLabel = savedLabel;
    }
  }

  static Future<void> updateFromServer(double ratePct, String? label) async {
    if (ratePct <= 0 || ratePct > 300) return;
    annualInflationPct = ratePct;
    if (label != null && label.trim().isNotEmpty) {
      sourceLabel = label.trim();
    } else {
      sourceLabel = 'Resmi Yıllık TÜFE: %${ratePct.toStringAsFixed(2)}';
    }
    final sp = await SharedPreferences.getInstance();
    await sp.setDouble(_kRate, annualInflationPct);
    await sp.setString(_kLabel, sourceLabel);
  }

  /// Verilen gün sayısı için dönem enflasyonunu bileşik olarak hesaplar.
  static double periodInflationPct(int days) {
    if (days <= 0) return 0;
    final ann = annualInflationPct / 100.0;
    return (math.pow(1.0 + ann, days / 365.0).toDouble() - 1.0) * 100.0;
  }

  /// Fisher denklemi ile nominal getiriyi reel (alım gücü) getiriye çevirir.
  static double? toRealReturnPct(double? nominalPct, int days) {
    if (nominalPct == null) return null;
    final inf = periodInflationPct(days) / 100.0;
    final nom = nominalPct / 100.0;
    return (((1.0 + nom) / (1.0 + inf)) - 1.0) * 100.0;
  }
}
