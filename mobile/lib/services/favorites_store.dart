import 'package:shared_preferences/shared_preferences.dart';

class FavoritesStore {
  static const _kFavs = 'fav_fund_codes_v1';
  static Set<String>? _cache;

  static Future<Set<String>> load() async {
    if (_cache != null) return _cache!;
    final sp = await SharedPreferences.getInstance();
    final list = sp.getStringList(_kFavs) ?? [];
    _cache = list.map((e) => e.toUpperCase()).toSet();
    return _cache!;
  }

  static Future<bool> toggle(String code) async {
    final c = code.toUpperCase().trim();
    final set = await load();
    final added = set.add(c);
    if (!added) {
      set.remove(c);
    }
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_kFavs, set.toList()..sort());
    return added;
  }
}
