class Fund {
  final String code;
  final String name;
  final String companyName;
  final String category;
  final int riskValue;
  final int sellValorDays;
  final int buyValorDays;
  final double? unitPrice;
  final int? investorCount;
  final double? totalValue;
  final double? ret30dPct;
  final double? ret90dPct;
  final double? ret365dPct;
  final double? ret3yPct;
  final double? ret5yPct;
  final double? categoryRankPct;
  final double? befasimScore;
  final double? categoryScore;
  final String? scoreGrade;

  Fund({
    required this.code,
    required this.name,
    required this.companyName,
    required this.category,
    required this.riskValue,
    required this.sellValorDays,
    required this.buyValorDays,
    this.unitPrice,
    this.investorCount,
    this.totalValue,
    this.ret30dPct,
    this.ret90dPct,
    this.ret365dPct,
    this.ret3yPct,
    this.ret5yPct,
    this.categoryRankPct,
    this.befasimScore,
    this.categoryScore,
    this.scoreGrade,
  });

  factory Fund.fromJson(Map<String, dynamic> j) => Fund(
        code: j['code'] as String,
        name: j['name'] as String,
        companyName: (j['company_name'] ?? '') as String,
        category: j['category'] as String,
        riskValue: (j['risk_value'] ?? 0) as int,
        sellValorDays: (j['sell_valor_days'] ?? 1) as int,
        buyValorDays: (j['buy_valor_days'] ?? 1) as int,
        unitPrice: (j['unit_price'] as num?)?.toDouble(),
        investorCount: (j['investor_count'] as num?)?.toInt(),
        totalValue: (j['total_value'] as num?)?.toDouble(),
        ret30dPct: (j['ret_30d_pct'] as num?)?.toDouble(),
        ret90dPct: (j['ret_90d_pct'] as num?)?.toDouble(),
        ret365dPct: (j['ret_365d_pct'] as num?)?.toDouble(),
        ret3yPct: (j['ret_3y_pct'] as num?)?.toDouble(),
        ret5yPct: (j['ret_5y_pct'] as num?)?.toDouble(),
        categoryRankPct: (j['category_rank_pct'] as num?)?.toDouble(),
        befasimScore: (j['befasim_score'] as num?)?.toDouble(),
        categoryScore: (j['category_score'] as num?)?.toDouble(),
        scoreGrade: j['score_grade'] as String?,
      );
}

class FundPricePoint {
  final String priceDate;
  final double unitPrice;

  FundPricePoint({required this.priceDate, required this.unitPrice});

  factory FundPricePoint.fromJson(Map<String, dynamic> j) => FundPricePoint(
        priceDate: j['price_date'].toString(),
        unitPrice: (j['unit_price'] as num).toDouble(),
      );
}

class CategoryAvgPoint {
  final String priceDate;
  final double relPct;

  CategoryAvgPoint({required this.priceDate, required this.relPct});

  factory CategoryAvgPoint.fromJson(Map<String, dynamic> j) => CategoryAvgPoint(
        priceDate: j['price_date'].toString(),
        relPct: (j['rel_pct'] as num).toDouble(),
      );
}

class FundDetailData {
  final Fund fund;
  final List<FundPricePoint> history;
  final double? periodReturnPct;
  final List<CategoryAvgPoint> categoryAvgHistory;
  final double? categoryAvgReturnPct;

  FundDetailData({
    required this.fund,
    required this.history,
    this.periodReturnPct,
    this.categoryAvgHistory = const [],
    this.categoryAvgReturnPct,
  });

  factory FundDetailData.fromJson(Map<String, dynamic> j) => FundDetailData(
        fund: Fund.fromJson(j['fund'] as Map<String, dynamic>),
        history: (j['history'] as List<dynamic>)
            .map((e) => FundPricePoint.fromJson(e as Map<String, dynamic>))
            .toList(),
        periodReturnPct: (j['period_return_pct'] as num?)?.toDouble(),
        categoryAvgHistory: ((j['category_avg_history'] as List<dynamic>?) ?? [])
            .map((e) => CategoryAvgPoint.fromJson(e as Map<String, dynamic>))
            .toList(),
        categoryAvgReturnPct: (j['category_avg_return_pct'] as num?)?.toDouble(),
      );
}

class SwitchSimulation {
  final String fromFundCode;
  final String toFundCode;
  final int valorGapDays;
  final double estimatedCashCostTry;
  final double retDiff1yPct;
  final int remainingRightsAfter;

