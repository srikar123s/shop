import 'package:flutter/material.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/models/customer_rate_history.dart';
import 'package:shop/models/order.dart';
import 'package:shop/models/product.dart';
import 'package:shop/services/shop_sync_service.dart';
import 'package:shop/widgets/customer_rate_badge.dart';
import 'package:shop/widgets/large_action_button.dart';
import 'package:shop/widgets/quantity_selector.dart';

class ProductOptionsScreen extends StatefulWidget {
  const ProductOptionsScreen({
    super.key,
    required this.product,
    this.initial,
    this.customerRateHistory,
  });

  final Product product;
  final DraftOrderItem? initial;
  final CustomerRateHistory? customerRateHistory;

  @override
  State<ProductOptionsScreen> createState() => _ProductOptionsScreenState();
}

class _ProductOptionsScreenState extends State<ProductOptionsScreen> {
  late final Map<String, String> _selected;
  int _step = 0;
  double _quantity = 1;
  late String _unit;
  double? _overrideUnitPrice;
  String? _overrideContext;

  List<ProductStep> get _steps => widget.product.configuration.steps;

  String get _currentPriceContext {
    final sortedKeys = _selected.keys.toList()..sort();
    final opts = sortedKeys.map((k) => '$k=${_selected[k]}').join('||');
    return '${_unit.trim().toLowerCase()}|$opts';
  }

  @override
  void initState() {
    super.initState();
    _selected =
        Map<String, String>.from(widget.initial?.options ?? <String, String>{});
    _quantity = widget.initial?.quantity ?? 1;
    _step = (widget.initial != null && widget.initial!.options.isNotEmpty)
        ? _steps.length
        : 0;
    _unit = widget.initial?.unit ??
        widget.product.configuration.defaultUnit ??
        (widget.product.configuration.unitOptions.isNotEmpty
            ? widget.product.configuration.unitOptions.first
            : 'Unit');
    final initialPrice = widget.initial?.unitPrice;
    if (initialPrice != null && initialPrice > 0) {
      _overrideUnitPrice = initialPrice;
      _overrideContext = _currentPriceContext;
    }
  }

  void _nextStep(String value) {
    final step = _steps[_step];
    setState(() {
      _selected[step.key] = value;
      if (_overrideContext != _currentPriceContext) {
        _overrideUnitPrice = null;
      }
      if (_step < _steps.length - 1) {
        _step += 1;
      } else {
        _step = _steps.length;
      }
    });
  }

  double _calculateCatalogMaxPrice() {
    return widget.product.configuration.resolveCatalogUnitPrice(
      unit: _unit,
      options: _selected,
    );
  }

  CustomerLastRate? _getCustomerLastRate() {
    return widget.customerRateHistory?.findRate(
      productId: widget.product.id,
      itemName: widget.product.name,
      unit: _unit,
      options: _selected,
    );
  }

  double _calculateUnitPrice() {
    if (_overrideUnitPrice != null &&
        _overrideContext == _currentPriceContext) {
      return _overrideUnitPrice!;
    }
    final lastRate = _getCustomerLastRate();
    if (lastRate != null && lastRate.unitPrice > 0) {
      return lastRate.unitPrice;
    }
    return _calculateCatalogMaxPrice();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final stepDone = _step >= _steps.length;
    final unitOptions = widget.product.configuration.unitOptions;
    final breadcrumb = <String>[
      s.catalog(widget.product.name),
      ..._selected.values.map(s.catalog)
    ];
    final catalogMaxPrice = _calculateCatalogMaxPrice();
    final lastRate = _getCustomerLastRate();
    final calculatedUnitPrice = _calculateUnitPrice();

    return Scaffold(
      appBar: AppBar(title: Text(s.catalog(widget.product.name))),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              breadcrumb.join(' → '),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (!stepDone) ...<Widget>[
              Text(
                s.catalog(_steps[_step].label),
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 2,
                  ),
                  itemCount: _steps[_step].values.length,
                  itemBuilder: (context, i) {
                    final value = _steps[_step].values[i];
                    return FilledButton.tonal(
                      onPressed: () => _nextStep(value),
                      child: Text(
                        s.catalog(value),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15),
                      ),
                    );
                  },
                ),
              ),
            ] else ...<Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    s.t('quantity'),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  if (calculatedUnitPrice > 0 || ShopSyncService.instance.canChangePrice)
                    InkWell(
                      onTap: ShopSyncService.instance.canChangePrice
                          ? () async {
                              final edited = await showCustomItemRateDialog(
                                context: context,
                                title: breadcrumb.join(' • '),
                                unit: _unit,
                                currentPrice: calculatedUnitPrice,
                                catalogMaxPrice: catalogMaxPrice,
                                lastRate: lastRate,
                              );
                              if (edited != null && mounted) {
                                setState(() {
                                  _overrideUnitPrice = edited;
                                  _overrideContext = _currentPriceContext;
                                });
                              }
                            }
                          : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              calculatedUnitPrice > 0
                                  ? '₹${calculatedUnitPrice.toStringAsFixed(2)} / $_unit'
                                  : 'Set Rate / $_unit',
                              style: TextStyle(
                                color: Colors.teal.shade800,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (ShopSyncService.instance.canChangePrice) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.edit_outlined,
                                size: 15,
                                color: Colors.teal.shade700,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              CustomerRateComparisonChips(
                currentPrice: calculatedUnitPrice,
                catalogMaxPrice: catalogMaxPrice,
                lastRate: lastRate,
                catalogRaisedAfterLastOrder:
                    widget.product.isCatalogRateRaisedSince(
                  lastOrderDate: lastRate?.orderDate,
                  catalogMaxPrice: catalogMaxPrice,
                  lastUnitPrice: lastRate?.unitPrice ?? 0.0,
                ),
                onSelectRate: ShopSyncService.instance.canChangePrice
                    ? (val) => setState(() {
                          _overrideUnitPrice = val;
                          _overrideContext = _currentPriceContext;
                        })
                    : null,
              ),
              const SizedBox(height: 12),
              QuantitySelector(
                  value: _quantity,
                  onChanged: (v) => setState(() => _quantity = v),
                  min: 1),
              QuantityPresets(
                onSelected: (value) => setState(() => _quantity = value),
              ),
              const SizedBox(height: 16),
              if (unitOptions.isNotEmpty) ...[
                Text(
                  s.t('unit'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: unitOptions.map((e) {
                    final isSelected = _unit == e;
                    return ChoiceChip(
                      label: Text(e),
                      selected: isSelected,
                      selectedColor: const Color(0xFF0F766E),
                      backgroundColor: Colors.grey.shade100,
                      labelStyle: TextStyle(
                        color: isSelected ? Colors.white : const Color(0xFF334155),
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        fontSize: 13,
                      ),
                      side: BorderSide(
                        color: isSelected ? const Color(0xFF0F766E) : Colors.grey.shade300,
                      ),
                      onSelected: (selected) {
                        if (selected) setState(() => _unit = e);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
              ],
              const Spacer(),
              LargeActionButton(
                label: s.t('addItem'),
                onTap: () {
                  final unitPrice = _calculateUnitPrice();
                  final item = DraftOrderItem(
                    productId: widget.product.id,
                    itemName: widget.product.name,
                    options: _selected,
                    quantity: _quantity,
                    unit: _unit,
                    unitPrice: unitPrice > 0 ? unitPrice : null,
                    unitFactor:
                        widget.product.configuration.unitConversions[_unit] ??
                            1,
                  );
                  Navigator.pop(context, item);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
