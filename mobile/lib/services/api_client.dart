import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

class ApiClient {
  static const String baseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  static const _fundsCacheKey = 'cached_befas_funds_v1';
  static List<Fund>? _memoryFunds;

  /// Uygulama açıldığı anda 0 ms içinde son gerçek Supabase verilerini döndürür.
  Future<List<Fund>> getCachedFunds() async {
    if (_memoryFunds != null && _memoryFunds!.isNotEmpty) {
      return _memoryFunds!;
    }
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_fundsCacheKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        _memoryFunds = list.map((e) => Fund.fromJson(e as Map<String, dynamic>)).toList();
        return _memoryFunds!;
      }
    } catch (_) {}
    return [];
  }

  Future<List<Fund>> fetchFunds({
    String? category,
    String? query,
    String sort = 'score',
  }) async {
    final params = <String, String>{'sort': sort, 'limit': '500'};
    final isUnfiltered = (category == null || category.isEmpty || category == 'Tümü') &&
        (query == null || query.trim().isEmpty);
    if (category != null && category.isNotEmpty && category != 'Tümü') {
      params['category'] = category;
    }
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final uri = Uri.parse('$baseUrl/funds').replace(queryParameters: params);
    final res = await http.get(uri);
    if (res.statusCode != 200) {
      throw Exception('BEFAS fon verisi alınamadı (${res.statusCode}).');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['items'] as List<dynamic>;
    final parsed = list.map((e) => Fund.fromJson(e as Map<String, dynamic>)).toList();

    if (isUnfiltered && sort == 'score' && parsed.isNotEmpty) {
      _memoryFunds = parsed;
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setString(_fundsCacheKey, jsonEncode(list));
      } catch (_) {}
    }
    return parsed;
  }

  Future<FundDetailData> fetchFundHistory(String code, {int days = 90}) async {
    final uri = Uri.parse('$baseUrl/funds/$code/history').replace(queryParameters: {'days': '$days'});
    final res = await http.get(uri);
    if (res.statusCode != 200) {
      throw Exception('Fon detayı alınamadı (${res.statusCode}).');
    }
    return FundDetailData.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<BefasimScoreData> fetchFundScore(String code) async {
    final res = await http.get(Uri.parse('$baseUrl/funds/$code/score'));
    if (res.statusCode != 200) {
      throw Exception('Befasım Puanı hesaplanamadı (${res.statusCode}).');
    }
    return BefasimScoreData.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<AiChatResponse> askAi({
    required String question,
    String? fundCode,
    List<Map<String, String>> history = const [],
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/ai/chat'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'question': question,
        if (fundCode != null && fundCode.isNotEmpty) 'fund_code': fundCode,
        'history': history,
      }),
    );
    if (res.statusCode != 200) {
      String msg = 'Befasım AI yanıt veremedi (${res.statusCode}).';
      try {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        if (j['detail'] != null) msg = j['detail'].toString();
      } catch (_) {}
      throw Exception(msg);
    }
    return AiChatResponse.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<SwitchSimulation> simulateSwitch({
    required String fromCode,
    required String toCode,
    required double amountTry,
    required int remainingRights,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/simulate-switch'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'from_fund_code': fromCode,
        'to_fund_code': toCode,
        'amount_try': amountTry,
        'remaining_rights': remainingRights,
      }),
    );
    if (res.statusCode != 200) {
      throw Exception('Simülasyon hesaplanamadı (${res.statusCode}).');
    }
    return SwitchSimulation.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<ExitCalcResult> calcExit({
    required double ownBalance,
    required double ownPrincipal,
    required double stateContrib,
    required int years,
    required bool age56,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/exit-calc'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'own_balance_try': ownBalance,
        'own_principal_try': ownPrincipal,
        'state_contrib_try': stateContrib,
        'years_in_system': years,
        'age_56_completed': age56,
      }),
    );
    if (res.statusCode != 200) {
      throw Exception('Çıkış hesabı yapılamadı (${res.statusCode}).');
    }
    return ExitCalcResult.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  static const _deviceIdKey = 'befasim_device_uuid_v1';

  Future<String> getOrCreateDeviceId() async {
    final sp = await SharedPreferences.getInstance();
    final existing = sp.getString(_deviceIdKey);
    if (existing != null && existing.length == 36) return existing;
    final rng = Random.secure();
    String hex(int n) => List.generate(n, (_) => rng.nextInt(16).toRadixString(16)).join();
    final uuid = '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + rng.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
    await sp.setString(_deviceIdKey, uuid);
    return uuid;
  }

  Future<List<AlertRule>> fetchAlerts(String userId) async {
    final res = await http.get(Uri.parse('$baseUrl/alerts/$userId'));
    if (res.statusCode != 200) {
      throw Exception('Alarmlar alınamadı (${res.statusCode}).');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['items'] as List<dynamic>;
    return list.map((e) => AlertRule.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<AlertRule> createAlert({
    required String userId,
    required String fundCode,
    required String conditionType,
    required double thresholdValue,
    int requireMinRights = 0,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/alerts'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'fund_code': fundCode.toUpperCase().trim(),
        'condition_type': conditionType,
        'threshold_value': thresholdValue,
        'require_min_rights': requireMinRights,
      }),
    );
    if (res.statusCode != 200) {
      String msg = 'Alarm eklenemedi (${res.statusCode}).';
      try {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        if (j['detail'] != null) msg = j['detail'].toString();
      } catch (_) {}
      throw Exception(msg);
    }
    return AlertRule.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<void> deleteAlert(int alertId) async {
    final res = await http.delete(Uri.parse('$baseUrl/alerts/$alertId'));
    if (res.statusCode != 200) {
      throw Exception('Alarm silinemedi (${res.statusCode}).');
    }
  }

  Future<void> registerFcmToken({
    required String userId,
    required String token,
  }) async {
    await http.post(
      Uri.parse('$baseUrl/devices/fcm-token'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'fcm_token': token,
      }),
    );
  }

  Future<void> setWeeklyDigestPref({
    required String userId,
    required bool enabled,
  }) async {
    await http.post(
      Uri.parse('$baseUrl/devices/weekly-digest'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'user_id': userId,
        'enabled': enabled,
      }),
    );
  }

  Future<Map<String, dynamic>?> fetchInflationConfig() async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/config/inflation'));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> fetchLatestAppVersion() async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/app/version'));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> parsePortfolioImage({
    required String base64Image,
    String mimeType = 'image/jpeg',
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/ai/parse-portfolio-image'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'image_base64': base64Image,
        'mime_type': mimeType,
      }),
    );
    if (res.statusCode != 200) {
      String msg = 'Görsel okunamadı (${res.statusCode}).';
      try {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        if (j['detail'] != null) msg = j['detail'].toString();
      } catch (_) {}
      throw Exception(msg);
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}
