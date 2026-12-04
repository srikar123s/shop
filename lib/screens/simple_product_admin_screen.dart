import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/models/product.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/services/excel_product_service.dart';
import 'package:shop/services/shop_sync_service.dart';
import 'package:shop/services/top_notification_service.dart';
import 'package:shop/services/voice_search_service.dart';
import 'package:shop/widgets/edit_product_rate_dialog.dart';

class SimpleProductAdminScreen extends StatefulWidget {
  const SimpleProductAdminScreen({
    super.key,
    required this.productRepository,
    this.initialOnlyStalePrices = false,
    this.staleThresholdDays = 30,
  });

  final ProductRepository productRepository;
  final bool initialOnlyStalePrices;
  final int staleThresholdDays;

  @override
  State<SimpleProductAdminScreen> createState() =>
      _SimpleProductAdminScreenState();
}

class _SimpleProductAdminScreenState extends State<SimpleProductAdminScreen> {
  static const Map<String, String> _questions = <String, String>{
    'brand': 'Brand',
    'colour': 'Colour',
    'size': 'Size',
    'type': 'Type',
    'weight': 'Weight',
    'model': 'Model',
  };
  static const List<String> _units = <String>[
    'Piece',
    'Box',
    'Kg',
    'Litre',
    'Packet',
    'Feet'
  ];
  static const int _pageSize = 60;
  final TextEditingController _search = TextEditingController();
  Timer? _searchDebounce;
  List<Product> _products = <Product>[];
  bool _loading = true;
  bool _onlyNeedsReview = false;
  bool _onlyStalePrices = false;
  int _visibleCount = _pageSize;

  @override
  void initState() {
    super.initState();
    _onlyStalePrices = widget.initialOnlyStalePrices;
    _load();
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) {
        setState(() {
          _visibleCount = _pageSize;
        });
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final products = await widget.productRepository.getAllProducts();
    if (!mounted) return;
    setState(() {
      _products = products;
      _loading = false;
    });
  }

  double _defaultConversion(String unit) {
    switch (unit.toLowerCase()) {
      case 'packet':
        return 10;
      case 'box':
        return 100;
      default:
        return 1;
    }
  }

  String _formatProductPrice(Product product) {
    final vp = product.configuration.variantPrices;
    if (vp.isNotEmpty) {
      final validPrices = vp.values.where((p) => p > 0).toList();
      if (validPrices.isNotEmpty) {
        validPrices.sort();
        final minP = validPrices.first;
        final maxP = validPrices.last;
        final unit = product.configuration.defaultUnit;
        if ((minP - maxP).abs() < 0.01) {
          final pStr = minP % 1 == 0 ? minP.toInt().toString() : minP.toStringAsFixed(2);
          return '₹$pStr / $unit';
        }
        final minStr = minP % 1 == 0 ? minP.toInt().toString() : minP.toStringAsFixed(0);
        final maxStr = maxP % 1 == 0 ? maxP.toInt().toString() : maxP.toStringAsFixed(0);
        return '₹$minStr - ₹$maxStr / $unit';
      }
    }
    if (product.configuration.basePrice > 0) {
      final bp = product.configuration.basePrice;
      final unit = product.configuration.defaultUnit;
      final bpStr = bp % 1 == 0 ? bp.toInt().toString() : bp.toStringAsFixed(2);
      return '₹$bpStr / $unit';
    }
    return 'Price Not Set ⚠️';
  }

  List<String> _generateCombinations(List<ProductStep> steps) {
    if (steps.isEmpty) return <String>[];
    List<List<String>> result = [<String>[]];
    for (final step in steps) {
      if (step.values.isEmpty) continue;
      final List<List<String>> temp = [];
      for (final prefix in result) {
        for (final val in step.values) {
          temp.add([...prefix, val]);
        }
      }
      result = temp;
    }
    return result
        .where((list) => list.isNotEmpty)
        .map((list) => list.join(' • '))
        .toList();
  }

  bool _ensureCanManageProducts() {
    if (ShopSyncService.instance.canManageProducts) return true;
    TopNotificationService.showTopNotification(
      context: context,
      message:
          'Product catalog editing is locked by shop owner for this device.',
      isError: true,
    );
    return false;
  }

