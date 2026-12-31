import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class RightsLogEntry {
  final String id;
  final String dateIso; // yyyy-MM-dd
  final String fromCode;
  final String toCode;
  final String note;

  RightsLogEntry({
    required this.id,
    required this.dateIso,
    required this.fromCode,
    required this.toCode,
    this.note = '',
  });

  int get year => int.tryParse(dateIso.split('-').first) ?? DateTime.now().year;

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateIso': dateIso,
        'fromCode': fromCode,
        'toCode': toCode,
        'note': note,
      };

  factory RightsLogEntry.fromJson(Map<String, dynamic> j) => RightsLogEntry(
        id: j['id'].toString(),
        dateIso: j['dateIso'].toString(),
        fromCode: j['fromCode'].toString(),
        toCode: j['toCode'].toString(),
        note: (j['note'] ?? '').toString(),
      );
}

class RightsLogStore {
  static const _kLogs = 'real_rights_log_v1';

  static Future<List<RightsLogEntry>> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kLogs);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    final entries = list.map((e) => RightsLogEntry.fromJson(e as Map<String, dynamic>)).toList();
    entries.sort((a, b) => b.dateIso.compareTo(a.dateIso));
    return entries;
  }

  static Future<void> add({
    required String fromCode,
    required String toCode,
    required String dateIso,
    String note = '',
  }) async {
    final entries = await load();
    entries.insert(
      0,
      RightsLogEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        dateIso: dateIso,
        fromCode: fromCode.toUpperCase().trim(),
        toCode: toCode.toUpperCase().trim(),
        note: note.trim(),
      ),
    );
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kLogs, jsonEncode(entries.map((e) => e.toJson()).toList()));
  }

  static Future<void> delete(String id) async {
    final entries = await load();
    entries.removeWhere((e) => e.id == id);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kLogs, jsonEncode(entries.map((e) => e.toJson()).toList()));
  }

  static int usedThisYear(List<RightsLogEntry> entries) {
    final y = DateTime.now().year;
    return entries.where((e) => e.year == y).length;
  }

  static int daysUntilReset() {
    final now = DateTime.now();
    final nextJan1 = DateTime(now.year + 1, 1, 1);
    return nextJan1.difference(DateTime(now.year, now.month, now.day)).inDays;
  }
}
