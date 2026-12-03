class CustomerLastRate {
  const CustomerLastRate({
    required this.unitPrice,
    required this.orderDate,
    required this.unit,
    this.orderId,
    this.orderNumber,
  });

  final double unitPrice;
  final DateTime orderDate;
  final String unit;
  final int? orderId;
  final int? orderNumber;
}

class CustomerRateEntry {
  const CustomerRateEntry({
    this.productId,
    required this.itemName,
    required this.unit,
    required this.options,
    required this.rate,
  });

  final int? productId;
  final String itemName;
  final String unit;
  final Map<String, String> options;
  final CustomerLastRate rate;
}

/// Lookup table of a customer's most recent completed unit rate per
/// product, unit, and variant option combination.
class CustomerRateHistory {
  CustomerRateHistory._(
    this._byExactKey,
    this._byValueSigKey,
  );

  static final CustomerRateHistory empty = CustomerRateHistory._(
    const <String, CustomerLastRate>{},
    const <String, CustomerLastRate>{},
  );

  final Map<String, CustomerLastRate> _byExactKey;
  final Map<String, CustomerLastRate> _byValueSigKey;

  bool get isEmpty => _byExactKey.isEmpty && _byValueSigKey.isEmpty;
  bool get isNotEmpty => !isEmpty;

  /// Builds a [CustomerRateHistory] from entries already ordered newest-first.
  ///
  /// The first valid entry encountered for each `(product, unit, variant)`
  /// key wins, ensuring items present only in older completed bills still
  /// resolve to their respective latest completed rate.
  factory CustomerRateHistory.fromEntriesNewestFirst(
    Iterable<CustomerRateEntry> entries,
  ) {
    final byExactKey = <String, CustomerLastRate>{};
    final byValueSigKey = <String, CustomerLastRate>{};

    for (final entry in entries) {
      if (entry.rate.unitPrice <= 0) continue;
      final normUnit = _normText(entry.unit);
      final normName = _normText(entry.itemName);
      final kvSig = _buildKeyValueSignature(entry.options);
      final valSig = _buildValueSignature(entry.options);

      if (entry.productId != null) {
        byExactKey.putIfAbsent(
          _idExactKey(entry.productId!, normUnit, kvSig),
          () => entry.rate,
        );
        if (valSig.isNotEmpty) {
          byValueSigKey.putIfAbsent(
            _idValuesKey(entry.productId!, normUnit, valSig),
            () => entry.rate,
          );
        }
      }
      if (normName.isNotEmpty) {
        byExactKey.putIfAbsent(
          _nameExactKey(normName, normUnit, kvSig),
          () => entry.rate,
        );
        if (valSig.isNotEmpty) {
          byValueSigKey.putIfAbsent(
            _nameValuesKey(normName, normUnit, valSig),
            () => entry.rate,
          );
        }
      }
    }

    return CustomerRateHistory._(byExactKey, byValueSigKey);
  }

  /// Looks up the customer's latest completed rate for an exact
  /// product + unit + variant option combination.
  ///
  /// Returns `null` if the customer has never completed an order for this
  /// exact variant (never crosses over between different variants or units).
  CustomerLastRate? findRate({
    int? productId,
    required String itemName,
    required String unit,
    Map<String, String> options = const <String, String>{},
  }) {
    if (isEmpty) return null;
    final normUnit = _normText(unit);
    final normName = _normText(itemName);
    final kvSig = _buildKeyValueSignature(options);

    if (productId != null) {
      final hit = _byExactKey[_idExactKey(productId, normUnit, kvSig)];
      if (hit != null) return hit;
    }
    if (normName.isNotEmpty) {
      final hit = _byExactKey[_nameExactKey(normName, normUnit, kvSig)];
      if (hit != null) return hit;
    }

    final valSig = _buildValueSignature(options);
    if (valSig.isNotEmpty) {
      if (productId != null) {
        final hit = _byValueSigKey[_idValuesKey(productId, normUnit, valSig)];
        if (hit != null) return hit;
      }
      if (normName.isNotEmpty) {
        final hit = _byValueSigKey[_nameValuesKey(normName, normUnit, valSig)];
        if (hit != null) return hit;
      }
    }

    return null;
  }

  static String _normText(String value) => value.trim().toLowerCase();

  static String _idExactKey(int productId, String unit, String kvSig) =>
      'id:$productId|$unit|$kvSig';

  static String _nameExactKey(String name, String unit, String kvSig) =>
      'name:$name|$unit|$kvSig';

  static String _idValuesKey(int productId, String unit, String valSig) =>
      'idv:$productId|$unit|$valSig';

  static String _nameValuesKey(String name, String unit, String valSig) =>
      'namev:$name|$unit|$valSig';

  static String _buildKeyValueSignature(Map<String, String> options) {
    if (options.isEmpty) return '';
    final normalized = <String, String>{};
    for (final entry in options.entries) {
      final k = _normText(entry.key);
      final v = _normText(entry.value);
      if (k.isNotEmpty && v.isNotEmpty) {
        normalized[k] = v;
      }
    }
    if (normalized.isEmpty) return '';
    final keys = normalized.keys.toList()..sort();
    return keys.map((k) => '$k=${normalized[k]}').join('||');
  }

  static String _buildValueSignature(Map<String, String> options) {
    if (options.isEmpty) return '';
    final values = options.values
        .map(_normText)
        .where((v) => v.isNotEmpty)
        .toList()
      ..sort();
    if (values.isEmpty) return '';
    return '${values.length}:${values.join('||')}';
  }
}
