/// 5.000 farklı, doğal Türkçe ve SPK uyumlu BES yatırımcı motivasyon mesajı üretir.
/// APK boyutunu şişirmemek için sabit dev JSON yerine bellek dostu kombinatoryal üretim kullanır.
class MotivationItem {
  final String tag;
  final String text;
  final int displayNumber;

  const MotivationItem({
    required this.tag,
    required this.text,
    required this.displayNumber,
  });
}

class MotivationGenerator {
  static const int totalCount = 5000;

  // Template A: DİSİPLİN (10 x 10 x 10 = 1.000)
  static const List<String> _aOpeners = [
    'Bugün kenara koyduğun',
    'Düzenli olarak ayırdığın',
    'Her ay ertelemeden eklediğin',
    'Sabırla sürdürdüğün',
    'Otomatik ödeme ile biriktirdiğin',
    'Bütçeni sarsmadan yaptığın',
    'Kararlılıkla devam ettirdiğin',
    'Bilinçli şekilde planladığın',
    'Küçük ama istikrarlı',
    'Her maaş döneminde aktardığın',
  ];
  static const List<String> _aMids = [
    'her katkı payı',
    'düzenli tasarruf adımları',
    'küçük dokunuşlar',
    'planlı birikim alışkanlığın',
    'bu finansal disiplin',
    'istikrarlı ödemelerin',
    'düzenli yatırım rutinin',
    'zamana yayılan katkılar',
    'kararlı adımların',
    'her dönemlik birikimin',
  ];
  static const List<String> _aEnds = [
    'gelecekteki finansal özgürlüğüne sağlam bir zemin hazırlar.',
    'uzun vadede anlamlı bir birikim alışkanlığına dönüşür.',
    'emeklilik dönemindeki rahatlığın en güçlü yapı taşıdır.',
    'zamanla kartopu etkisi yaratarak disiplinini ödüllendirir.',
    'finansal hedeflerine adım adım yaklaşmanı sağlar.',
    'günlük harcama baskısı içinde geleceğini korumana yardım eder.',
    'kendi emeğine duyduğun saygının en somut göstergesidir.',
    'yıllar içinde biriken güçlü bir güvenlik ağı oluşturur.',
    'ertelemekten vazgeçtiğin her gün seni bir adım öne taşır.',
    'büyük değişimlerin sessiz ama istikrarlı başlangıcıdır.',
  ];

  // Template B: UZUN VADE (10 x 10 x 10 = 1.000)
  static const List<String> _bOpeners = [
    'BES bir sprint değil,',
    'Gerçek birikim bir günde değil,',
    'Uzun vadeli bakış açısı,',
    'Sabırlı yatırımcı,',
    'Bileşik büyümenin gücü,',
    'Emeklilik planı,',
    'Zamana yayılan yatırım,',
    'Yıllara dayalı strateji,',
    'Kısa vadeli gürültü yerine uzun vade,',
    'Disiplinli bekleme sanatı,',
  ];
  static const List<String> _bMids = [
    'sabır ve istikrarla işleyen',
    'kısa süreli dalgalanmaların ötesinde duran',
    'yıllar içinde olgunlaşan',
    'günlük streslerden uzak duran',
    'düzenli takip ve sükûnet isteyen',
    'acele kararları dışarıda bırakan',
    'gelecekteki kendine verilen sözü tutan',
    'zamanı müttefikine çeviren',
    'bugünün disiplinini yarına taşıyan',
    'tutarlılığı merkeze alan',
  ];
  static const List<String> _bEnds = [
    'uzun soluklu bir maratondur.',
    'en sağlıklı yaklaşım biçimidir.',
    'sürdürülebilir bir birikim kültürü oluşturur.',
    'piyasadaki ani iniş çıkışlara karşı denge sağlar.',
    'finansal huzurunu korumana destek olur.',
    'birikimini zamanla güçlendiren bir süreçtir.',
    'bilinçli yatırımcının en değerli alışkanlığıdır.',
    'karar kaliteni her geçen yıl artırır.',
    'planına sadık kaldığında anlam kazanır.',
    'gelecek yıllar için güçlü bir hazırlıktır.',
  ];

