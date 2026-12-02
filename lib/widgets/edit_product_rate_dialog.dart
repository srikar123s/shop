import 'package:flutter/material.dart';
import 'package:shop/models/product.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/services/top_notification_service.dart';

/// Shared quick rate editor dialog for both single-price (`basePrice`)
/// and multi-variant (`variantPrices`) products.
///
/// Returns `true` if the product was updated and saved, `false`/`null` otherwise.
Future<bool?> showEditProductRateDialog({
  required BuildContext context,
  required Product product,
  required ProductRepository productRepository,
}) async {
  if (product.id == null) return false;

  final cfg = product.configuration;
  final unit = cfg.defaultUnit ?? 'pcs';

  final Map<String, double> validVariants = <String, double>{};
  cfg.variantPrices.forEach((key, val) {
    if (val > 0) validVariants[key] = val;
  });

  final bool hasVariants = validVariants.isNotEmpty;
  final TextEditingController baseCtrl = TextEditingController(
    text: cfg.basePrice > 0
        ? (cfg.basePrice % 1 == 0
            ? cfg.basePrice.toInt().toString()
            : cfg.basePrice.toStringAsFixed(2))
        : '',
  );

  final Map<String, TextEditingController> variantCtrls = {
    for (final entry in validVariants.entries)
      entry.key: TextEditingController(
        text: entry.value % 1 == 0
            ? entry.value.toInt().toString()
            : entry.value.toStringAsFixed(2),
      ),
  };

  bool? saved;
  try {
    saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update Rate • ${product.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasVariants
                    ? 'Update prices per $unit for each variant:'
                    : 'Enter current price per $unit:',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 12),
              if (!hasVariants)
                TextField(
                  controller: baseCtrl,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    prefixText: '₹ ',
                    hintText: 'e.g. 150',
                    labelText: 'Rate / $unit',
                    border: const OutlineInputBorder(),
                  ),
                )
              else
                ...variantCtrls.entries.map((entry) {
                  final cleanLabel = entry.key
                      .split(RegExp(r'__|\s*•\s*'))
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .join(' • ');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: entry.value,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        prefixText: '₹ ',
                        labelText:
                            '${cleanLabel.isEmpty ? entry.key : cleanLabel} / $unit',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0F766E),
            ),
            onPressed: () async {
              if (!hasVariants) {
                final parsed = double.tryParse(baseCtrl.text.trim());
                if (parsed == null || parsed < 0) {
                  TopNotificationService.showTopNotification(
                    context: ctx,
                    message: 'Please enter a valid price.',
                    isError: true,
                  );
                  return;
                }
                final updatedCfg = cfg.copyWith(basePrice: parsed);
                await productRepository.upsertProduct(
                  product.copyWith(
                    configuration: updatedCfg,
                    priceUpdatedAt: DateTime.now(),
                    needsReview: false,
                  ),
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
                return;
              }

              final updatedMap = Map<String, double>.from(cfg.variantPrices);
              for (final entry in variantCtrls.entries) {
                final parsed = double.tryParse(entry.value.text.trim());
                if (parsed == null || parsed <= 0) {
                  TopNotificationService.showTopNotification(
                    context: ctx,
                    message: 'Enter a valid price (> 0) for ${entry.key}.',
                    isError: true,
                  );
                  return;
                }
                updatedMap[entry.key] = parsed;
              }
              final updatedCfg = cfg.copyWith(variantPrices: updatedMap);
              await productRepository.upsertProduct(
                product.copyWith(
                  configuration: updatedCfg,
                  priceUpdatedAt: DateTime.now(),
                  needsReview: false,
                ),
              );
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Save Rate'),
          ),
        ],
      ),
    );
  } finally {
    baseCtrl.dispose();
    for (final c in variantCtrls.values) {
      c.dispose();
    }
  }

  return saved;
}
