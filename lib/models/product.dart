import 'dart:convert';

class Product {
  const Product({
    this.id,
    this.cloudId,
    required this.name,
    required this.category,
    required this.isActive,
    required this.configuration,
    this.needsReview = false,
    this.priceUpdatedAt,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final int? id;
  final String? cloudId;
  final String name;
  final String category;
  final bool isActive;
  final ProductConfiguration configuration;
  final bool needsReview;
  final DateTime? priceUpdatedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  /// Returns `true` when this product's catalog rate was updated after the
  /// customer's [lastOrderDate] and the current [catalogMaxPrice] exceeds their
  /// [lastUnitPrice].
  bool isCatalogRateRaisedSince({
    required DateTime? lastOrderDate,
    required double catalogMaxPrice,
    required double lastUnitPrice,
  }) {
    if (lastOrderDate == null || priceUpdatedAt == null) return false;
    return priceUpdatedAt!.isAfter(lastOrderDate) &&
        catalogMaxPrice > lastUnitPrice + 0.01;
  }

  Product copyWith({
    int? id,
    String? cloudId,
    String? name,
    String? category,
    bool? isActive,
    ProductConfiguration? configuration,
    bool? needsReview,
    DateTime? priceUpdatedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    return Product(
      id: id ?? this.id,
      cloudId: cloudId ?? this.cloudId,
      name: name ?? this.name,
      category: category ?? this.category,
      isActive: isActive ?? this.isActive,
      configuration: configuration ?? this.configuration,
      needsReview: needsReview ?? this.needsReview,
      priceUpdatedAt: priceUpdatedAt ?? this.priceUpdatedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      if (cloudId != null) 'cloud_id': cloudId,
      'name': name,
      'category': category,
      'is_active': isActive ? 1 : 0,
      'configuration': jsonEncode(configuration.toMap()),
      'needs_review': needsReview ? 1 : 0,
      'price_updated_at': priceUpdatedAt?.toIso8601String(),
      'created_at': createdAt?.toIso8601String() ?? DateTime.now().toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      if (deletedAt != null) 'deleted_at': deletedAt!.toIso8601String(),
    };
  }

  factory Product.fromMap(Map<String, Object?> map) {
    final rawIsActive = map['is_active'];
    final bool active = rawIsActive == 1 || rawIsActive == true || rawIsActive == '1' || rawIsActive == null;
    ProductConfiguration config;
    try {
      final rawConfig = map['configuration'];
      if (rawConfig is Map) {
        config = ProductConfiguration.fromMap(Map<String, dynamic>.from(rawConfig));
      } else if (rawConfig is String && rawConfig.trim().isNotEmpty) {
        config = ProductConfiguration.fromMap(jsonDecode(rawConfig) as Map<String, dynamic>);
      } else {
        config = const ProductConfiguration(steps: []);
      }
    } catch (_) {
      config = const ProductConfiguration(steps: []);
    }
    return Product(
      id: map['id'] as int?,
      cloudId: map['cloud_id'] as String?,
      name: (map['name'] as String?)?.trim() ?? '',
      category: (map['category'] as String?)?.trim() ?? '',
      isActive: active,
      configuration: config,
      needsReview: (map['needs_review'] as int? ?? 0) == 1,
      priceUpdatedAt: map['price_updated_at'] != null
          ? DateTime.tryParse(map['price_updated_at'].toString())
          : null,
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString())
          : null,
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at'].toString())
          : null,
      deletedAt: map['deleted_at'] != null
          ? DateTime.tryParse(map['deleted_at'].toString())
          : null,
    );
  }
}

class ProductConfiguration {
  const ProductConfiguration({
    required this.steps,
    this.defaultUnit,
    this.unitOptions = const <String>[],
    this.basePrice = 0,
    this.unitConversions = const <String, double>{},
    this.variantPrices = const <String, double>{},
  });

  final List<ProductStep> steps;
  final String? defaultUnit;
  final List<String> unitOptions;
  final double basePrice;
  final Map<String, double> unitConversions;
  final Map<String, double> variantPrices;

  /// Case-insensitive lookup for [key] across `variantPrices`.
  double? lookupVariantPrice(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return null;
    final direct = variantPrices[trimmed];
    if (direct != null && direct > 0) return direct;
    final lower = trimmed.toLowerCase();
    for (final entry in variantPrices.entries) {
      if (entry.key.trim().toLowerCase() == lower && entry.value > 0) {
        return entry.value;
      }
    }
    return null;
  }

  /// Resolves the catalog (maximum/default) unit price for a given [unit] and
  /// selected [options]. Shared across product selection, preview, and order editing.
  double resolveCatalogUnitPrice({
    required String unit,
    Map<String, String> options = const <String, String>{},
  }) {
    final baseFactor = (defaultUnit != null && defaultUnit!.isNotEmpty)
        ? (unitConversions[defaultUnit!] ?? 1.0)
        : 1.0;
    final currentFactor = unitConversions[unit] ?? 1.0;
    final factor = currentFactor / (baseFactor <= 0 ? 1.0 : baseFactor);

    final orderedValues = <String>[];
    if (steps.isNotEmpty) {
      for (final step in steps) {
        final val = options[step.key]?.trim() ?? '';
        if (val.isNotEmpty) orderedValues.add(val);
      }
      final seenStepKeys = steps.map((s) => s.key).toSet();
      for (final entry in options.entries) {
        if (!seenStepKeys.contains(entry.key) &&
            entry.value.trim().isNotEmpty) {
          orderedValues.add(entry.value.trim());
        }
      }
    } else {
      for (final val in options.values) {
        if (val.trim().isNotEmpty) orderedValues.add(val.trim());
      }
    }

    final comboKey = orderedValues.join(' • ');

    // 1. Exact or case-insensitive combination match
    double? configuredPrice =
        comboKey.isNotEmpty ? lookupVariantPrice(comboKey) : null;

    // 2. Reverse-order individual step lookup (variant step first, then group/prefix)
    if (configuredPrice == null || configuredPrice <= 0) {
      for (final val in orderedValues.reversed) {
        final p = lookupVariantPrice(val);
        if (p != null && p > 0) {
          configuredPrice = p;
          break;
        }
      }
    }

    // 3. Set-based cross-separator match across variantPrices entries
    if ((configuredPrice == null || configuredPrice <= 0) &&
        comboKey.isNotEmpty) {
      final comboPartsSet = comboKey
          .toLowerCase()
          .split(RegExp(r'[\+\•\-\:]'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toSet();
      if (comboPartsSet.isNotEmpty) {
        for (final entry in variantPrices.entries) {
          if (entry.value <= 0) continue;
          final entrySet = entry.key
              .toLowerCase()
              .split(RegExp(r'[\+\•\-\:]'))
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toSet();
          if (entrySet.length == comboPartsSet.length &&
              entrySet.containsAll(comboPartsSet)) {
            configuredPrice = entry.value;
            break;
          }
        }
      }
    }

    if (configuredPrice != null && configuredPrice > 0) {
      return configuredPrice * factor;
    }

    if (basePrice <= 0) return 0.0;

    // Auto multiplier for common pack/volume sizes when only basePrice is set
    double multiplier = 1.0;
    final variantVal = steps.isNotEmpty
        ? (options[steps.last.key] ?? '')
        : (orderedValues.isNotEmpty ? orderedValues.last : '');
    final lower = variantVal.toLowerCase().trim();
    if (lower == '4l' || lower == '4 l') {
      multiplier = 4.0;
    } else if (lower == '10l' || lower == '10 l') {
      multiplier = 10.0;
    } else if (lower == '20l' || lower == '20 l') {
      multiplier = 20.0;
    } else if (lower == '500g' || lower == '500 g') {
      multiplier = 5.0;
    } else if (lower == '1kg' || lower == '1 kg') {
      multiplier = 10.0;
    }

    return basePrice * multiplier * factor;
  }

  ProductConfiguration copyWith({
    List<ProductStep>? steps,
    String? defaultUnit,
    List<String>? unitOptions,
    double? basePrice,
    Map<String, double>? unitConversions,
    Map<String, double>? variantPrices,
  }) {
    return ProductConfiguration(
      steps: steps ?? this.steps,
      defaultUnit: defaultUnit ?? this.defaultUnit,
      unitOptions: unitOptions ?? this.unitOptions,
      basePrice: basePrice ?? this.basePrice,
      unitConversions: unitConversions ?? this.unitConversions,
      variantPrices: variantPrices ?? this.variantPrices,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'steps': steps.map((e) => e.toMap()).toList(),
      'defaultUnit': defaultUnit,
      'unitOptions': unitOptions,
      'basePrice': basePrice,
      'unitConversions': unitConversions,
      'variantPrices': variantPrices,
    };
  }

  factory ProductConfiguration.fromMap(Map<String, dynamic> map) {
    final rawSteps = map['steps'] as List<dynamic>? ?? <dynamic>[];
    return ProductConfiguration(
      steps: rawSteps
          .map((e) => ProductStep.fromMap(e as Map<String, dynamic>))
          .toList(),
      defaultUnit: map['defaultUnit'] as String?,
      unitOptions: (map['unitOptions'] as List<dynamic>? ?? <dynamic>[])
          .map((e) => e as String)
          .toList(),
      basePrice: (map['basePrice'] as num?)?.toDouble() ?? 0,
      unitConversions: ((map['unitConversions'] as Map<dynamic, dynamic>?) ??
              <dynamic, dynamic>{})
          .map((key, value) =>
              MapEntry(key.toString(), (value as num?)?.toDouble() ?? double.tryParse(value?.toString() ?? '') ?? 0.0)),
      variantPrices: ((map['variantPrices'] as Map<dynamic, dynamic>?) ??
              <dynamic, dynamic>{})
          .map((key, value) =>
              MapEntry(key.toString(), (value as num?)?.toDouble() ?? double.tryParse(value?.toString() ?? '') ?? 0.0)),
    );
  }
}

class ProductStep {
  const ProductStep({
    required this.key,
    required this.label,
    required this.type,
    this.values = const <String>[],
  });

  final String key;
  final String label;
  final String type;
  final List<String> values;

  ProductStep copyWith({
    String? key,
    String? label,
    String? type,
    List<String>? values,
  }) {
    return ProductStep(
      key: key ?? this.key,
      label: label ?? this.label,
      type: type ?? this.type,
      values: values ?? this.values,
    );
  }

  Map<String, dynamic> toMap() {
    return {'key': key, 'label': label, 'type': type, 'values': values};
  }

  factory ProductStep.fromMap(Map<String, dynamic> map) {
    return ProductStep(
      key: (map['key'] as String?) ?? '',
      label: (map['label'] as String?) ?? '',
      type: (map['type'] as String?) ?? 'text',
      values: (map['values'] as List<dynamic>? ?? <dynamic>[])
          .map((e) => e.toString())
          .toList(),
    );
  }
}
