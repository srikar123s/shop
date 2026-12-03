import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shop/models/customer_rate_history.dart';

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
  });

  final double currentPrice;
  final double catalogMaxPrice;
  final CustomerLastRate? lastRate;
  final ValueChanged<double>? onSelectRate;
  final bool showDateOnLast;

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
      chips.add(
        _RateActionChip(
          prefix: 'Max: ₹${formatPrice(catalogMaxPrice)}',
          actionLabel: 'Use Max',
          bgColor: const Color(0xFFFFFBEB),
          borderColor: const Color(0xFFFCD34D),
          textColor: const Color(0xFF92400E),
          actionBgColor: const Color(0xFFD97706),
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
    this.onTap,
  });

  final String prefix;
  final String actionLabel;
  final Color bgColor;
  final Color borderColor;
  final Color textColor;
  final Color actionBgColor;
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
          Text(
            prefix,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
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
