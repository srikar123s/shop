import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shop/models/customer_rate_history.dart';

/// Opens a lightweight dialog to override an order item's unit price for the
/// current customer/order without altering the catalog max rate.
Future<double?> showCustomItemRateDialog({
  required BuildContext context,
  required String title,
  required String unit,
  required double currentPrice,
  required double catalogMaxPrice,
  CustomerLastRate? lastRate,
}) {
  return showDialog<double>(
    context: context,
    builder: (_) => _CustomItemRateDialog(
      title: title,
      unit: unit,
      currentPrice: currentPrice,
      catalogMaxPrice: catalogMaxPrice,
      lastRate: lastRate,
    ),
  );
}

class _CustomItemRateDialog extends StatefulWidget {
  const _CustomItemRateDialog({
    required this.title,
    required this.unit,
    required this.currentPrice,
    required this.catalogMaxPrice,
    this.lastRate,
  });

  final String title;
  final String unit;
  final double currentPrice;
  final double catalogMaxPrice;
  final CustomerLastRate? lastRate;

  @override
  State<_CustomItemRateDialog> createState() => _CustomItemRateDialogState();
}

class _CustomItemRateDialogState extends State<_CustomItemRateDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.currentPrice > 0
          ? CustomerRateComparisonChips.formatPrice(widget.currentPrice)
          : '',
    );
    if (_ctrl.text.isNotEmpty) {
      _ctrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _ctrl.text.length,
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = double.tryParse(_ctrl.text.trim());
    if (parsed == null || parsed <= 0) {
      setState(() {
        _errorText = 'Enter a rate greater than 0';
      });
      return;
    }
    Navigator.pop(context, parsed);
  }

  @override
  Widget build(BuildContext context) {
    final lastVal = widget.lastRate?.unitPrice ?? 0.0;
    final catalogMax = widget.catalogMaxPrice;

    return AlertDialog(
      title: Text(
        widget.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'Custom Rate per ${widget.unit} (₹)',
                prefixText: '₹ ',
                border: const OutlineInputBorder(),
                isDense: true,
                errorText: _errorText,
              ),
            ),
            if (lastVal > 0 || catalogMax > 0) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (lastVal > 0)
                    ActionChip(
                      label: Text(
                        'Last: ₹${CustomerRateComparisonChips.formatPrice(lastVal)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                      backgroundColor: const Color(0xFFF0FDFA),
                      side: const BorderSide(color: Color(0xFF5EEAD4)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _ctrl.text =
                            CustomerRateComparisonChips.formatPrice(lastVal);
                        setState(() => _errorText = null);
                      },
                    ),
                  if (catalogMax > 0)
                    ActionChip(
                      label: Text(
                        'Max: ₹${CustomerRateComparisonChips.formatPrice(catalogMax)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF92400E),
                        ),
                      ),
                      backgroundColor: const Color(0xFFFFFBEB),
                      side: const BorderSide(color: Color(0xFFFCD34D)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _ctrl.text =
                            CustomerRateComparisonChips.formatPrice(catalogMax);
                        setState(() => _errorText = null);
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF0F766E),
          ),
          onPressed: _submit,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

/// Displays compact status & 1-tap rate switching controls comparing the active
/// [currentPrice] against a customer's [lastRate] and the catalog [catalogMaxPrice].
class CustomerRateComparisonChips extends StatelessWidget {
  const CustomerRateComparisonChips({
    super.key,
    required this.currentPrice,
    required this.catalogMaxPrice,
    this.lastRate,
    this.onSelectRate,
    this.showDateOnLast = false,
    this.catalogRaisedAfterLastOrder = false,
  });

  final double currentPrice;
  final double catalogMaxPrice;
  final CustomerLastRate? lastRate;
  final ValueChanged<double>? onSelectRate;
  final bool showDateOnLast;
  final bool catalogRaisedAfterLastOrder;

  static String formatPrice(double value) {
    if (value % 1 == 0) return value.toInt().toString();
    final twoDec = value.toStringAsFixed(2);
    return twoDec.endsWith('0')
        ? value.toStringAsFixed(1)
        : twoDec;
  }

  static bool _approxEqual(double a, double b) => (a - b).abs() < 0.01;

  @override
  Widget build(BuildContext context) {
    final last = lastRate;
    final hasLast = last != null && last.unitPrice > 0;
    final hasMax = catalogMaxPrice > 0;

    final isAtLast = hasLast && _approxEqual(currentPrice, last.unitPrice);
    final isAtMax = hasMax && _approxEqual(currentPrice, catalogMaxPrice);
    final lastDiffersFromMax =
        hasLast && (!hasMax || !_approxEqual(last.unitPrice, catalogMaxPrice));

    // If neither a differing last rate nor a custom deviation from max exists, keep quiet.
    if (!lastDiffersFromMax && (!hasMax || isAtMax || currentPrice <= 0)) {
      return const SizedBox.shrink();
    }

    final chips = <Widget>[];

    if (isAtLast && lastDiffersFromMax) {
      final dateLabel = showDateOnLast
          ? ' (${DateFormat('dd MMM').format(last.orderDate)})'
          : '';
      chips.add(
        _StatusPill(
          label: 'Last Rate$dateLabel',
          bgColor: const Color(0xFFF0FDFA),
          borderColor: const Color(0xFF99F6E4),
          textColor: const Color(0xFF0F766E),
        ),
      );
    } else if (isAtMax && hasLast && lastDiffersFromMax) {
      chips.add(
        _StatusPill(
          label: 'Max Rate',
          bgColor: const Color(0xFFF1F5F9),
          borderColor: const Color(0xFFCBD5E1),
          textColor: const Color(0xFF334155),
        ),
      );
    }

    if (hasMax && !isAtMax) {
      final raised = catalogRaisedAfterLastOrder && hasLast;
      chips.add(
        _RateActionChip(
          prefix: raised
              ? 'Max raised ↑ ₹${formatPrice(catalogMaxPrice)}'
              : 'Max: ₹${formatPrice(catalogMaxPrice)}',
          actionLabel: 'Use Max',
          leadingIcon: raised ? Icons.trending_up_rounded : null,
          bgColor:
              raised ? const Color(0xFFFEF3C7) : const Color(0xFFFFFBEB),
          borderColor:
              raised ? const Color(0xFFF59E0B) : const Color(0xFFFCD34D),
          textColor:
              raised ? const Color(0xFF78350F) : const Color(0xFF92400E),
          actionBgColor:
              raised ? const Color(0xFFB45309) : const Color(0xFFD97706),
          onTap: onSelectRate == null ? null : () => onSelectRate!(catalogMaxPrice),
        ),
      );
    }

    if (hasLast && !isAtLast && lastDiffersFromMax) {
      chips.add(
        _RateActionChip(
          prefix: 'Last: ₹${formatPrice(last.unitPrice)}',
          actionLabel: 'Use Last',
          bgColor: const Color(0xFFF0FDFA),
          borderColor: const Color(0xFF5EEAD4),
          textColor: const Color(0xFF115E59),
          actionBgColor: const Color(0xFF0F766E),
          onTap: onSelectRate == null ? null : () => onSelectRate!(last.unitPrice),
        ),
      );
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.bgColor,
    required this.borderColor,
    required this.textColor,
  });

  final String label;
  final Color bgColor;
  final Color borderColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}

class _RateActionChip extends StatelessWidget {
  const _RateActionChip({
    required this.prefix,
    required this.actionLabel,
    required this.bgColor,
    required this.borderColor,
    required this.textColor,
    required this.actionBgColor,
    this.leadingIcon,
    this.onTap,
  });

  final String prefix;
  final String actionLabel;
  final Color bgColor;
  final Color borderColor;
  final Color textColor;
  final Color actionBgColor;
  final IconData? leadingIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.only(left: 7, right: 3, top: 2, bottom: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingIcon != null) ...[
            Icon(leadingIcon, size: 12, color: textColor),
            const SizedBox(width: 3),
          ],
          Text(
            prefix,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: actionBgColor,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                actionLabel,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: content,
    );
  }
}
