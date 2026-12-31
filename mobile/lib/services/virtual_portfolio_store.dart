import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class VirtualPosition {
  final String code;
  final String name;
  final double shares;
  final double avgBuyPrice;
  final String addedDate;

  VirtualPosition({
    required this.code,
    required this.name,
    required this.shares,
    required this.avgBuyPrice,
    required this.addedDate,
  });

  double get costTry => shares * avgBuyPrice;

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'shares': shares,
        'avgBuyPrice': avgBuyPrice,
        'addedDate': addedDate,
      };

  factory VirtualPosition.fromJson(Map<String, dynamic> j) => VirtualPosition(
        code: j['code'] as String,
        name: j['name'] as String,
        shares: (j['shares'] as num).toDouble(),
        avgBuyPrice: (j['avgBuyPrice'] as num).toDouble(),
        addedDate: (j['addedDate'] ?? '') as String,
      );
}

class VirtualPortfolioState {
  final double cashBudgetTry;
  final int usedRights;
  final List<VirtualPosition> positions;

  VirtualPortfolioState({
    required this.cashBudgetTry,
    required this.usedRights,
    required this.positions,
  });

  int get remainingRights => (12 - usedRights).clamp(0, 12);
}

class VirtualPortfolioStore {
  static const _kPositions = 'vp_positions_v1';
  static const _kCash = 'vp_cash_try_v1';
  static const _kUsedRights = 'vp_used_rights_v1';

  static Future<VirtualPortfolioState> load() async {
    final sp = await SharedPreferences.getInstance();
    final cash = sp.getDouble(_kCash) ?? 100000.0;
    final used = sp.getInt(_kUsedRights) ?? 0;
    final raw = sp.getString(_kPositions);
    List<VirtualPosition> items = [];
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List<dynamic>;
      items = decoded.map((e) => VirtualPosition.fromJson(e as Map<String, dynamic>)).toList();
    }
    return VirtualPortfolioState(cashBudgetTry: cash, usedRights: used, positions: items);
  }

  static Future<void> save(VirtualPortfolioState state) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setDouble(_kCash, state.cashBudgetTry);
    await sp.setInt(_kUsedRights, state.usedRights);
    await sp.setString(_kPositions, jsonEncode(state.positions.map((p) => p.toJson()).toList()));
  }

  /// Gerçek birim fiyattan sanal alım yapar; yetersiz bakiye varsa false döner.
  static Future<String?> buy({
    required String code,
    required String name,
    required double unitPrice,
    required double amountTry,
  }) async {
    if (unitPrice <= 0) return 'Bu fonun güncel birim fiyatı bulunamadı.';
    if (amountTry <= 0) return 'Lütfen geçerli bir TL tutarı girin.';

    final st = await load();
    if (amountTry > st.cashBudgetTry + 0.01) {
      return 'Yetersiz sanal nakit. Kullanılabilir: ₺${st.cashBudgetTry.toStringAsFixed(0)}';
    }

    final boughtShares = amountTry / unitPrice;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final updated = List<VirtualPosition>.from(st.positions);
    final idx = updated.indexWhere((p) => p.code == code);

    int nextUsed = st.usedRights;
    if (idx >= 0) {
      final old = updated[idx];
      final totalShares = old.shares + boughtShares;
      final totalCost = old.costTry + amountTry;
      updated[idx] = VirtualPosition(
        code: code,
        name: name,
        shares: totalShares,
        avgBuyPrice: totalCost / totalShares,
        addedDate: old.addedDate,
      );
    } else {
      updated.add(VirtualPosition(
        code: code,
        name: name,
        shares: boughtShares,
        avgBuyPrice: unitPrice,
        addedDate: today,
      ));
      if (st.positions.isNotEmpty) {
        nextUsed = (st.usedRights + 1).clamp(0, 12);
      }
    }

    await save(VirtualPortfolioState(
      cashBudgetTry: (st.cashBudgetTry - amountTry).clamp(0, double.infinity),
      usedRights: nextUsed,
      positions: updated,
    ));
    return null;
  }

  static Future<void> sellPosition(String code, double currentUnitPrice) async {
    final st = await load();
    final idx = st.positions.indexWhere((p) => p.code == code);
    if (idx < 0) return;
    final pos = st.positions[idx];
    final proceeds = pos.shares * (currentUnitPrice > 0 ? currentUnitPrice : pos.avgBuyPrice);
    final updated = List<VirtualPosition>.from(st.positions)..removeAt(idx);
    await save(VirtualPortfolioState(
      cashBudgetTry: st.cashBudgetTry + proceeds,
      usedRights: (st.usedRights + 1).clamp(0, 12),
      positions: updated,
    ));
  }

  static Future<void> reset({double initialBudget = 100000.0}) async {
    await save(VirtualPortfolioState(cashBudgetTry: initialBudget, usedRights: 0, positions: []));
  }
}