  // Template C: SİSTEM AVANTAJI (10 x 10 x 10 = 1.000)
  static const List<String> _cOpeners = [
    'Yıllık %20 devlet katkısı,',
    'Sistemde kaldığın her yıl,',
    'Hak ediş oranının kademeli artışı,',
    'Çıkışta uygulanan stopaj kademeleri,',
    'Yıllık 12 fon değiştirme hakkı,',
    'BEFAS ile farklı kurucu fonlarına erişim,',
    'Tek platformdan geniş fon yelpazesi,',
    'Devlet katkısı tavanını takip etmek,',
    'Sözleşme süresini uzun tutmak,',
    'Otomatik birikim ve kamu desteği birleşimi,',
  ];
  static const List<String> _cMids = [
    'düzenli tasarruf edenler için',
    'uzun vadeli düşünen katılımcılara',
    'planını bilinçle yöneten yatırımcıya',
    'sisteme sadık kalan herkes adına',
    'katkı payını düzenli takip edenlere',
    'haklarını verimli kullananlar için',
    'bütçesine göre hareket eden katılımcıya',
    'geleceğini bugünden planlayanlara',
    'portföyünü çeşitlendirmek isteyenlere',
    'emeklilik hedefi koyanlar için',
  ];
  static const List<String> _cEnds = [
    'dikkate değer bir yapısal avantaj sunar.',
    'birikim disiplinini destekleyen güçlü bir motivasyondur.',
    'uzun vadede sistemde kalmanın değerini hatırlatır.',
    'bilinçli kullanım halinde esneklik kazandırır.',
    'alternatifleri tek ekranda kıyaslama imkânı verir.',
    'hedeflerini daha net planlamana yardımcı olur.',
    'erken çıkış yerine sabretmenin önemini gösterir.',
    'yıl sonu planlamasında göz ardı edilmemesi gereken bir fırsattır.',
    'düzenli gözden geçirmeyle çok daha verimli değerlendirilebilir.',
    'sistemi sadece izlemek yerine aktif yönetmeni sağlar.',
  ];

  // Template D: SOĞUKKANLILIK (10 x 10 x 10 = 1.000)
  static const List<String> _dOpeners = [
    'Piyasa dalgalandığında',
    'Haber akışı yoğunlaştığında',
    'Kısa vadeli geri çekilmelerde',
    'Günlük fiyat değişimlerine bakarken',
    'Sosyal medyada panik arttığında',
    'Fon dağılımını gözden geçirirken',
    'Beklentilerin altında geçen haftalarda',
    'Volatilite yükseldiğinde',
    'Hızlı yükselişlerin ardından',
    'Kararsız kaldığın piyasa dönemlerinde',
  ];
  static const List<String> _dMids = [
    'duygularla ani hamle yapmak yerine',
    'panikle fon değiştirmekten kaçınıp',
    'günübirlik tepkiler vermek yerine',
    'tek bir haftanın verisine takılmak yerine',
    'herkesin konuştuğu yöne koşmak yerine',
    'stresle planını bozmak yerine',
    'aceleyle karar üretmek yerine',
    'kısa vadeli korkulara kapılmak yerine',
    'hırsla riskini aşırı artırmak yerine',
    'plansız değişiklikler yapmak yerine',
  ];
  static const List<String> _dEnds = [
    'veriye ve uzun vadeli planına sadık kal.',
    'birikiminin risk profiline uygunluğunu sakince kontrol et.',
    'derin bir nefes alıp 1Y, 3Y ve 5Y tabloya bak.',
    'kendi hedefine odaklanarak dengeni koru.',
    'soğukkanlı kalmak çoğu zaman en iyi hamledir.',
    'çeşitlendirmenin sağladığı rahatlığa güven.',
    '12 değiştirme hakkını bilinçli ve ölçülü kullan.',
    'uyku kaçırmayan bir dağılımı korumaya öncelik ver.',
    'önceki stratejinin neden kurulduğunu kendine hatırlat.',
    'sakin kalınan dönemler uzun vadeli farkı yaratır.',
  ];