  Future<void> _confirmDeleteProduct(Product product) async {
    if (!_ensureCanManageProducts()) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Delete "${product.name}"?'),
          content: const Text(
            'Are you sure you want to delete this product? This action cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('DELETE'),
            ),
          ],
        );
      },
    );

    if (confirm == true && product.id != null) {
      await widget.productRepository.deleteProduct(product.id!);
      await _load();
      if (mounted) {
        TopNotificationService.showTopNotification(
          context: context,
          message: '${product.name} deleted',
        );
      }
    }
  }

  Future<void> _confirmDeleteAllProducts() async {
    if (!_ensureCanManageProducts()) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete ALL Products?'),
          content: const Text(
            'Are you sure you want to delete ALL products from the database? This cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('DELETE ALL'),
            ),
          ],
        );
      },
    );

    if (confirm == true) {
      await widget.productRepository.deleteAllProducts();
      await _load();
      if (mounted) {
        TopNotificationService.showTopNotification(
          context: context,
          message: 'All products deleted.',
        );
      }
    }
  }

  Future<void> _exportProductsCatalog() async {
    try {
      await ExcelProductService.exportCatalogToExcel(_products);
    } catch (e) {
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Could not export catalog: $e',
        isError: true,
      );
    }
  }

  Future<void> _confirmAllStalePrices(List<Product> staleProducts) async {
    if (!_ensureCanManageProducts() || staleProducts.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Confirm ${staleProducts.length} Stale Rates?'),
        content: Text(
          'Mark all ${staleProducts.length} stale product rates as currently verified? Their stale-rate caution badge will be cleared today.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm All'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    var updated = 0;
    for (final p in staleProducts) {
      if (p.id != null) {
        await widget.productRepository.confirmProductPrice(p.id!);
        updated++;
      }
    }
    await _load();
    if (!mounted) return;
    TopNotificationService.showTopNotification(
      context: context,
      message: 'Verified $updated stale product rate(s).',
    );
  }

  Future<void> _showImportOptions() async {
    final canManage = ShopSyncService.instance.canManageProducts;
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: <Widget>[
              if (canManage)
                ListTile(
                  leading:
                      const Icon(Icons.file_upload_outlined, color: Colors.teal),
                  title: const Text('Upload Excel / CSV File'),
                  subtitle: const Text(
                      'Add products in bulk from .xlsx or .csv'),
                  onTap: () {
                    Navigator.pop(context);
                    _importProductsFile();
                  },
                ),
              if (_products.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.file_download_outlined,
                      color: Colors.green),
                  title: const Text('Export Products Catalog (.xlsx)'),
                  subtitle: Text(
                      'Export all ${_products.length} products & rates to Excel'),
                  onTap: () {
                    Navigator.pop(context);
                    _exportProductsCatalog();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.download_outlined, color: Colors.blue),
                title: const Text('Download Sample Excel Template'),
                subtitle:
                    const Text('Get a sample template file with correct columns'),
                onTap: () {
                  Navigator.pop(context);
                  ExcelProductService.shareSampleTemplate();
                },
              ),
              if (canManage && _products.isNotEmpty) ...[
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.delete_sweep_outlined,
                      color: Colors.red),
                  title: const Text('Delete All Products'),
                  subtitle: const Text('Clear all products from the catalog'),
                  onTap: () {
                    Navigator.pop(context);
                    _confirmDeleteAllProducts();
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _importProductsFile() async {
    if (!_ensureCanManageProducts()) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv'],
      );
      if (result == null ||
          result.files.isEmpty ||
          result.files.first.path == null) {
        return;
      }

      final file = File(result.files.first.path!);
      final products = await ExcelProductService.parseProductsFromFile(file);

      if (!mounted) return;

      if (products.isEmpty) {
        TopNotificationService.showTopNotification(
          context: context,
          message:
              'No valid products found in the file. Please check column headers or download the sample template.',
          isError: true,
        );
        return;
      }

      final selectedIndices = List<int>.generate(products.length, (i) => i).toSet();
      String previewFilter = '';

      // Show upgraded pre-import preview dialog
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) {
          return StatefulBuilder(
            builder: (ctx, setPreviewState) {
              final filtered = <int>[];
              for (int i = 0; i < products.length; i++) {
                final p = products[i];
                if (previewFilter.isEmpty ||
                    p.name.toLowerCase().contains(previewFilter.toLowerCase()) ||
                    p.category.toLowerCase().contains(previewFilter.toLowerCase())) {
                  filtered.add(i);
                }
              }

              return AlertDialog(
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.table_view_rounded, color: Colors.teal),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Import ${products.length} Products',
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                          Text('${selectedIndices.length} selected to import',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                        ],
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: double.maxFinite,
                  height: 380,
                  child: Column(
                    children: [
                      TextField(
                        decoration: InputDecoration(
                          hintText: 'Search parsed products...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onChanged: (val) {
                          setPreviewState(() => previewFilter = val.trim());
                        },
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton(
                            onPressed: () {
                              setPreviewState(() {
                                if (selectedIndices.length == products.length) {
                                  selectedIndices.clear();
                                } else {
                                  selectedIndices.addAll(List.generate(products.length, (i) => i));
                                }
                              });
                            },
                            child: Text(selectedIndices.length == products.length
                                ? 'Deselect All'
                                : 'Select All (${products.length})'),
                          ),
                          Text('${filtered.length} visible',
                              style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                        ],
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (context, idx) {
                            final i = filtered[idx];
                            final p = products[i];
                            final isChecked = selectedIndices.contains(i);
                            final optionsSummary = p.configuration.steps
                                .map((s) => '${s.label}: ${s.values.length}')
                                .join(' • ');

                            return CheckboxListTile(
                              dense: true,
                              value: isChecked,
                              contentPadding: EdgeInsets.zero,
                              title: Text(p.name,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade100,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(p.category,
                                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        p.configuration.basePrice > 0
                                            ? 'Rate: ₹${p.configuration.basePrice.toStringAsFixed(2)} / ${p.configuration.defaultUnit}'
                                            : 'Unit: ${p.configuration.defaultUnit}',
                                        style: TextStyle(fontSize: 11, color: Colors.teal.shade800),
                                      ),
                                    ],
                                  ),
                                  if (optionsSummary.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        optionsSummary,
                                        style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                      ),
                                    ),
                                ],
                              ),
                              onChanged: (val) {
                                setPreviewState(() {
                                  if (val == true) {
                                    selectedIndices.add(i);
                                  } else {
                                    selectedIndices.remove(i);
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('CANCEL'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                    onPressed: selectedIndices.isEmpty
                        ? null
                        : () => Navigator.pop(context, true),
                    child: Text('IMPORT ${selectedIndices.length} PRODUCTS'),
                  ),
                ],
              );
            },
          );
        },
      );

      if (confirm == true && selectedIndices.isNotEmpty) {
        setState(() => _loading = true);
        final selectedProducts = [for (final idx in selectedIndices) products[idx]];
        final count = await widget.productRepository.upsertProductsBatch(selectedProducts);
        await _load();
        if (mounted) {
          TopNotificationService.showTopNotification(
            context: context,
            message: 'Successfully imported $count products!',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        TopNotificationService.showTopNotification(
          context: context,
          message: 'Error importing file: $e',
          isError: true,
        );
      }
    }
  }

  Future<ProductStep?> _editChoices(ProductStep step) async {
    final controller = TextEditingController();
    final choices = <String>[...step.values];

    List<String> getPresetsForStep(String key) {
      final k = key.toLowerCase();
      if (k.contains('weight') || k.contains('size')) {
        return const [
          '500ml',
          '1 Litre',
          '4 Litre',
          '10 Litre',
          '20 Litre',
          '100g',
          '250g',
          '500g',
          '1 kg',
          '5 kg'
        ];
      }
      if (k.contains('colour') || k.contains('color')) {
        return const [
          'White',
          'Black',
          'Red',
          'Blue',
          'Yellow',
          'Green',
          'Grey',
          'Brown',
          'Golden'
        ];
      }
      if (k.contains('brand')) {
        return const [
          'Asian Paints',
          'Berger',
          'Nerolac',
          'Dulux',
          'Pidilite',
          'Tata'
        ];
      }
      if (k.contains('type')) {
        return const [
          'Standard',
          'Premium',
          'Economy',
          'Matte',
          'Gloss',
          'Heavy Duty'
        ];
      }
      return const [];
    }

    final presets = getPresetsForStep(step.key);

    try {
      return await showDialog<ProductStep>(
        context: context,
        builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          void addChoicesFromText(String raw) {
            final tokens = raw
                .split(RegExp(r'[,;\n]'))
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty);
            if (tokens.isEmpty) return;
            setDialogState(() {
              for (final t in tokens) {
                if (!choices.contains(t)) {
                  choices.add(t);
                }
              }
              controller.clear();
            });
          }

          return AlertDialog(
            title: Text('Configure ${step.label}'),
            content: SizedBox(
              width: 380,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: controller,
                            autofocus: true,
                            decoration: InputDecoration(
                              labelText: 'Add ${step.label}',
                              hintText: 'Type values (or comma separated, e.g. 1L, 4L, 10L)',
                            ),
                            onSubmitted: (val) => addChoicesFromText(val),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () =>
                              addChoicesFromText(controller.text),
                          child: const Text('ADD'),
                        ),
                      ],
                    ),
                    if (presets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Quick presets (tap to add):',
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                            color: Colors.teal),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: presets.map((preset) {
                          final added = choices.contains(preset);
                          return ActionChip(
                            label: Text(preset),
                            avatar: Icon(
                              added ? Icons.check : Icons.add,
                              size: 14,
                              color: added ? Colors.teal : Colors.grey.shade700,
                            ),
                            backgroundColor: added
                                ? Colors.teal.shade50
                                : Colors.grey.shade100,
                            onPressed: () {
                              setDialogState(() {
                                if (!choices.contains(preset)) {
                                  choices.add(preset);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      'Added choices (${choices.length}):',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    if (choices.isEmpty)
                      const Text('No choices added yet.',
                          style: TextStyle(color: Colors.grey))
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: choices.asMap().entries.map(
                              (entry) => Chip(
                                label: Text(entry.value),
                                deleteIcon:
                                    const Icon(Icons.close, size: 16),
                                onDeleted: () => setDialogState(
                                  () => choices.removeAt(entry.key),
                                ),
                              ),
                            ).toList(),
                      ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('CANCEL'),
              ),
              FilledButton(
                onPressed: choices.isEmpty
                    ? null
                    : () =>
                        Navigator.pop(context, step.copyWith(values: choices)),
                child: const Text('SAVE CHOICES'),
              ),
            ],
          );
        },
      ),
    );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _editProduct({Product? product}) async {
    if (!ShopSyncService.instance.canManageProducts) {
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Product editing is locked by shop owner for this device.',
        isError: true,
      );
      return;
    }
    final name = TextEditingController(text: product?.name ?? '');
    final categoryCtrl =
        TextEditingController(text: product?.category ?? 'General');
    final price = TextEditingController(
      text: product == null || product.configuration.basePrice == 0
          ? ''
          : product.configuration.basePrice.toString(),
    );

    // Normalize unit names to strip duplicates like "Pieces" vs "Piece"
    String? unit = product?.configuration.defaultUnit != null
        ? ExcelProductService.normalizeUnit(product!.configuration.defaultUnit!)
        : null;

    final selectedUnits = <String>{
      for (final u in product?.configuration.unitOptions ?? <String>[])
        ExcelProductService.normalizeUnit(u)
    }.where((u) => _units.contains(u)).toSet();

    final customConversions = <String, double>{};
    if (product != null) {
      product.configuration.unitConversions.forEach((k, v) {
        customConversions[ExcelProductService.normalizeUnit(k)] = v;
      });
    }

    final variantPrices = Map<String, double>.from(
      product?.configuration.variantPrices ?? <String, double>{},
    );

    for (final u in selectedUnits) {
      customConversions.putIfAbsent(u, () => _defaultConversion(u));
    }
    final steps = <ProductStep>[...?product?.configuration.steps];

    // Determine default primary pricing key (e.g. Weight or Size if present, or first step)
    String? primaryPricingKey;
    for (final s in steps) {
      final k = s.key.toLowerCase();
      if (k.contains('weight') || k.contains('size')) {
        primaryPricingKey = s.key;
        break;
      }
    }
    primaryPricingKey ??= steps.isNotEmpty ? steps.first.key : null;

    String pricingMode = steps.isNotEmpty ? 'by_attribute' : 'base_only';

    // Map of attribute-level prices (e.g. '1 Litre': 350, '4 Litre': 1200)
    final attributePrices = <String, double>{};
    for (final s in steps) {
      for (final val in s.values) {
        if (variantPrices.containsKey(val) && variantPrices[val]! > 0) {
          attributePrices[val] = variantPrices[val]!;
        } else {
          for (final entry in variantPrices.entries) {
            if (entry.key.contains(val) && entry.value > 0) {
              attributePrices[val] = entry.value;
              break;
            }
          }
        }
      }
    }

    final conversionControllers = <String, TextEditingController>{};
    final quickFillControllers = <String, TextEditingController>{};
    final attributeControllers = <String, TextEditingController>{};
    final variantControllers = <String, TextEditingController>{};

    final bool? saved;
    try {
      saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final combinations = _generateCombinations(steps);
          if (primaryPricingKey == null && steps.isNotEmpty) {
            primaryPricingKey = steps.first.key;
          }

          ProductStep? currentPrimaryStep;
          if (steps.isNotEmpty) {
            currentPrimaryStep = steps.firstWhere(
              (s) => s.key == primaryPricingKey,
              orElse: () => steps.first,
            );
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(product == null ? 'Add Product' : 'Edit Product',
                            style: Theme.of(context).textTheme.headlineSmall),
                        if (product != null)
                          IconButton(
                            icon: const Icon(Icons.delete_forever,
                                color: Colors.red),
                            tooltip: 'Delete Product',
                            onPressed: () {
                              Navigator.pop(context);
                              _confirmDeleteProduct(product);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // CARD 1: Basic Info & Units
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.inventory_2_outlined,
                                  size: 20, color: Color(0xFF0F766E)),
                              SizedBox(width: 8),
                              Text('1. Basic Details & Units',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15)),
                            ],
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: name,
                            autofocus: product == null,
                            decoration: const InputDecoration(
                              labelText: 'Product Name *',
                              hintText: 'e.g. Asian Paints Royale / Welding Rod',
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: categoryCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Category',
                                    hintText: 'e.g. Paints, Hardware',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: price,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Base Price',
                                    prefixText: '₹ ',
                                    hintText: 'Optional',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              'Paints',
                              'Hardware',
                              'Tools',
                              'Electrical',
                              'Sanitary',
                              'General'
                            ].map((cat) {
                              final sel = categoryCtrl.text.trim() == cat;
                              return ChoiceChip(
                                label: Text(cat),
                                selected: sel,
                                onSelected: (val) {
                                  if (val) {
                                    setSheetState(
                                        () => categoryCtrl.text = cat);
                                  }
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          const Text('Available Units:',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _units.map((value) {
                              return FilterChip(
                                label: Text(value),
                                selected: selectedUnits.contains(value),
                                onSelected: (selected) {
                                  setSheetState(() {
                                    if (selected) {
                                      selectedUnits.add(value);
                                      customConversions.putIfAbsent(value,
                                          () => _defaultConversion(value));
                                      unit ??= value;
                                    } else {
                                      selectedUnits.remove(value);
                                      if (unit == value) {
                                        unit = selectedUnits.isNotEmpty
                                            ? selectedUnits.first
                                            : null;
                                      }
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          if (selectedUnits.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 10),
                            ...selectedUnits.map((u) {
                              final factorCtrl = conversionControllers.putIfAbsent(
                                u,
                                () => TextEditingController(
                                  text: (customConversions[u] ??
                                          _defaultConversion(u))
                                      .toString(),
                                ),
                              );
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      flex: 2,
                                      child: Text('1 $u =',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13)),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: TextField(
                                        controller: factorCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: const InputDecoration(
                                          isDense: true,
                                          suffixText: 'pcs/units',
                                        ),
                                        onChanged: (val) {
                                          final numVal = double.tryParse(val);
                                          if (numVal != null && numVal > 0) {
                                            customConversions[u] = numVal;
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // CARD 2: Options & Steps (Size/Weight, Colour, Brand...)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.tune,
                                  size: 20, color: Color(0xFF0F766E)),
                              SizedBox(width: 8),
                              Text('2. Options & Variants (Size, Colour...)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Select attributes for this product (e.g. Weight/Size, Colour):',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _questions.entries.map((entry) {
                              final selected =
                                  steps.any((step) => step.key == entry.key);
                              return FilterChip(
                                  label: Text(entry.value),
                                  selected: selected,
                                  onSelected: (isSelected) async {
                                    if (!isSelected) {
                                      setSheetState(() {
                                        steps.removeWhere(
                                            (step) => step.key == entry.key);
                                        if (primaryPricingKey == entry.key) {
                                          primaryPricingKey = steps.isNotEmpty
                                              ? steps.first.key
                                              : null;
                                        }
                                      });
                                      return;
                                    }
                                    final step = await _editChoices(ProductStep(
                                        key: entry.key,
                                        label: entry.value,
                                        type: 'select'));
                                    if (step != null) {
                                      setSheetState(() => steps.add(step));
                                    }
                                  });
                            }).toList(),
                          ),
                          if (steps.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            ...steps.asMap().entries.map((entry) => Card(
                                  elevation: 0,
                                  color: Colors.grey.shade50,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      side: BorderSide(
                                          color: Colors.grey.shade300)),
                                  child: ListTile(
                                    dense: true,
                                    title: Text(entry.value.label,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    subtitle: Text(
                                      entry.value.values.join(' • '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    onTap: () async {
                                      final step =
                                          await _editChoices(entry.value);
                                      if (step != null) {
                                        setSheetState(
                                            () => steps[entry.key] = step);
                                      }
                                    },
                                  ),
                                )),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // CARD 3: Smart Pricing Setup (Addresses Paint/Color pricing!)
                    if (steps.isNotEmpty && combinations.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.teal.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.currency_rupee,
                                      size: 18, color: Color(0xFF0F766E)),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  '3. Set Rates & Pricing',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Pricing Strategy Mode Selector
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ChoiceChip(
                                  label: const Text(
                                      '🌟 Price by Attribute (e.g. Size/Weight)'),
                                  selected: pricingMode == 'by_attribute',
                                  onSelected: (sel) {
                                    if (sel) {
                                      setSheetState(
                                          () => pricingMode = 'by_attribute');
                                    }
                                  },
                                ),
                                ChoiceChip(
                                  label: const Text('🎨 Grouped Combinations'),
                                  selected: pricingMode == 'matrix',
                                  onSelected: (sel) {
                                    if (sel) {
                                      setSheetState(
                                          () => pricingMode = 'matrix');
                                    }
                                  },
                                ),
                                ChoiceChip(
                                  label: const Text('🏷️ Base Price Only'),
                                  selected: pricingMode == 'base_only',
                                  onSelected: (sel) {
                                    if (sel) {
                                      setSheetState(
                                          () => pricingMode = 'base_only');
                                    }
                                  },
                                ),
                              ],
                            ),

                            // MODE 1: Price by Attribute (e.g. Weight/Size)
                            if (pricingMode == 'by_attribute' &&
                                currentPrimaryStep != null) ...[
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  const Text(
                                    'Price determined by:',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13),
                                  ),
                                  const SizedBox(width: 10),
                                  DropdownButton<String>(
                                    value: steps.any((s) =>
                                            s.key == primaryPricingKey)
                                        ? primaryPricingKey
                                        : steps.first.key,
                                    items: steps
                                        .map((s) => DropdownMenuItem(
                                            value: s.key, child: Text(s.label)))
                                        .toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        setSheetState(
                                            () => primaryPricingKey = val);
                                      }
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.teal.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border:
                                      Border.all(color: Colors.teal.shade200),
                                ),
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.auto_awesome,
                                        color: Colors.teal, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Set rate once for each ${currentPrimaryStep.label}. All colours/other choices will share this same rate automatically!',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.teal.shade900,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              ...currentPrimaryStep.values.map((val) {
                                final curVal = attributePrices[val] ?? 0;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 3,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              val,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 14),
                                            ),
                                            Text(
                                              'Applies to all colours for $val',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey.shade600),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: TextField(
                                          controller: attributeControllers.putIfAbsent(
                                            val,
                                            () => TextEditingController(
                                              text: curVal > 0
                                                  ? (curVal % 1 == 0
                                                      ? curVal.toInt().toString()
                                                      : curVal.toString())
                                                  : '',
                                            ),
                                          ),
                                          keyboardType: const TextInputType
                                              .numberWithOptions(
                                              decimal: true),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            prefixText: '₹ ',
                                            hintText: 'Enter rate',
                                            border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                          ),
                                          onChanged: (v) {
                                            final p = double.tryParse(v);
                                            if (p != null && p > 0) {
                                              attributePrices[val] = p;
                                              variantPrices[val] = p;
                                              for (final combo
                                                  in combinations) {
                                                final tokens = combo.split(" • ").map((t) => t.trim().toLowerCase()).toSet();
                                                  if (tokens.contains(val.trim().toLowerCase())) {
                                                    variantPrices[combo] = p;
                                                }
                                              }
                                            } else {
                                              attributePrices.remove(val);
                                              variantPrices.remove(val);
                                              for (final combo
                                                  in combinations) {
                                                final tokens = combo.split(" • ").map((t) => t.trim().toLowerCase()).toSet();
                                                  if (tokens.contains(val.trim().toLowerCase())) {
                                                    variantPrices.remove(combo);
                                                }
                                              }
                                            }
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                              const SizedBox(height: 8),
                              ExpansionTile(
                                shape: const Border(),
                                collapsedShape: const Border(),
                                  tilePadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.tune,
                                      size: 18, color: Colors.teal),
                                  title: const Text(
                                    'Special shade overrides (Optional)',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.teal),
                                  ),
                                  children: [
                                    const Text(
                                      'If a specific shade has a different rate, you can override it below:',
                                      style: TextStyle(
                                          fontSize: 11, color: Colors.grey),
                                    ),
                                    const SizedBox(height: 8),
                                    ...combinations.map((combo) {
                                      final p = variantPrices[combo];
                                      return Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 6),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              flex: 3,
                                              child: Text(combo,
                                                  style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: TextField(
                                                controller: variantControllers.putIfAbsent(
                                                  'override_$combo',
                                                  () => TextEditingController(
                                                    text: p != null && p > 0
                                                        ? (p % 1 == 0
                                                            ? p.toInt().toString()
                                                            : p.toString())
                                                        : '',
                                                  ),
                                                ),
                                                keyboardType:
                                                    const TextInputType
                                                        .numberWithOptions(
                                                        decimal: true),
                                                decoration: InputDecoration(
                                                  isDense: true,
                                                  prefixText: '₹ ',
                                                  hintText: 'Rate',
                                                  border: OutlineInputBorder(
                                                      borderRadius:
                                                          BorderRadius
                                                              .circular(8)),
                                                ),
                                                onChanged: (v) {
                                                  final parsed =
                                                      double.tryParse(v);
                                                  if (parsed != null &&
                                                      parsed > 0) {
                                                    variantPrices[combo] =
                                                        parsed;
                                                  } else {
                                                    variantPrices
                                                        .remove(combo);
                                                  }
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                            ]
                            // MODE 2: Grouped Combinations with Quick Fill
                            else if (pricingMode == 'matrix' &&
                                currentPrimaryStep != null) ...[
                              const SizedBox(height: 12),
                              const Text(
                                'Grouped by option. Use "APPLY ALL" to quickly set rates for all colours in that size:',
                                style:
                                    TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                              const SizedBox(height: 10),
                              ...currentPrimaryStep.values.map((groupVal) {
                                final groupCombos = combinations
                                    .where((c) => c.contains(groupVal))
                                    .toList();
                                final quickFillCtrl = quickFillControllers.putIfAbsent(
                                  groupVal,
                                  () => TextEditingController(),
                                );
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side:
                                        BorderSide(color: Colors.grey.shade300),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                groupVal,
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold,
                                                    fontSize: 14),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 80,
                                              child: TextField(
                                                controller: quickFillCtrl,
                                                keyboardType:
                                                    const TextInputType
                                                        .numberWithOptions(
                                                        decimal: true),
                                                decoration:
                                                    const InputDecoration(
                                                  isDense: true,
                                                  hintText: '₹ Rate',
                                                  contentPadding:
                                                      EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 6),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            FilledButton.tonal(
                                              style: FilledButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 6),
                                                visualDensity:
                                                    VisualDensity.compact,
                                              ),
                                              onPressed: () {
                                                final p = double.tryParse(
                                                    quickFillCtrl.text.trim());
                                                if (p != null && p > 0) {
                                                  setSheetState(() {
                                                    attributePrices[
                                                        groupVal] = p;
                                                    variantPrices[groupVal] =
                                                        p;
                                                    for (final c
                                                        in groupCombos) {
                                                      variantPrices[c] = p;
                                                      final cCtrl = variantControllers['matrix_$c'];
                                                      if (cCtrl != null) {
                                                        cCtrl.text = p % 1 == 0 ? p.toInt().toString() : p.toString();
                                                      }
                                                    }
                                                  });
                                                }
                                              },
                                              child: const Text('APPLY ALL',
                                                  style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ),
                                          ],
                                        ),
                                        const Divider(),
                                        ...groupCombos.map((combo) {
                                          final cur = variantPrices[combo] ??
                                              attributePrices[groupVal];
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 4),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  flex: 3,
                                                  child: Text(combo,
                                                      style: const TextStyle(
                                                          fontSize: 12)),
                                                ),
                                                Expanded(
                                                  flex: 2,
                                                  child: TextField(
                                                    controller: variantControllers.putIfAbsent(
                                                      'matrix_$combo',
                                                      () => TextEditingController(
                                                        text: cur != null &&
                                                                cur > 0
                                                            ? (cur % 1 == 0
                                                                ? cur
                                                                    .toInt()
                                                                    .toString()
                                                                : cur.toString())
                                                            : '',
                                                      ),
                                                    ),
                                                    keyboardType:
                                                        const TextInputType
                                                            .numberWithOptions(
                                                            decimal: true),
                                                    decoration:
                                                        const InputDecoration(
                                                      isDense: true,
                                                      prefixText: '₹ ',
                                                      hintText: 'Rate',
                                                    ),
                                                    onChanged: (v) {
                                                      final p =
                                                          double.tryParse(v);
                                                      if (p != null && p > 0) {
                                                        variantPrices[combo] =
                                                            p;
                                                      } else {
                                                        variantPrices
                                                            .remove(combo);
                                                      }
                                                    },
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                            ]
                            // MODE 3: Base Price Only
                            else ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                  border:
                                      Border.all(color: Colors.blue.shade200),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.info_outline,
                                        color: Colors.blue.shade800, size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'All options will share the Base Price (₹ ${price.text.isNotEmpty ? price.text : "0"}) entered in Section 1.',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.blue.shade900),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.check),
                        label: const Text('SAVE PRODUCT'),
                        onPressed: () async {
                          if (name.text.trim().isEmpty) {
                            TopNotificationService.showTopNotification(
                              context: context,
                              message: 'Please enter a product name.',
                              isError: true,
                            );
                            return;
                          }

                          final parsedPrice =
                              double.tryParse(price.text.trim()) ?? 0.0;

                          // Clean up steps - filter out any empty steps without values
                          final validSteps =
                              steps.where((s) => s.values.isNotEmpty).toList();

                          // Ensure all attribute-level prices map to combinations without duplicating lowercase keys
                          if (pricingMode == 'by_attribute') {
                            for (final entry in attributePrices.entries) {
                              if (entry.value > 0) {
                                variantPrices[entry.key] = entry.value;
                                for (final combo in combinations) {
                                  final tokens = combo.split(" • ").map((t) => t.trim().toLowerCase()).toSet();
                                  if (tokens.contains(entry.key.trim().toLowerCase()) && !variantPrices.containsKey(combo)) {
                                    variantPrices[combo] = entry.value;
                                  }
                                }
                              }
                            }
                          }

                          await widget.productRepository.upsertProduct(Product(
                            id: product?.id,
                            name: name.text.trim(),
                            category: categoryCtrl.text.trim().isNotEmpty
                                ? categoryCtrl.text.trim()
                                : 'General',
                            isActive: product?.isActive ?? true,
                            needsReview: false,
                            priceUpdatedAt: DateTime.now(),
                            configuration: ProductConfiguration(
                                steps: validSteps,
                                defaultUnit: unit ??
                                    (selectedUnits.isNotEmpty
                                        ? selectedUnits.first
                                        : 'Piece'),
                                unitOptions: selectedUnits.toList(),
                                basePrice: parsedPrice,
                                unitConversions: <String, double>{
                                  for (final selected in selectedUnits)
                                    selected: customConversions[selected] ??
                                        _defaultConversion(selected),
                                },
                                variantPrices: variantPrices),
                          ));
                          if (context.mounted) Navigator.pop(context, true);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    } finally {
      name.dispose();
      categoryCtrl.dispose();
      price.dispose();
      for (final c in conversionControllers.values) {
        c.dispose();
      }
      for (final c in quickFillControllers.values) {
        c.dispose();
      }
      for (final c in variantControllers.values) {
        c.dispose();
      }
      for (final c in attributeControllers.values) {
        c.dispose();
      }
    }
    if (saved == true) await _load();
  }

  Future<void> _showQuickPriceDialog(Product product) async {
    if (!_ensureCanManageProducts()) return;
    final saved = await showEditProductRateDialog(
      context: context,
      product: product,
      productRepository: widget.productRepository,
    );
    if (saved == true && mounted) {
      await _load();
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Rate updated for "${product.name}".',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManage = ShopSyncService.instance.canManageProducts;
    final filter = _search.text.trim().toLowerCase();
    final expandedTerms = filter.isEmpty
        ? const <String>[]
        : <String>{
            filter,
            ...AppLocalizations.reverseCatalogSearchTerms(filter),
          }.toList();
    final reviewCount = _products.where((p) => p.needsReview).length;
    final cutoff =
        DateTime.now().subtract(Duration(days: widget.staleThresholdDays));
    final staleProducts = _products.where((p) {
      final lastDate = p.priceUpdatedAt ?? p.createdAt;
      if (lastDate == null) return true;
      return lastDate.isBefore(cutoff);
    }).toList();
    final staleCount = staleProducts.length;

    final products = _products.where((product) {
      if (_onlyNeedsReview && !product.needsReview) return false;
      if (_onlyStalePrices) {
        final lastDate = product.priceUpdatedAt ?? product.createdAt;
        if (lastDate != null && !lastDate.isBefore(cutoff)) return false;
      }
      if (expandedTerms.isEmpty) return true;
      final hay = '${product.name} ${product.category}'.toLowerCase();
      return expandedTerms.any(hay.contains);
    }).toList();

    final s = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('manageProductsTitle')),
        actions: [
          if (_products.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.file_download_outlined),
              tooltip: 'Export Catalog (.xlsx)',
              onPressed: _exportProductsCatalog,
            ),
          if (canManage)
            IconButton(
              icon: const Icon(Icons.file_upload_outlined),
              tooltip: s.t('importExcelCsv'),
              onPressed: _showImportOptions,
            ),
        ],
      ),
      floatingActionButton: canManage
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'import_excel_fab',
                  onPressed: _showImportOptions,
                  backgroundColor: Colors.teal.shade700,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: Text(s.t('importExcel')),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.extended(
                  heroTag: 'add_product_fab',
                  onPressed: () => _editProduct(),
                  icon: const Icon(Icons.add),
                  label: Text(s.t('addProduct')),
                ),
              ],
            )
          : null,
      body: Column(children: <Widget>[
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SearchBar(
              controller: _search,
              hintText: s.t('searchProductsHint'),
              leading: const Icon(Icons.search),
              trailing: [
                if (_search.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear, size: 20),
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      _onSearchChanged('');
                    },
                  ),
                IconButton(
                  icon: const Icon(Icons.mic_none),
                  tooltip: s.t('voiceSearch'),
                  onPressed: () async {
                    final spoken =
                        await VoiceSearchService.instance.recordSpeech(
                      context,
                      title: s.t('voiceSearch'),
                      hint: s.t('searchProductsHint'),
                    );
                    if (spoken != null && spoken.isNotEmpty && mounted) {
                      _search.text = spoken;
                      _onSearchChanged(spoken);
                    }
                  },
                ),
              ],
              onChanged: _onSearchChanged,
            )),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  label: Text('${s.t('allLabel')} (${_products.length})'),
                  selected: !_onlyNeedsReview && !_onlyStalePrices,
                  onSelected: (_) => setState(() {
                    _onlyNeedsReview = false;
                    _onlyStalePrices = false;
                  }),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: reviewCount > 0
                      ? const Icon(Icons.warning_amber_rounded,
                          size: 14, color: Color(0xFFB45309))
                      : null,
                  label: Text(
                    '${s.t('filterNeedsReview')} ($reviewCount)',
                    style: TextStyle(
                      color: reviewCount > 0 && _onlyNeedsReview
                          ? const Color(0xFFB45309)
                          : null,
                      fontWeight: reviewCount > 0 ? FontWeight.bold : null,
                    ),
                  ),
                  backgroundColor:
                      reviewCount > 0 ? const Color(0xFFFEF3C7) : null,
                  selected: _onlyNeedsReview,
                  onSelected: (_) => setState(() {
                    _onlyNeedsReview = true;
                    _onlyStalePrices = false;
                  }),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: staleCount > 0
                      ? const Icon(Icons.price_change_outlined,
                          size: 14, color: Color(0xFFB45309))
                      : null,
                  label: Text(
                    '${s.t('filterOldRates')} >${widget.staleThresholdDays}d ($staleCount)',
                    style: TextStyle(
                      color: staleCount > 0 && _onlyStalePrices
                          ? const Color(0xFFB45309)
                          : null,
                      fontWeight: staleCount > 0 ? FontWeight.bold : null,
                    ),
                  ),
                  backgroundColor:
                      staleCount > 0 ? const Color(0xFFFFFBEB) : null,
                  selected: _onlyStalePrices,
                  onSelected: (_) => setState(() {
                    _onlyStalePrices = true;
                    _onlyNeedsReview = false;
                  }),
                ),
                if (canManage && _onlyStalePrices && staleCount > 0) ...[
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.done_all,
                        size: 16, color: Color(0xFF0F766E)),
                    label: Text(
                      'Confirm All ($staleCount)',
                      style: const TextStyle(
                        color: Color(0xFF0F766E),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    backgroundColor: const Color(0xFFCCFBF1),
                    onPressed: () => _confirmAllStalePrices(staleProducts),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 140),
                    itemCount: products.length > _visibleCount
                        ? _visibleCount + 1
                        : products.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      if (products.length > _visibleCount &&
                          index == _visibleCount) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Center(
                            child: OutlinedButton.icon(
                              onPressed: () => setState(() {
                                _visibleCount += _pageSize;
                              }),
                              icon: const Icon(Icons.expand_more),
                              label: Text(
                                'Show More Products ($_visibleCount / ${products.length})',
                              ),
                            ),
                          ),
                        );
                      }
                      final product = products[index];
                      final lastDate = product.priceUpdatedAt ?? product.createdAt;
                      final isStale = lastDate == null || lastDate.isBefore(cutoff);
                      final daysOld = lastDate != null
                          ? DateTime.now().difference(lastDate).inDays
                          : widget.staleThresholdDays;

                      return Card(
                          child: ListTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                product.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            if (product.needsReview) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color: const Color(0xFFF59E0B)),
                                ),
                                child: const Text(
                                  'Needs Review',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                            if (isStale) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color: const Color(0xFFFCD34D)),
                                ),
                                child: Text(
                                  'Rate >$daysOld d',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFB45309),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.configuration.steps.isEmpty
                                  ? 'Quantity only • ${product.category.isNotEmpty ? '${product.category} • ' : ''}${product.configuration.defaultUnit ?? 'Piece'}'
                                  : '${product.configuration.steps.map((s) => s.label).where((l) => l.isNotEmpty).join(', ')} • ${product.configuration.defaultUnit ?? 'Piece'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade600),
                            ),
                            const SizedBox(height: 3),
                            InkWell(
                              onTap: () => _showQuickPriceDialog(product),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isStale
                                      ? const Color(0xFFFEF3C7)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isStale
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFFCBD5E1),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      isStale
                                          ? 'Old Rate: ${_formatProductPrice(product)}'
                                          : 'Rate: ${_formatProductPrice(product)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isStale
                                            ? const Color(0xFFB45309)
                                            : const Color(0xFF0F766E),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.edit,
                                      size: 11,
                                      color: isStale
                                          ? const Color(0xFFB45309)
                                          : const Color(0xFF0F766E),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (canManage) ...[
                              IconButton(
                                icon: const Icon(Icons.currency_rupee,
                                    color: Color(0xFF0F766E), size: 20),
                                tooltip: 'Quick Edit Rate',
                                onPressed: () => _showQuickPriceDialog(product),
                              ),
                              if (isStale)
                                IconButton(
                                  icon: const Icon(Icons.price_check,
                                      color: Color(0xFF0F766E), size: 20),
                                  tooltip: 'Confirm price is current & correct',
                                  onPressed: () async {
                                    if (!_ensureCanManageProducts()) return;
                                    if (product.id != null) {
                                      await widget.productRepository
                                          .confirmProductPrice(product.id!);
                                      await _load();
                                      if (context.mounted) {
                                        TopNotificationService
                                            .showTopNotification(
                                          context: context,
                                          message:
                                              'Price verified for "${product.name}". Stale alert cleared.',
                                          duration: const Duration(seconds: 2),
                                        );
                                      }
                                    }
                                  },
                                ),
                              if (product.needsReview)
                                IconButton(
                                  icon: const Icon(Icons.done_all,
                                      color: Color(0xFF0F766E), size: 20),
                                  tooltip: 'Mark as Reviewed',
                                  onPressed: () async {
                                    if (!_ensureCanManageProducts()) return;
                                    if (product.id != null) {
                                      await widget.productRepository
                                          .markProductReviewed(product.id!);
                                      await _load();
                                    }
                                  },
                                ),
                            ],
                            Switch(
                                value: product.isActive,
                                onChanged: canManage
                                    ? (value) async {
                                        if (!_ensureCanManageProducts()) return;
                                        final pid = product.id;
                                        if (pid == null) return;
                                        await widget.productRepository
                                            .setProductActive(pid, value);
                                        await _load();
                                      }
                                    : null),
                            if (canManage)
                              IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: Colors.red),
                                tooltip: 'Delete Product',
                                onPressed: () => _confirmDeleteProduct(product),
                              ),
                          ],
                        ),
                        onTap: () => _editProduct(product: product),
                      ));
                    },
                  )),
      ]),
    );
  }
}