  SwitchSimulation({
    required this.fromFundCode,
    required this.toFundCode,
    required this.valorGapDays,
    required this.estimatedCashCostTry,
    required this.retDiff1yPct,
    required this.remainingRightsAfter,
  });

  factory SwitchSimulation.fromJson(Map<String, dynamic> j) => SwitchSimulation(
        fromFundCode: j['from_fund_code'] as String,
        toFundCode: j['to_fund_code'] as String,
        valorGapDays: j['valor_gap_days'] as int,
        estimatedCashCostTry: (j['estimated_cash_cost_try'] as num).toDouble(),
        retDiff1yPct: (j['ret_diff_1y_pct'] as num).toDouble(),
        remainingRightsAfter: j['remaining_rights_after'] as int,
      );
}

class ExitCalcResult {
  final int vestRatePct;
  final int stopajRatePct;
  final double vestedStateContribTry;
  final double stopajTaxTry;
  final double netPayoutTry;

  ExitCalcResult({
    required this.vestRatePct,
    required this.stopajRatePct,
    required this.vestedStateContribTry,
    required this.stopajTaxTry,
    required this.netPayoutTry,
  });

  factory ExitCalcResult.fromJson(Map<String, dynamic> j) => ExitCalcResult(
        vestRatePct: j['vest_rate_pct'] as int,
        stopajRatePct: j['stopaj_rate_pct'] as int,
        vestedStateContribTry: (j['vested_state_contrib_try'] as num).toDouble(),
        stopajTaxTry: (j['stopaj_tax_try'] as num).toDouble(),
        netPayoutTry: (j['net_payout_try'] as num).toDouble(),
      );
}

class ScoreMetric {
  final String name;
  final String value;
  final double score;
  final int maxScore;

  ScoreMetric({
    required this.name,
    required this.value,
    required this.score,
    required this.maxScore,
  });

  factory ScoreMetric.fromJson(Map<String, dynamic> j) => ScoreMetric(
        name: j['name'] as String,
        value: j['value'].toString(),
        score: (j['score'] as num).toDouble(),
        maxScore: (j['max_score'] as num).toInt(),
      );
}

class BefasimScoreData {
  final String fundCode;
  final int daysAnalyzed;
  final double totalScore;
  final String grade;
  final List<ScoreMetric> metrics;

  BefasimScoreData({
    required this.fundCode,
    required this.daysAnalyzed,
    required this.totalScore,
    required this.grade,
    required this.metrics,
  });

  factory BefasimScoreData.fromJson(Map<String, dynamic> j) => BefasimScoreData(
        fundCode: j['fund_code'] as String,
        daysAnalyzed: (j['days_analyzed'] as num).toInt(),
        totalScore: (j['total_score'] as num).toDouble(),
        grade: j['grade'] as String,
        metrics: (j['metrics'] as List<dynamic>)
            .map((e) => ScoreMetric.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class AiChatResponse {
  final bool configured;
  final String answer;
  final List<String> referencedFunds;
  final String disclaimer;

  AiChatResponse({
    required this.configured,
    required this.answer,
    required this.referencedFunds,
    required this.disclaimer,
  });

  factory AiChatResponse.fromJson(Map<String, dynamic> j) => AiChatResponse(
        configured: (j['configured'] ?? true) as bool,
        answer: (j['answer'] ?? '') as String,
        referencedFunds: ((j['referenced_funds'] as List<dynamic>?) ?? [])
            .map((e) => e.toString())
            .toList(),
        disclaimer: (j['disclaimer'] ?? 'Yatırım tavsiyesi değildir · veri analizidir.') as String,
      );
}


class AlertRule {
  final int id;
  final String userId;
  final String fundCode;
  final String conditionType; // 'rise_30d' | 'drop_30d' | 'rank_outside'
  final double thresholdValue;
  final int requireMinRights;
  final bool isActive;

  AlertRule({
    required this.id,
    required this.userId,
    required this.fundCode,
    required this.conditionType,
    required this.thresholdValue,
    required this.requireMinRights,
    required this.isActive,
  });

  factory AlertRule.fromJson(Map<String, dynamic> j) => AlertRule(
        id: (j['id'] as num).toInt(),
        userId: j['user_id'].toString(),
        fundCode: j['fund_code'].toString(),
        conditionType: j['condition_type'].toString(),
        thresholdValue: (j['threshold_value'] as num).toDouble(),
        requireMinRights: (j['require_min_rights'] as num?)?.toInt() ?? 0,
        isActive: (j['is_active'] ?? true) as bool,
      );
}
