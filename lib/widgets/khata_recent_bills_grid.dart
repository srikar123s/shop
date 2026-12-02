import 'package:flutter/material.dart';

/// Displays up to 6 latest customer bill amounts in a 3-per-row grid inside
/// Khata Receive Payment dialogs so the user can tap a bill to fill its amount.
class KhataRecentBillsGrid extends StatelessWidget {
  const KhataRecentBillsGrid({
    super.key,
    required this.bills,
    required this.currentAmountText,
    required this.onSelectAmount,
  });

  final List<Map<String, dynamic>> bills;
  final String currentAmountText;
  final ValueChanged<double> onSelectAmount;

  @override
  Widget build(BuildContext context) {
    if (bills.isEmpty) return const SizedBox.shrink();

    final entered = double.tryParse(currentAmountText.trim());
    final rows = <List<Map<String, dynamic>>>[];
    for (var i = 0; i < bills.length && i < 6; i += 3) {
      rows.add(bills.sublist(i, (i + 3) > bills.length ? bills.length : i + 3));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Text(
          'Latest Bills (Tap to clear bill):',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Colors.grey.shade700,
          ),
        ),
        const SizedBox(height: 6),
        for (var rIdx = 0; rIdx < rows.length; rIdx++) ...[
          if (rIdx > 0) const SizedBox(height: 6),
          Row(
            children: [
              for (var cIdx = 0; cIdx < 3; cIdx++) ...[
                if (cIdx > 0) const SizedBox(width: 6),
                if (cIdx < rows[rIdx].length)
                  Expanded(
                    child: _BillAmountTile(
                      label: rows[rIdx][cIdx]['label'] as String? ?? '',
                      amount: (rows[rIdx][cIdx]['amount'] as num).toDouble(),
                      isUnpaid: rows[rIdx][cIdx]['is_unpaid'] == true,
                      isSelected: entered != null &&
                          (entered -
                                  (rows[rIdx][cIdx]['amount'] as num)
                                      .toDouble())
                              .abs() <
                              0.01,
                      onTap: () => onSelectAmount(
                        (rows[rIdx][cIdx]['amount'] as num).toDouble(),
                      ),
                    ),
                  )
                else
                  const Expanded(child: SizedBox.shrink()),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _BillAmountTile extends StatelessWidget {
  const _BillAmountTile({
    required this.label,
    required this.amount,
    required this.isUnpaid,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final double amount;
  final bool isUnpaid;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final amtStr =
        amount % 1 == 0 ? amount.toInt().toString() : amount.toStringAsFixed(2);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF0F766E)
              : (isUnpaid ? const Color(0xFFFFF7ED) : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF0F766E)
                : (isUnpaid
                    ? const Color(0xFFFDBA74)
                    : const Color(0xFFCBD5E1)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: isSelected ? Colors.teal.shade50 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              '₹$amtStr',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: isSelected
                    ? Colors.white
                    : (isUnpaid
                        ? const Color(0xFFC2410C)
                        : const Color(0xFF0F172A)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
