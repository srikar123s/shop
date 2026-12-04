import 'package:flutter/foundation.dart';
import 'dart:async';

import 'package:shop/database/database_helper.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/models/product.dart';
import 'package:shop/services/shop_sync_service.dart';
import 'package:sqflite/sqflite.dart';

class PriceChangeEntry {
  const PriceChangeEntry({
    this.id,
    required this.productId,
    required this.productName,
    required this.category,
    required this.variantLabel,
    required this.unit,
    required this.oldPrice,
    required this.newPrice,
    required this.changedAt,
  });

  final int? id;
  final int productId;
  final String productName;
  final String category;
  final String variantLabel;
  final String unit;
  final double oldPrice;
  final double newPrice;
  final DateTime changedAt;

  double get delta => newPrice - oldPrice;
  bool get isIncrease => newPrice > oldPrice;

  factory PriceChangeEntry.fromMap(Map<String, dynamic> map) {
    return PriceChangeEntry(
      id: (map['id'] as num?)?.toInt(),
      productId: (map['product_id'] as num?)?.toInt() ?? 0,
      productName: (map['product_name'] as String?) ?? '',
      category: (map['category'] as String?) ?? '',
      variantLabel: (map['variant_label'] as String?) ?? 'Standard',
      unit: (map['unit'] as String?) ?? 'pcs',
      oldPrice: (map['old_price'] as num?)?.toDouble() ?? 0.0,
      newPrice: (map['new_price'] as num?)?.toDouble() ?? 0.0,
      changedAt: DateTime.tryParse(map['changed_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class PastBuyerInfo {
  const PastBuyerInfo({
    required this.customerId,
    required this.customerName,
    this.phone,
    this.address,
    required this.lastBoughtAt,
    required this.totalQuantity,
    required this.orderCount,
  });

  final int customerId;
  final String customerName;
  final String? phone;
  final String? address;
  final DateTime lastBoughtAt;
  final double totalQuantity;
  final int orderCount;
}

class ProductRepository {
  const ProductRepository(this._databaseHelper);

  final DatabaseHelper _databaseHelper;

  /// Evaluates singular/plural and root word equivalence between product names.
  static bool isProductMatch(String dbName, String searchName) {
    final a = dbName.trim().toLowerCase();
    final b = searchName.trim().toLowerCase();
    if (a == b) return true;
    if ('${a}s' == b || '${b}s' == a) return true;
    if ('${a}es' == b || '${b}es' == a) return true;
    if (a.endsWith('ies') && b == '${a.substring(0, a.length - 3)}y') return true;
    if (b.endsWith('ies') && a == '${b.substring(0, b.length - 3)}y') return true;
    return false;
  }

  Future<List<Product>> searchProducts(
    String query, {
    int? limit,
    int? offset,
  }) async {
    final db = await _databaseHelper.database;
    final normalized = query.trim().toLowerCase();
    final terms = <String>{
      if (normalized.isNotEmpty) normalized,
      if (normalized.isNotEmpty)
        ...AppLocalizations.reverseCatalogSearchTerms(normalized),
    }.toList();

    String? whereClause;
    List<Object?>? whereArgs;
    if (terms.isEmpty) {
      whereClause = 'is_active = 1 AND deleted_at IS NULL';
    } else {
      final termClauses = <String>[];
      final args = <Object?>[];
      for (final term in terms) {
        termClauses.add(
          '(LOWER(name) LIKE ? OR LOWER(category) LIKE ? OR LOWER(configuration) LIKE ?)',
        );
        args.addAll(['%$term%', '%$term%', '%$term%']);
      }
      whereClause =
          'is_active = 1 AND deleted_at IS NULL AND (${termClauses.join(' OR ')})';
      whereArgs = args;
    }

    final result = await db.query(
      'products',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'name COLLATE NOCASE ASC',
      limit: limit,
      offset: offset,
    );
    return result.map(Product.fromMap).toList();
  }

  Future<List<Product>> getAllProducts({
    bool includeInactive = true,
    int? limit,
    int? offset,
  }) async {
    final db = await _databaseHelper.database;
    final result = await db.query(
      'products',
      where: includeInactive ? 'deleted_at IS NULL' : 'is_active = 1 AND deleted_at IS NULL',
      orderBy: 'name COLLATE NOCASE ASC',
      limit: limit,
      offset: offset,
    );
    return result.map(Product.fromMap).toList();
  }

  /// Returns products ordered most often, based on saved order history.
  Future<List<Product>> getFrequentlyUsedProducts({int limit = 4}) async {
    final db = await _databaseHelper.database;
    final result = await db.rawQuery('''
      SELECT products.*
      FROM products
      INNER JOIN order_items ON order_items.product_id = products.id
      WHERE products.is_active = 1
      GROUP BY products.id
      ORDER BY COUNT(order_items.id) DESC, products.name COLLATE NOCASE ASC
      LIMIT ?
    ''', <Object?>[limit]);
    return result.map(Product.fromMap).toList();
  }

  Future<Product?> getProductById(int id) async {
    final db = await _databaseHelper.database;
    final result = await db.query(
      'products',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (result.isEmpty) {
      return null;
    }
    return Product.fromMap(result.first);
  }

  Future<int> upsertProduct(Product product) async {
    final db = await _databaseHelper.database;
    final trimmedName = product.name.trim();
    final lowerName = trimmedName.toLowerCase();

    // 1. If product ID is explicitly specified, update by ID
    if (product.id != null) {
      final now = DateTime.now();
      final existingRow = await getProductById(product.id!);
      final effectiveCloudId = (product.cloudId != null && product.cloudId!.isNotEmpty)
          ? product.cloudId!
          : ((existingRow?.cloudId != null && existingRow!.cloudId!.isNotEmpty)
              ? existingRow.cloudId!
              : DatabaseHelper.generateUuidV4());
      final priceChanged = existingRow == null ||
          existingRow.priceUpdatedAt == null ||
          _hasAnyPriceChanged(existingRow, product);
      final effectivePriceUpdatedAt =
          priceChanged ? now : existingRow.priceUpdatedAt;
      final productWithMeta = product.copyWith(
        cloudId: effectiveCloudId,
        priceUpdatedAt: effectivePriceUpdatedAt,
        updatedAt: now,
      );
      final mapData = productWithMeta.toMap();
      final affected = await db.update(
        'products',
        mapData,
        where: 'id = ?',
        whereArgs: [product.id],
      );
      if (affected == 0) {
        await db.insert('products', mapData);
      } else if (existingRow != null) {
        await _recordPriceChanges(
          db,
          productId: product.id!,
          previous: existingRow,
          next: productWithMeta,
          timestamp: now,
        );
      }
      unawaited(ShopSyncService.instance.syncProduct(productWithMeta).catchError((e) {
        debugPrint('Error syncing product: $e');
      }));
      unawaited(ShopSyncService.instance.publishPublicRateCard().catchError((_) => false));
      return product.id!;
    }

    // 2. Check if product with same name already exists using fast query
    final exactMatch = await db.query(
      'products',
      where: 'LOWER(TRIM(name)) = ?',
      whereArgs: [lowerName],
      limit: 1,
    );
    int? matchedId = exactMatch.isNotEmpty ? (exactMatch.first['id'] as int) : null;

    int savedId;
    final nowIso = DateTime.now().toIso8601String();
    if (matchedId != null) {
      final previousRow = Product.fromMap(exactMatch.first);
      final existingCloudId = exactMatch.first['cloud_id'] as String?;
      final effectiveCloudId = (existingCloudId != null && existingCloudId.isNotEmpty)
          ? existingCloudId
          : ((product.cloudId != null && product.cloudId!.isNotEmpty)
              ? product.cloudId!
              : DatabaseHelper.generateUuidV4());
      final mapData = product.toMap();
      final priceChanged = previousRow.priceUpdatedAt == null ||
          _hasAnyPriceChanged(previousRow, product);
      final effectivePriceUpdatedIso = priceChanged
          ? nowIso
          : previousRow.priceUpdatedAt!.toIso8601String();
      await db.update(
        'products',
        {
          'cloud_id': effectiveCloudId,
          'name': trimmedName,
          'category': product.category,
          'is_active': product.isActive ? 1 : 0,
          'configuration': mapData['configuration'],
          'price_updated_at': effectivePriceUpdatedIso,
          'updated_at': nowIso,
          'deleted_at': null,
          'needs_review': product.needsReview ? 1 : 0,
        },
        where: 'id = ?',
        whereArgs: [matchedId],
      );
      await _recordPriceChanges(
        db,
        productId: matchedId,
        previous: previousRow,
        next: product.copyWith(id: matchedId, name: trimmedName),
        timestamp: DateTime.parse(nowIso),
      );
      savedId = matchedId;
    } else {
      // 3. Otherwise insert as a new product
      final effectiveCloudId = (product.cloudId != null && product.cloudId!.isNotEmpty)
          ? product.cloudId!
          : DatabaseHelper.generateUuidV4();
      savedId = await db.insert('products', {
        ...product.toMap(),
        'cloud_id': effectiveCloudId,
        'name': trimmedName,
        'created_at': nowIso,
        'price_updated_at': nowIso,
        'updated_at': nowIso,
      });
    }

    unawaited(getProductById(savedId).then((p) {
      if (p != null) {
        ShopSyncService.instance.syncProduct(p).catchError((e) {
          debugPrint('Error syncing product $savedId: $e');
        });
      }
      ShopSyncService.instance.publishPublicRateCard().catchError((_) => false);
    }).catchError((e) {
      debugPrint('Error loading product $savedId for sync: $e');
    }));

    return savedId;
  }

  /// Inserts or updates a batch of products inside a single SQLite transaction
  /// and pushes them using Firestore batch commits (or sync_outbox if offline).
  Future<int> upsertProductsBatch(List<Product> products) async {
    if (products.isEmpty) return 0;
    final db = await _databaseHelper.database;
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final savedProducts = <Product>[];

    await db.transaction((txn) async {
      for (final product in products) {
        final trimmedName = product.name.trim();
        if (trimmedName.isEmpty) continue;
        final lowerName = trimmedName.toLowerCase();

        final existing = await txn.query(
          'products',
          where: 'LOWER(TRIM(name)) = ?',
          whereArgs: [lowerName],
          limit: 1,
        );

        final mapData = product.toMap();
        if (existing.isNotEmpty) {
          final previousRow = Product.fromMap(existing.first);
          final id = (existing.first['id'] as num).toInt();
          final existingCloudId = existing.first['cloud_id'] as String?;
          final cloudId = (existingCloudId != null && existingCloudId.isNotEmpty)
              ? existingCloudId
              : ((product.cloudId != null && product.cloudId!.isNotEmpty)
                  ? product.cloudId!
                  : DatabaseHelper.generateUuidV4());
          final priceChanged = previousRow.priceUpdatedAt == null ||
              _hasAnyPriceChanged(previousRow, product);
          final effectivePriceUpdatedAt =
              priceChanged ? now : previousRow.priceUpdatedAt!;
          await txn.update(
            'products',
            {
              'cloud_id': cloudId,
              'name': trimmedName,
              'category': product.category,
              'is_active': product.isActive ? 1 : 0,
              'configuration': mapData['configuration'],
              'price_updated_at': effectivePriceUpdatedAt.toIso8601String(),
              'updated_at': nowIso,
              'deleted_at': null,
              'needs_review': product.needsReview ? 1 : 0,
            },
            where: 'id = ?',
            whereArgs: [id],
          );
          await _recordPriceChanges(
            txn,
            productId: id,
            previous: previousRow,
            next: product.copyWith(id: id, name: trimmedName),
            timestamp: now,
          );
          savedProducts.add(product.copyWith(
            id: id,
            cloudId: cloudId,
            priceUpdatedAt: effectivePriceUpdatedAt,
            updatedAt: now,
            createdAt: DateTime.tryParse(existing.first['created_at']?.toString() ?? '') ?? now,
          ));
        } else {
          final cloudId = (product.cloudId != null && product.cloudId!.isNotEmpty)
              ? product.cloudId!
              : DatabaseHelper.generateUuidV4();
          final id = await txn.insert('products', {
            ...mapData,
            'cloud_id': cloudId,
            'name': trimmedName,
            'created_at': nowIso,
            'price_updated_at': nowIso,
            'updated_at': nowIso,
          });
          savedProducts.add(product.copyWith(
            id: id,
            cloudId: cloudId,
            priceUpdatedAt: now,
            updatedAt: now,
            createdAt: now,
          ));
        }
      }
    });

    unawaited(ShopSyncService.instance.syncProductsBatch(savedProducts).catchError((e) {
      debugPrint('Error batch syncing products: $e');
    }));
    unawaited(ShopSyncService.instance.publishPublicRateCard().catchError((_) => false));
    return savedProducts.length;
  }

  Future<int> getNeedsReviewCount() async {
    final db = await _databaseHelper.database;
    final res = await db.rawQuery(
      'SELECT COUNT(*) as count FROM products WHERE needs_review = 1 AND is_active = 1',
    );
    if (res.isNotEmpty && res.first['count'] != null) {
      return (res.first['count'] as num).toInt();
    }
    return 0;
  }

  Future<void> markProductReviewed(int id) async {
    final db = await _databaseHelper.database;
    await db.update(
      'products',
      {
        'needs_review': 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(getProductById(id).then((p) {
      if (p != null) {
        ShopSyncService.instance.syncProduct(p).catchError((e) {
          debugPrint('Error syncing reviewed product: $e');
        });
      }
    }).catchError((e) {
      debugPrint('Error getting reviewed product: $e');
    }));
  }

  Future<int> getStalePriceCount({int thresholdDays = 30}) async {
    final db = await _databaseHelper.database;
    final cutoff = DateTime.now().subtract(Duration(days: thresholdDays)).toIso8601String();
    final res = await db.rawQuery('''
      SELECT COUNT(*) as count FROM products
      WHERE is_active = 1 AND deleted_at IS NULL
        AND (
          COALESCE(price_updated_at, created_at) < ?
          OR (price_updated_at IS NULL AND created_at IS NULL)
        )
    ''', [cutoff]);
    if (res.isNotEmpty && res.first['count'] != null) {
      return (res.first['count'] as num).toInt();
    }
    return 0;
  }

  Future<List<Product>> getStalePricedProducts({int thresholdDays = 30}) async {
    final all = await getAllProducts(includeInactive: false);
    final cutoff = DateTime.now().subtract(Duration(days: thresholdDays));
    return all.where((p) {
      final lastDate = p.priceUpdatedAt ?? p.createdAt;
      if (lastDate == null) return true;
      return lastDate.isBefore(cutoff);
    }).toList();
  }

  Future<void> confirmProductPrice(int id) async {
    final db = await _databaseHelper.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.update(
      'products',
      {'price_updated_at': nowIso, 'updated_at': nowIso},
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(getProductById(id).then((p) {
      if (p != null) {
        ShopSyncService.instance.syncProduct(p).catchError((e) {
          debugPrint('Error syncing confirmed product: $e');
        });
      }
      ShopSyncService.instance.publishPublicRateCard().catchError((_) => false);
    }).catchError((e) {
      debugPrint('Error fetching product for confirm sync: $e');
    }));
  }

  Future<void> setProductActive(int id, bool isActive) async {
    final db = await _databaseHelper.database;
    await db.update(
      'products',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    unawaited(getProductById(id).then((p) {
      if (p != null) {
        ShopSyncService.instance.syncProduct(p).catchError((e) {
          debugPrint('Error syncing active product: $e');
        });
      }
      ShopSyncService.instance.publishPublicRateCard().catchError((_) => false);
    }).catchError((e) {
      debugPrint('Error fetching product for active sync: $e');
    }));
  }

  Future<void> deleteProduct(int id) async {
    final db = await _databaseHelper.database;
    String? cloudId;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        columns: ['cloud_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      cloudId = rows.isNotEmpty ? rows.first['cloud_id'] as String? : null;
      await txn.delete(
        'product_options',
        where: 'product_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'products',
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    if (cloudId != null && cloudId!.isNotEmpty) {
      unawaited(ShopSyncService.instance.deleteProductFromCloud(cloudId!).catchError((e) {
        debugPrint('Error propagating product delete tombstone: $e');
      }));
    }
    unawaited(ShopSyncService.instance.publishPublicRateCard().catchError((_) => false));
  }

  static String _normalizeVariantLabel(String rawKey) {
    final parts = rawKey.split(RegExp(r'__|\s*•\s*'));
    final cleaned = parts.map((e) => e.trim()).where((e) => e.isNotEmpty).join(' • ');
    return cleaned.isEmpty ? 'Standard' : cleaned;
  }

  static Map<String, ({String label, double price})> _extractComparablePrices(Product p) {
    final map = <String, ({String label, double price})>{};
    final cfg = p.configuration;
    if (cfg.variantPrices.isNotEmpty) {
      cfg.variantPrices.forEach((rawKey, price) {
        if (price <= 0) return;
        final label = _normalizeVariantLabel(rawKey);
        map[label.toLowerCase()] = (label: label, price: price);
      });
    }
    if (map.isEmpty && cfg.basePrice > 0) {
      map['standard'] = (label: 'Standard', price: cfg.basePrice);
    }
    return map;
  }

  static bool _hasAnyPriceChanged(Product previous, Product next) {
    final prevPrices = _extractComparablePrices(previous);
    final nextPrices = _extractComparablePrices(next);
    if (prevPrices.length != nextPrices.length) return true;
    for (final entry in nextPrices.entries) {
      final prev = prevPrices[entry.key];
      if (prev == null || (entry.value.price - prev.price).abs() >= 0.01) {
        return true;
      }
    }
    return false;
  }

  Future<void> _recordPriceChanges(
    DatabaseExecutor txn, {
    required int productId,
    required Product previous,
    required Product next,
    required DateTime timestamp,
  }) async {
    final prevPrices = _extractComparablePrices(previous);
    final nextPrices = _extractComparablePrices(next);
    if (prevPrices.isEmpty || nextPrices.isEmpty) return;
    final unit = next.configuration.defaultUnit ?? 'pcs';
    final tsIso = timestamp.toIso8601String();

    final fallbackSinglePrev = prevPrices.length == 1
        ? prevPrices.values.first
        : prevPrices['standard'];

    for (final entry in nextPrices.entries) {
      final prev = prevPrices[entry.key] ??
          ((nextPrices.length == 1 || entry.key == 'standard')
              ? fallbackSinglePrev
              : null);
      if (prev == null) continue;
      if ((entry.value.price - prev.price).abs() >= 0.01) {
        await txn.insert('price_changes', {
          'product_id': productId,
          'product_name': next.name.trim(),
          'category': next.category.trim(),
          'variant_label': entry.value.label,
          'unit': unit,
          'old_price': prev.price,
          'new_price': entry.value.price,
          'changed_at': tsIso,
        });
      }
    }
  }

  /// Returns recent rate changes logged whenever a product price was modified.
  Future<List<PriceChangeEntry>> getRecentPriceChanges({
    int days = 7,
    int limit = 150,
  }) async {
    final db = await _databaseHelper.database;
    final cutoff = DateTime.now().subtract(Duration(days: days)).toIso8601String();
    final rows = await db.query(
      'price_changes',
      where: 'changed_at >= ?',
      whereArgs: [cutoff],
      orderBy: 'changed_at DESC',
      limit: limit,
    );
    return rows.map(PriceChangeEntry.fromMap).toList();
  }

  /// Finds active customers who purchased a product in the last [days] days.
  Future<List<PastBuyerInfo>> getPastBuyersForProduct({
    required int productId,
    String? productName,
    int days = 90,
  }) async {
    final db = await _databaseHelper.database;
    final cutoff = DateTime.now().subtract(Duration(days: days)).toIso8601String();
    final cleanName = productName?.trim().toLowerCase() ?? '';

    final rows = await db.rawQuery('''
      SELECT
        c.id AS customer_id,
        c.name AS customer_name,
        c.phone AS phone,
        c.address AS address,
        MAX(o.created_at) AS last_bought_at,
        COALESCE(SUM(oi.quantity_ordered), 0.0) AS total_qty,
        COUNT(DISTINCT o.id) AS order_count
      FROM order_items oi
      JOIN orders o ON oi.order_id = o.id
      JOIN customers c ON o.customer_id = c.id
      WHERE o.deleted_at IS NULL
        AND COALESCE(c.is_active, 1) = 1
        AND c.deleted_at IS NULL
        AND o.created_at >= ?
        AND (oi.product_id = ? ${cleanName.isNotEmpty ? 'OR LOWER(TRIM(oi.item_name)) = ?' : ''})
      GROUP BY c.id
      ORDER BY MAX(o.created_at) DESC
    ''', <Object?>[
      cutoff,
      productId,
      if (cleanName.isNotEmpty) cleanName,
    ]);

    return rows.map((r) {
      return PastBuyerInfo(
        customerId: (r['customer_id'] as num).toInt(),
        customerName: (r['customer_name'] as String?) ?? 'Customer',
        phone: (r['phone'] as String?)?.trim(),
        address: (r['address'] as String?)?.trim(),
        lastBoughtAt:
            DateTime.tryParse(r['last_bought_at']?.toString() ?? '') ??
                DateTime.now(),
        totalQuantity: (r['total_qty'] as num?)?.toDouble() ?? 0.0,
        orderCount: (r['order_count'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  Future<void> deleteAllProducts() async {
    final db = await _databaseHelper.database;
    final rows = await db.query('products', columns: ['cloud_id']);
    await db.transaction((txn) async {
      await txn.delete('product_options');
      await txn.delete('products');
    });
    for (final r in rows) {
      final cid = r['cloud_id'] as String?;
      if (cid != null && cid.isNotEmpty) {
        unawaited(ShopSyncService.instance.deleteProductFromCloud(cid).catchError((e) {
          debugPrint('Error propagating product delete tombstone: $e');
        }));
      }
    }
    unawaited(ShopSyncService.instance.publishPublicRateCard().catchError((_) => false));
  }
}
