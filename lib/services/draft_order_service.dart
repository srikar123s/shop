import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shop/models/order.dart';

class DraftOrderService {
  static const String _draftKey = 'current_order_draft';

  String _keyFor(int? customerId) =>
      customerId == null ? _draftKey : '${_draftKey}_$customerId';

  Future<void> saveDraft(DraftOrder draft, {int? customerId}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyFor(customerId ?? draft.customer.id),
      jsonEncode(draft.toMap()),
    );
  }

  Future<DraftOrder?> getDraft({int? customerId}) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_keyFor(customerId));
    if (jsonStr == null || jsonStr.isEmpty) return null;
    try {
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;
      return DraftOrder.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearDraft({int? customerId}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyFor(customerId));
  }

  /// Returns a map of `customerId -> itemCount` for all persisted customer drafts.
  Future<Map<int, int>> getDraftItemCountsByCustomer() async {
    final prefs = await SharedPreferences.getInstance();
    final counts = <int, int>{};
    const prefix = '${_draftKey}_';
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(prefix)) continue;
      final idPart = int.tryParse(key.substring(prefix.length));
      if (idPart == null) continue;
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final map = jsonDecode(raw);
        if (map is Map && map['items'] is List && (map['items'] as List).isNotEmpty) {
          counts[idPart] = (map['items'] as List).length;
        }
      } catch (_) {}
    }
    return counts;
  }

  /// Returns all saved drafts that currently contain at least one item.
  Future<List<DraftOrder>> getAllSavedDrafts() async {
    final prefs = await SharedPreferences.getInstance();
    final drafts = <DraftOrder>[];
    for (final key in prefs.getKeys()) {
      if (key != _draftKey && !key.startsWith('${_draftKey}_')) continue;
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final draft = DraftOrder.fromMap(map);
        if (draft.items.isNotEmpty) {
          drafts.add(draft);
        }
      } catch (_) {}
    }
    return drafts;
  }
}
