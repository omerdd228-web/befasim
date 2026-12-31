import 'dart:math' as math;

/// Resmi referans: TÜİK Kasım 2026 yıllık TÜFE değişimi (%30,08).
class InflationUtil {
  static const double annualInflationPct = 30.08;
  static const String sourceLabel = 'TÜİK Kasım 2026 Yıllık TÜFE: %30,08';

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
