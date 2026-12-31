/// Uygulama genelinde paylaşılan Türkçe metin, fon grubu ve BES mevzuat yardımcıları.
class BesHelpers {
  static String trLower(String s) => s
      .replaceAll('İ', 'i')
      .replaceAll('I', 'ı')
      .toLowerCase();

  /// Fonun ana risk/varlık grubunu döndürür: HİSSE, ALTIN veya DEFANSİF.
  static String bucketLabel(String category, String name) {
    final c = trLower('$category $name');
    if (c.contains('altın') || c.contains('altin') || c.contains('kıymetli') || c.contains('kiymetli')) {
      return 'ALTIN';
    }
    if (c.contains('hisse')) {
      return 'HİSSE';
    }
    return 'DEFANSİF';
  }

  /// BES devlet katkısı hak ediş oranı.
  static double vestRate(int yearsInSystem, bool age56) {
    if (yearsInSystem >= 10 && age56) return 1.0;
    if (yearsInSystem >= 10) return 0.60;
    if (yearsInSystem >= 6) return 0.35;
    if (yearsInSystem >= 3) return 0.15;
    return 0.0;
  }

  /// BES yatırım kazancı stopaj oranı.
  static double stopajRate(int yearsInSystem, bool age56) {
    if (yearsInSystem >= 10 && age56) return 0.05;
    if (yearsInSystem >= 10) return 0.10;
    return 0.15;
  }
}
