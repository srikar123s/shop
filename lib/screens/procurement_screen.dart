import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shop/models/order.dart';
import 'package:shop/repositories/customer_repository.dart';
import 'package:shop/repositories/order_repository.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/screens/order_details_screen.dart';
import 'package:shop/services/shop_customization_service.dart';
import 'package:shop/services/top_notification_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class ProcurementScreen extends StatefulWidget {
  const ProcurementScreen({
    super.key,
    required this.orderRepository,
    required this.customerRepository,
    required this.productRepository,
  });

  final OrderRepository orderRepository;
  final CustomerRepository customerRepository;
  final ProductRepository productRepository;

  @override
  State<ProcurementScreen> createState() => _ProcurementScreenState();
}

class _ProcurementScreenState extends State<ProcurementScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  List<ProcurementItem> _items = [];
  bool _loading = true;
  String _selectedCategory = 'ALL';
  bool _groupByItem = false;

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _loadItems();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadItems() async {
    setState(() => _loading = true);
    try {
      final items = await widget.orderRepository
          .getProcurementItems(query: _searchController.text);
      if (!mounted) return;
      setState(() {
        _items = items;
        if (_selectedCategory != 'ALL' && !_categories.contains(_selectedCategory)) {
          _selectedCategory = 'ALL';
        }
        _loading = false;
      });
    } catch (e, stack) {
      debugPrint('Error loading procurement items: $e\n$stack');
      if (!mounted) return;
      setState(() {
        _items = [];
        _loading = false;
      });
    }
  }

  String _formatQty(double qty) =>
      qty % 1 == 0 ? qty.toInt().toString() : qty.toString();

  String _formatPendingByUnit(List<ProcurementItem> items) {
    final byUnit = <String, double>{};
    for (final i in items) {
      final u = i.unit.trim().isNotEmpty ? i.unit.trim() : 'Unit';
      byUnit[u] = (byUnit[u] ?? 0.0) + i.quantityPending;
    }
    final entries = byUnit.entries.toList();
    if (entries.length == 1) {
      return '${_formatQty(entries.first.value)} ${entries.first.key} pending delivery';
    }
    return entries
        .take(3)
        .map((e) => '${_formatQty(e.value)} ${e.key}')
        .join(' + ') +
        (entries.length > 3 ? ' + … pending' : ' pending delivery');
  }

  String _getItemCategory(ProcurementItem item) {
    if (item.productSnapshot.isNotEmpty) {
      try {
        final map = jsonDecode(item.productSnapshot) as Map<String, dynamic>;
        final cat = map['category'] as String?;
        if (cat != null && cat.trim().isNotEmpty) return cat.trim();
      } catch (_) {
        // Safe fallback if snapshot is not valid JSON
      }
    }
    return item.itemName.split(' ').first;
  }

  List<String> get _categories {
    final set = <String>{'ALL'};
    for (final item in _items) {
      set.add(_getItemCategory(item));
    }
    return set.toList();
  }

  List<ProcurementItem> get _filteredItems {
    if (_selectedCategory == 'ALL') return _items;
    return _items.where((i) => _getItemCategory(i) == _selectedCategory).toList();
  }

  Future<void> _markItemProcured(ProcurementItem item) async {
    await HapticFeedback.mediumImpact();
    await widget.orderRepository.markItemAsProcured(
      itemId: item.itemId,
      orderId: item.orderId,
    );
    if (!mounted) return;
    TopNotificationService.showTopNotification(
      context: context,
      message:
          '✅ ${item.itemName} (${_formatQty(item.quantityPending)} ${item.unit}) marked as procured.',
      actionLabel: 'UNDO',
      onAction: () async {
        await widget.orderRepository.undoMarkItemAsProcured(
          itemId: item.itemId,
          orderId: item.orderId,
        );
        if (mounted) await _loadItems();
      },
      duration: const Duration(seconds: 4),
    );
    await _loadItems();
  }

  Future<void> _markGroupProcured(List<ProcurementItem> groupItems) async {
    await HapticFeedback.mediumImpact();
    for (final item in groupItems) {
      await widget.orderRepository.markItemAsProcured(
        itemId: item.itemId,
        orderId: item.orderId,
      );
    }
    if (!mounted) return;
    final sample = groupItems.first;
    final totalQty = groupItems.fold<double>(0, (s, i) => s + i.quantityPending);
    TopNotificationService.showTopNotification(
      context: context,
      message:
          '✅ Marked ${sample.itemName} (${_formatQty(totalQty)} ${sample.unit}) procured.',
      actionLabel: 'UNDO',
      onAction: () async {
        for (final item in groupItems) {
          await widget.orderRepository.undoMarkItemAsProcured(
            itemId: item.itemId,
            orderId: item.orderId,
          );
        }
        if (mounted) await _loadItems();
      },
      duration: const Duration(seconds: 4),
    );
    await _loadItems();
  }

  String _groupKeyForItem(ProcurementItem item) {
    final opts = item.options.map((o) => o.trim().toLowerCase()).toList()..sort();
    return '${item.itemName.trim().toLowerCase()}|${item.unit.trim().toLowerCase()}|${opts.join(',')}';
  }

  Future<void> _confirmMarkAllProcured() async {
    if (_items.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mark All as Procured?'),
        content: Text(
          'This will mark all ${_items.length} pending item(s) as procured in the procurement list. Existing customer bills remain unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Mark All Procured'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await HapticFeedback.heavyImpact();
      await widget.orderRepository.markAllItemsAsProcured();
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: '🎉 All items marked as procured!',
      );
      await _loadItems();
    }
  }

  
  Future<void> _shareProcurementList() async {
    await HapticFeedback.lightImpact();
    if (_items.isEmpty) return;
    final shopName = ShopCustomizationService.instance.shopName;
    final dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    final sb = StringBuffer();
    sb.writeln('📋 *PROCUREMENT LIST (OUT OF STOCK ITEMS)*');
    sb.writeln('🏪 *$shopName*');
    sb.writeln('📅 $dateStr');
    sb.writeln('────────────────────────');
    sb.writeln('Total items needed: ${_items.length}');
    sb.writeln('');

    // Group items by category for easy shopping in market
    final Map<String, List<ProcurementItem>> grouped = {};
    for (final item in _items) {
      final cat = _getItemCategory(item);
      grouped.putIfAbsent(cat, () => []).add(item);
    }

    grouped.forEach((cat, items) {
      sb.writeln('📁 *${cat.toUpperCase()}*');
      final Map<String, List<ProcurementItem>> merged = {};
      for (final item in items) {
        merged.putIfAbsent(_groupKeyForItem(item), () => []).add(item);
      }
      int count = 1;
      for (final group in merged.values) {
        final sample = group.first;
        final totalPending =
            group.fold<double>(0.0, (s, i) => s + i.quantityPending);
        final opts =
            sample.options.isNotEmpty ? ' (${sample.options.join(', ')})' : '';
        final ordersSuffix = group.length > 1 ? ' [${group.length} orders]' : '';
        sb.writeln(
            '  $count. *${sample.itemName}*$opts: *${_formatQty(totalPending)} ${sample.unit}*$ordersSuffix');
        count++;
      }
      sb.writeln('');
    });

    sb.writeln('────────────────────────');
    sb.writeln('Generated via Hardware Shop Notebook');

    final text = Uri.encodeComponent(sb.toString());
    final url = Uri.parse('whatsapp://send?text=$text');
    final webUrl = Uri.parse('https://api.whatsapp.com/send?text=$text');

    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else if (await canLaunchUrl(webUrl)) {
      await launchUrl(webUrl, mode: LaunchMode.externalApplication);
    } else {
      await Share.share(sb.toString(), subject: 'Procurement List');
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayedItems = _filteredItems;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Procurement List',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_items.isNotEmpty)
            IconButton(
              tooltip: 'Mark All as Procured',
              icon: const Icon(Icons.done_all_rounded, color: Color(0xFF0F766E)),
              onPressed: _confirmMarkAllProcured,
            ),
          IconButton(
            tooltip: 'Share via WhatsApp',
            icon: const Icon(Icons.share_rounded, color: Colors.green),
            onPressed: _items.isEmpty ? null : _shareProcurementList,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadItems,
          ),
        ],
      ),
      body: Column(
        children: [
          // Header Summary Card
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F766E), Color(0xFF115E59)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F766E).withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.inventory_2_outlined,
                      color: Colors.white, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_items.length} Item(s) to Procure',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _items.isEmpty
                            ? 'All orders are fully fulfilled! 🎉'
                            : _formatPendingByUnit(_items),
                        style: TextStyle(
                          color: Colors.teal.shade100,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_items.isNotEmpty)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0F766E),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    onPressed: _shareProcurementList,
                    icon: const Icon(Icons.send_rounded, size: 14),
                    label: const Text('Share'),
                  ),
              ],
            ),
          ),

          // Search Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search items, customer, order #...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          _loadItems();
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: Colors.grey.shade100,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: _onSearchChanged,
            ),
          ),

          // Group by Item Toggle + Category Filter Chips
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  FilterChip(
                    avatar: Icon(
                      Icons.layers_outlined,
                      size: 15,
                      color: _groupByItem ? Colors.white : const Color(0xFF0F766E),
                    ),
                    selected: _groupByItem,
                    showCheckmark: false,
                    label: const Text('Group Similar Items'),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color:
                          _groupByItem ? Colors.white : const Color(0xFF0F766E),
                    ),
                    backgroundColor: const Color(0xFFF0FDFA),
                    selectedColor: const Color(0xFF0F766E),
                    side: const BorderSide(color: Color(0xFF99F6E4)),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    onSelected: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _groupByItem = v);
                    },
                  ),
                  if (_categories.length > 2) ...[
                    const SizedBox(width: 8),
                    ..._categories.map((cat) {
                      final isSel = cat == _selectedCategory;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          selected: isSel,
                          showCheckmark: false,
                          label: Text(cat),
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                isSel ? FontWeight.bold : FontWeight.w600,
                            color: isSel ? Colors.white : Colors.grey.shade800,
                          ),
                          backgroundColor: Colors.grey.shade100,
                          selectedColor: const Color(0xFF0F766E),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedCategory = cat);
                          },
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),

          // Item List
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : displayedItems.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.check_circle_outline_rounded,
                                size: 64, color: Colors.green.shade400),
                            const SizedBox(height: 12),
                            const Text(
                              'No Items to Procure',
                              style: TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _items.isEmpty
                                  ? 'All active orders have items fully given.'
                                  : 'No items in $_selectedCategory category.',
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      )
                    : _groupByItem
                        ? Builder(
                            builder: (context) {
                              final groupedMap =
                                  <String, List<ProcurementItem>>{};
                              for (final it in displayedItems) {
                                groupedMap
                                    .putIfAbsent(
                                        _groupKeyForItem(it), () => [])
                                    .add(it);
                              }
                              final groups = groupedMap.values.toList();
                              return RefreshIndicator(
                                onRefresh: _loadItems,
                                child: ListView.separated(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 8, 16, 24),
                                  itemCount: groups.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, idx) {
                                    final group = groups[idx];
                                    final sample = group.first;
                                    final totalQty = group.fold<double>(
                                        0.0, (s, i) => s + i.quantityPending);
                                    final customers = group
                                        .map((i) =>
                                            '${i.customerName} (${i.formattedOrderId})')
                                        .toSet()
                                        .join(', ');
                                    return Card(
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        side: const BorderSide(
                                            color: Color(0xFFE2E8F0)),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              sample.itemName,
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            if (sample.options.isNotEmpty)
                                              Padding(
                                                padding:
                                                    const EdgeInsets.only(top: 2),
                                                child: Text(
                                                  sample.options.join(' • '),
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      color:
                                                          Colors.grey.shade700),
                                                ),
                                              ),
                                            const SizedBox(height: 4),
                                            Text(
                                              '${group.length} ${group.length == 1 ? 'order' : 'orders'}: $customers',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: Colors.grey.shade700),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 12,
                                                      vertical: 6),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFFFEF2F2),
                                                    borderRadius:
                                                        BorderRadius.circular(8),
                                                    border: Border.all(
                                                        color: const Color(
                                                            0xFFFECACA)),
                                                  ),
                                                  child: Text(
                                                    'Total: ${_formatQty(totalQty)} ${sample.unit}',
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.bold,
                                                      color: Color(0xFFB91C1C),
                                                    ),
                                                  ),
                                                ),
                                                FilledButton.icon(
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFF0F766E),
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                  ),
                                                  onPressed: () =>
                                                      _markGroupProcured(group),
                                                  icon: const Icon(
                                                      Icons.done_all,
                                                      size: 15),
                                                  label: const Text(
                                                      'Mark Group Procured',
                                                      style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              );
                            },
                          )
                        : RefreshIndicator(
                            onRefresh: _loadItems,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                              itemCount: displayedItems.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final item = displayedItems[index];
                                final ageInDays = DateTime.now()
                                    .difference(item.createdAt)
                                    .inDays;
                                final isOver3Days = ageInDays >= 3;

                                return Card(
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: BorderSide(
                                      color: isOver3Days
                                          ? Colors.red.shade300
                                          : const Color(0xFFE2E8F0),
                                      width: isOver3Days ? 1.5 : 1,
                                    ),
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () async {
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (_) => OrderDetailsScreen(
                                            orderId: item.orderId,
                                            orderRepository:
                                                widget.orderRepository,
                                            customerRepository:
                                                widget.customerRepository,
                                            productRepository:
                                                widget.productRepository,
                                          ),
                                        ),
                                      );
                                      if (mounted) await _loadItems();
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          // Top row: Item Name + Age tag
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      item.itemName,
                                                      style: const TextStyle(
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                    if (item.options.isNotEmpty)
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .only(top: 2),
                                                        child: Text(
                                                          item.options
                                                              .join(' • '),
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            color: Colors
                                                                .grey.shade700,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                              if (isOver3Days)
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 8,
                                                      vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: Colors.red.shade50,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                    border: Border.all(
                                                        color: Colors
                                                            .red.shade200),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                          Icons
                                                              .warning_amber_rounded,
                                                          size: 13,
                                                          color: Colors
                                                              .red.shade700),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        '$ageInDays days old',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color: Colors
                                                              .red.shade700,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            '${item.customerName} • ${item.formattedOrderId}${item.customerAddress != null && item.customerAddress!.isNotEmpty ? ' • ${item.customerAddress}' : ''} • ${DateFormat('dd MMM').format(item.createdAt)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.teal.shade800,
                                            ),
                                          ),
                                          const SizedBox(height: 10),

                                          // Item quantity to procure and quick actions row
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.center,
                                            children: [
                                              // Highlighted quantity to procure
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 6),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFFEF2F2),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                      color: const Color(
                                                          0xFFFECACA),
                                                      width: 1),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Icon(
                                                      Icons
                                                          .shopping_bag_outlined,
                                                      size: 15,
                                                      color: Color(0xFFDC2626),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      '${_formatQty(item.quantityPending)} ${item.unit} to Procure',
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color:
                                                            Color(0xFFB91C1C),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              // Action button: Mark Procured
                                              FilledButton.icon(
                                                style: FilledButton.styleFrom(
                                                  backgroundColor:
                                                      const Color(0xFF0F766E),
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 12,
                                                      vertical: 6),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                ),
                                                onPressed: () =>
                                                    _markItemProcured(item),
                                                icon: const Icon(
                                                    Icons.check_circle_outline,
                                                    size: 15),
                                                label: const Text(
                                                  'Mark Procured',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