  // Template E: VERİ ODAKLI (10 x 10 x 10 = 1.000)
  static const List<String> _eOpeners = [
    'Fon seçimi yaparken',
    'Portföyünü dengelerken',
    'Kıyaslama ekranını kullanırken',
    'Risk değerini incelerken',
    'Yıllık değerlendirmeni yaparken',
    'Yeni bir fon eklemeden önce',
    'Befasım Puanı\'na göz atarken',
    'Kategori liderlerini tararken',
    'Kişisel dağılımını oluştururken',
    'Fon performansını değerlendirirken',
  ];
  static const List<String> _eMids = [
    'sadece son 1 yılın getirisine değil,',
    'popüler başlıklara değil,',
    'tahmin ve söylentilere değil,',
    'tek bir metriğe takılmadan,',
    'geçmişteki kısa sıçramalara değil,',
    'yüksek riskli vaatlere değil,',
    'anlık duygusal etkilere değil,',
    'kulaktan dolma bilgilere değil,',
    'yalnızca yükseliş dönemlerine değil,',
    'tek bir varlık sınıfına değil,',
  ];
  static const List<String> _eEnds = [
    '3Y ve 5Y tutarlılık ile düşüş direncine birlikte bak.',
    'gerçek BEFAS verileri ve risk-getiri dengesine odaklan.',
    'Sharpe, Sortino ve maksimum düşüş gibi ölçütleri de incele.',
    'kendi yaş, vade ve risk toleransına göre karar ver.',
    'dönemsel inişlerde fonun nasıl davrandığını karşılaştır.',
    'çeşitlendirilmiş ve dengeli bir sepet oluşturmaya çalış.',
    'fonun kategori içindeki görece konumunu değerlendir.',
    'düzenli ama abartısız portföy kontrolleriyle ilerle.',
    'bilinçli kıyaslama yaparak belirsizliği azalt.',
    'kendi finansal hedeflerinle uyumlu seçimler yap.',
  ];

  static const List<String> _tags = [
    'DİSİPLİN',
    'UZUN VADE',
    'SİSTEM AVANTAJI',
    'SOĞUKKANLILIK',
    'VERİ ODAKLI',
  ];

  /// Deterministik ve tekrarsız permütasyon ile 5.000 mesaj arasında zıplar.
  /// 2657, 5000 ile aralarında asal olduğu için 5.000 adımın tamamı benzersizdir.
  static MotivationItem at(int step) {
    final normalized = ((step % totalCount) + totalCount) % totalCount;
    final permuted = (normalized * 2657 + 733) % totalCount;

    final templateIdx = permuted % 5;
    final local = permuted ~/ 5; // 0..999
    final i1 = local % 10;
    final i2 = (local ~/ 10) % 10;
    final i3 = (local ~/ 100) % 10;

    final String text;
    switch (templateIdx) {
      case 0:
        text = '${_aOpeners[i1]} ${_aMids[i2]} ${_aEnds[i3]}';
        break;
      case 1:
        text = '${_bOpeners[i1]} ${_bMids[i2]} ${_bEnds[i3]}';
        break;
      case 2:
        text = '${_cOpeners[i1]} ${_cMids[i2]} ${_cEnds[i3]}';
        break;
      case 3:
        text = '${_dOpeners[i1]} ${_dMids[i2]} ${_dEnds[i3]}';
        break;
      default:
        text = '${_eOpeners[i1]} ${_eMids[i2]} ${_eEnds[i3]}';
        break;
    }

    return MotivationItem(
      tag: _tags[templateIdx],
      text: text,
      displayNumber: normalized + 1,
    );
  }

  /// Uygulama her açıldığında güncel dakika/saat bazlı farklı bir mesajla başlar.
  static int initialStepNow() {
    final now = DateTime.now();
    return ((now.year * 525600 + now.month * 43800 + now.day * 1440 + now.hour * 60 + now.minute) % totalCount);
  }
}
