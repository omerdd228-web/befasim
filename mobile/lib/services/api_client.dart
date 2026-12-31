import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/models.dart';

class ApiClient {
  static const String baseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  Future<List<Fund>> fetchFunds({
    String? category,
    String? query,
    String sort = 'score',
  }) async {
    final params = <String, String>{'sort': sort};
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
    return list.map((e) => Fund.fromJson(e as Map<String, dynamic>)).toList();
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
}
