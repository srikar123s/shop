import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/models/product.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/services/invoice_pdf_service.dart';
import 'package:shop/services/share_service.dart';
import 'package:shop/services/shop_customization_service.dart';
import 'package:shop/services/shop_sync_service.dart';
import 'package:shop/services/top_notification_service.dart';
import 'package:shop/services/voice_search_service.dart';
import 'package:shop/widgets/edit_product_rate_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

class PriceListScreen extends StatefulWidget {
  const PriceListScreen({super.key, required this.productRepository});

  final ProductRepository productRepository;

  @override
  State<PriceListScreen> createState() => _PriceListScreenState();
}

class _PriceListScreenState extends State<PriceListScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Product> _allProducts = [];
  List<Product> _filteredProducts = [];
  List<PriceChangeEntry> _recentChanges = [];
  Set<int> _recentlyChangedProductIds = {};
  String _selectedCategory = 'All';
  bool _onlyChanged = false;
  List<String> _categories = ['All'];
  bool _loading = true;
  bool _publishingRateCard = false;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    setState(() => _loading = true);
    final products =
        await widget.productRepository.getAllProducts(includeInactive: false);
    final changes =
        await widget.productRepository.getRecentPriceChanges(days: 7);
    if (!mounted) return;

    final cats = {'All', ...products.map((p) => p.category)};
    setState(() {
      _allProducts = products;
      _recentChanges = changes;
      _recentlyChangedProductIds = changes.map((c) => c.productId).toSet();
      _categories = cats.toList();
      _loading = false;
    });
    _filter();
  }

  void _filter() {
    final query = _searchController.text.trim().toLowerCase();
    final reverseTerms = AppLocalizations.reverseCatalogSearchTerms(query);
    setState(() {
      _filteredProducts = _allProducts.where((p) {
        final matchesCat =
            _selectedCategory == 'All' || p.category == _selectedCategory;
        final matchesChanged = !_onlyChanged ||
            (p.id != null && _recentlyChangedProductIds.contains(p.id));
        final pName = p.name.toLowerCase();
        final pCat = p.category.toLowerCase();
        final matchesQuery = query.isEmpty ||
            pName.contains(query) ||
            pCat.contains(query) ||
            reverseTerms.any((t) => pName.contains(t) || pCat.contains(t));
        return matchesCat && matchesChanged && matchesQuery;
      }).toList();
    });
  }

  String _formatRate(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

  List<Map<String, dynamic>> _extractVariantPrices(Product p) {
    final variants = <Map<String, dynamic>>[];
    final seenLabelsLower = <String>{};
    try {
      final config = p.configuration;
      if (config.variantPrices.isNotEmpty) {
        config.variantPrices.forEach((key, price) {
          if (price <= 0) return;
          final parts = key.split(RegExp(r'__|\s*•\s*'));
          final label = parts.map((e) => e.trim()).where((e) => e.isNotEmpty).join(' • ');
          if (label.isEmpty) return;
          if (seenLabelsLower.add(label.toLowerCase())) {
            variants.add({'label': label, 'price': price});
          }
        });
      }
      if (variants.isEmpty && config.basePrice > 0) {
        variants.add({'label': 'Standard', 'price': config.basePrice});
      }
    } catch (_) {
      // Safe fallback if configuration has no variants
    }
    return variants;
  }

  Future<void> _editProductRate(Product product) async {
    if (!ShopSyncService.instance.canManageProducts) {
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Product rate editing is locked by shop owner for this device.',
        isError: true,
      );
      return;
    }
    final saved = await showEditProductRateDialog(
      context: context,
      product: product,
      productRepository: widget.productRepository,
    );
    if (saved == true && mounted) {
      await _loadProducts();
      if (!mounted) return;
      TopNotificationService.showTopNotification(
        context: context,
        message: 'Rate updated for "${product.name}".',
      );
    }
  }

  void _shareItemPrice(Product p, List<Map<String, dynamic>> variants) {
    final defaultUnit = p.configuration.defaultUnit ?? 'pcs';
    final buffer = StringBuffer();
    buffer.writeln('🏷️ *Price Details - ${p.name}*');
    buffer.writeln('Category: ${p.category}');
    buffer.writeln('Default Unit: $defaultUnit');
    buffer.writeln('---------------------------');
    if (variants.isNotEmpty) {
      for (final v in variants) {
        buffer.writeln(
            '• ${v['label']}: ₹ ${(v['price'] as double).toStringAsFixed(2)} / $defaultUnit');
      }
    } else {
      buffer.writeln('Price: Available on request');
    }
    final liveUrl = ShopCustomizationService.instance.isPureOfflineMode
        ? null
        : ShopSyncService.instance.liveRateCardUrl;
    if (liveUrl != null && liveUrl.isNotEmpty) {
      buffer.writeln('🔗 Live Rate Card: $liveUrl');
    }
    buffer.writeln('---------------------------');
    buffer.writeln('Inquire with us for bulk orders!');
    Share.share(buffer.toString());
  }

  Future<void> _publishLiveRateCard() async {
    if (_publishingRateCard) return;
    setState(() => _publishingRateCard = true);
    final sync = ShopSyncService.instance;
    final ok = await sync.publishPublicRateCard();
    if (!mounted) return;
    setState(() => _publishingRateCard = false);
    TopNotificationService.showTopNotification(
      context: context,
      message: ok
          ? 'Live Rate Card published (${sync.lastRateCardPublishedCount} products, ${sync.lastRateCardChangesCount} recent changes).'
          : (sync.lastRateCardPublishError ??
              'Could not publish Live Rate Card. Check Cloud Sync connection.'),
      isError: !ok,
      duration: Duration(seconds: ok ? 3 : 5),
    );
  }

  Future<void> _showLiveRateQrDialog() async {
    final rateUrl = ShopSyncService.instance.liveRateCardUrl;
    final shopCode = ShopSyncService.instance.currentShop?.shopCode ?? '';
    final custom = ShopCustomizationService.instance;
    if (rateUrl == null || rateUrl.isEmpty) {
      TopNotificationService.showTopNotification(
        context: context,
        message:
            'Connect Cloud Sync first to generate a Live Rate Card URL & QR.',
        isError: true,
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Live Rate Card QR & Link'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Customers can scan this QR or bookmark the link to see live rates 24/7 (zero paid services).',
                style: TextStyle(fontSize: 12, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF99F6E4)),
                ),
                child: QrImageView(
                  data: rateUrl,
                  version: QrVersions.auto,
                  size: 180,
                ),
              ),
              const SizedBox(height: 10),
              SelectableText(
                rateUrl,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F766E),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy Link'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: rateUrl));
              Navigator.pop(ctx);
              TopNotificationService.showTopNotification(
                context: context,
                message: 'Live Rate Card link copied!',
              );
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Open Page'),
            onPressed: () async {
              final uri = Uri.parse(rateUrl);
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.print_outlined, size: 16),
            label: const Text('Print Poster'),
            onPressed: () async {
              Navigator.pop(ctx);
              await InvoicePdfService.instance.printCounterRateQrPoster(
                shopName: custom.shopName,
                shopCode: shopCode,
                rateUrl: rateUrl,
                whatsappChannelUrl: custom.whatsappChannelUrl,
                shopPhone: custom.shopPhone,
              );
            },
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              Share.share(
                '🏷️ *${custom.shopName} — Live Rate Card*\nCheck our latest product rates anytime:\n$rateUrl'
                '${custom.whatsappChannelUrl.isNotEmpty ? '\n\n📢 Join WhatsApp Rate Channel:\n${custom.whatsappChannelUrl}' : ''}',
              );
            },
            child: const Text('Share Link'),
          ),
        ],
      ),
    );
  }

  Future<void> _showShareRateChangesSheet() async {
    int selectedDays = 1;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final cutoff = DateTime.now().subtract(Duration(days: selectedDays));
          final filtered = _recentChanges
              .where((c) => !c.changedAt.isBefore(cutoff))
              .toList();
          final windowLabel = selectedDays == 1
              ? 'Today (24h)'
              : 'Last $selectedDays Days';
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Share Rate Changes (WhatsApp Channel / Broadcast)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Creates a Rate Update Poster image + message with your Live Rate Card link. Post once to your WhatsApp Channel or Broadcast Lists.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [1, 3, 7].map((d) {
                    return ChoiceChip(
                      label: Text(d == 1 ? 'Last 24h' : 'Last $d Days'),
                      selected: selectedDays == d,
                      onSelected: (sel) {
                        if (sel) setSheetState(() => selectedDays = d);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                if (filtered.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'No rate edits logged in $windowLabel. Edit any product price to log changes automatically.',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final c = filtered[idx];
                        final variant = (c.variantLabel.isNotEmpty &&
                                c.variantLabel != 'Standard')
                            ? ' (${c.variantLabel})'
                            : '';
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${c.productName}$variant',
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            '₹${_formatRate(c.oldPrice)} → ₹${_formatRate(c.newPrice)} / ${c.unit}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: c.isIncrease
                                  ? Colors.red.shade700
                                  : Colors.teal.shade700,
                            ),
                          ),
                          trailing: Icon(
                            c.isIncrease
                                ? Icons.trending_up_rounded
                                : Icons.trending_down_rounded,
                            color: c.isIncrease
                                ? Colors.red.shade700
                                : Colors.teal.shade700,
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.share_rounded),
                    label: Text(
                      filtered.isEmpty
                          ? 'Share Live Rate Card Link'
                          : 'Share Rate Poster (${filtered.length} Changes)',
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await ShareService.sharePriceChanges(
                        filtered,
                        windowLabel: windowLabel,
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showPastBuyersSheet(
    Product product,
    List<Map<String, dynamic>> variants,
  ) async {
    if (product.id == null) return;
    final buyers = await widget.productRepository.getPastBuyersForProduct(
      productId: product.id!,
      productName: product.name,
      days: 90,
    );
    if (!mounted) return;

    final custom = ShopCustomizationService.instance;
    final unit = product.configuration.defaultUnit ?? 'pcs';
    final rateLines = variants.isNotEmpty
        ? variants
            .map((v) =>
                '• ${v['label']}: ₹${_formatRate(v['price'] as double)}/$unit')
            .join('\n')
        : 'Rate updated at ${custom.shopName}';
    final liveUrl = custom.isPureOfflineMode
        ? null
        : ShopSyncService.instance.liveRateCardUrl;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Past Buyers (90d) • ${product.name}',
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${buyers.length} regular customer(s) found',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                if (buyers.any((b) => (b.phone ?? '').isNotEmpty))
                  TextButton.icon(
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy Numbers'),
                    onPressed: () {
                      final nums = buyers
                          .map((b) => b.phone ?? '')
                          .where((p) => p.isNotEmpty)
                          .join(', ');
                      Clipboard.setData(ClipboardData(text: nums));
                      TopNotificationService.showTopNotification(
                        context: context,
                        message: 'Past buyer phone numbers copied!',
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (buyers.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'No customers purchased "${product.name}" in the last 90 days.',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: buyers.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final b = buyers[idx];
                    final qtyStr = b.totalQuantity % 1 == 0
                        ? b.totalQuantity.toInt().toString()
                        : b.totalQuantity.toStringAsFixed(1);
                    final dateStr = DateFormat('dd MMM').format(b.lastBoughtAt);
                    final digits =
                        (b.phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                    final waPhone =
                        digits.length == 10 ? '91$digits' : digits;

                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(b.customerName,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        '$qtyStr $unit bought (${b.orderCount} orders • Last: $dateStr)'
                        '${(b.phone != null && b.phone!.isNotEmpty) ? '\n${b.phone}' : ''}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: waPhone.length >= 10
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'WhatsApp Rate Update',
                                  icon: const Icon(Icons.chat_rounded,
                                      color: Color(0xFF16A34A)),
                                  onPressed: () async {
                                    final msg =
                                        'Namaste ${b.customerName},\n'
                                        'Latest rate for *${product.name}* at *${custom.shopName}*:\n'
                                        '$rateLines'
                                        '${liveUrl != null ? '\n\nLive Rates: $liveUrl' : ''}';
                                    final uri = Uri.parse(
                                      'https://wa.me/$waPhone?text=${Uri.encodeComponent(msg)}',
                                    );
                                    await launchUrl(uri,
                                        mode: LaunchMode.externalApplication);
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Call',
                                  icon: const Icon(Icons.call_outlined,
                                      color: Color(0xFF0F766E)),
                                  onPressed: () async {
                                    final uri = Uri.parse('tel:$digits');
                                    await launchUrl(uri);
                                  },
                                ),
                              ],
                            )
                          : null,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quick Price List',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Share Rate Changes Poster',
            icon: Badge(
              isLabelVisible: _recentChanges.isNotEmpty,
              label: Text('${_recentChanges.length}'),
              child: const Icon(Icons.campaign_outlined),
            ),
            onPressed: _showShareRateChangesSheet,
          ),
          if (!ShopCustomizationService.instance.isPureOfflineMode)
            IconButton(
              tooltip: 'Live Rate Card QR & Link',
              icon: const Icon(Icons.qr_code_2_rounded),
              onPressed: _showLiveRateQrDialog,
            ),
        ],
      ),
      body: Column(
        children: [
          if (!ShopCustomizationService.instance.isPureOfflineMode &&
              ShopSyncService.instance.liveRateCardUrl != null)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDFA),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF99F6E4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.public_rounded,
                      size: 18, color: Color(0xFF0F766E)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Live Customer Rate Card',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F766E)),
                        ),
                        Text(
                          ShopSyncService.instance.liveRateCardUrl!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: Colors.teal.shade800),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed:
                        _publishingRateCard ? null : _publishLiveRateCard,
                    child: Text(_publishingRateCard ? 'Syncing...' : 'Publish'),
                  ),
                  IconButton(
                    tooltip: 'Show QR & Share',
                    icon: const Icon(Icons.qr_code_rounded,
                        size: 20, color: Color(0xFF0F766E)),
                    onPressed: _showLiveRateQrDialog,
                  ),
                ],
              ),
            ),
          // Search & Voice Search
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search product or category...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_searchController.text.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.clear, size: 20),
                        onPressed: () {
                          _searchController.clear();
                          _filter();
                        },
                      ),
                    IconButton(
                      tooltip: 'Voice Search',
                      icon: const Icon(Icons.mic, color: Color(0xFF0F766E)),
                      onPressed: () async {
                        final text =
                            await VoiceSearchService.instance.recordSpeech(
                          context,
                          title: 'Search Price List',
                          hint: 'Say product name (e.g. Paints, Sponges)...',
                        );
                        if (!mounted) return;
                        if (text != null && text.trim().isNotEmpty) {
                          _searchController.text = text.trim();
                          _filter();
                        }
                      },
                    ),
                  ],
                ),
              ),
              onChanged: (_) => _filter(),
            ),
          ),

          // Category Chips + Rate Changed Filter
          if (_categories.length > 1 || _recentChanges.isNotEmpty)
            SizedBox(
              height: 42,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                children: [
                  if (_recentChanges.isNotEmpty) ...[
                    FilterChip(
                      avatar: Icon(
                        Icons.trending_up_rounded,
                        size: 15,
                        color: _onlyChanged
                            ? Colors.white
                            : const Color(0xFFB45309),
                      ),
                      label: Text('Changed (${_recentlyChangedProductIds.length})'),
                      selected: _onlyChanged,
                      selectedColor: const Color(0xFFB45309),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _onlyChanged
                            ? Colors.white
                            : const Color(0xFF92400E),
                      ),
                      visualDensity: VisualDensity.compact,
                      onSelected: (sel) {
                        setState(() => _onlyChanged = sel);
                        _filter();
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final cat in _categories) ...[
                    ChoiceChip(
                      label: Text(cat),
                      selected: cat == _selectedCategory,
                      onSelected: (selected) {
                        if (selected) {
                          setState(() => _selectedCategory = cat);
                          _filter();
                        }
                      },
                      selectedColor: const Color(0xFF0F766E),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: cat == _selectedCategory
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: cat == _selectedCategory
                            ? Colors.white
                            : Colors.black87,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 8),

          // Price List Content
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filteredProducts.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inventory_2_outlined,
                                size: 52, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            Text('No matching products found',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.grey.shade600)),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: _filteredProducts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final product = _filteredProducts[index];
                          final variants = _extractVariantPrices(product);

                          return Card(
                            elevation: 1,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: Colors.grey.shade200),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF0F766E)
                                              .withValues(alpha: 0.1),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: const Icon(
                                          Icons.sell_outlined,
                                          color: Color(0xFF0F766E),
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              product.name,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${product.category} • Unit: ${product.configuration.defaultUnit ?? "pcs"}',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                            if (product.id != null &&
                                                _recentlyChangedProductIds
                                                    .contains(product.id))
                                              Padding(
                                                padding:
                                                    const EdgeInsets.only(top: 4),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 7,
                                                          vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFFFEF3C7),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: const Text(
                                                    'Rate Updated Recently',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Color(0xFFB45309),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (ShopSyncService
                                          .instance.canManageProducts)
                                        IconButton(
                                          tooltip: 'Edit Rate',
                                          icon: const Icon(Icons.edit_outlined,
                                              size: 20,
                                              color: Color(0xFF0F766E)),
                                          onPressed: () =>
                                              _editProductRate(product),
                                        ),
                                      IconButton(
                                        tooltip: 'Past Buyers (90d)',
                                        icon: const Icon(
                                            Icons.people_outline_rounded,
                                            size: 20,
                                            color: Color(0xFF0F766E)),
                                        onPressed: () => _showPastBuyersSheet(
                                            product, variants),
                                      ),
                                      IconButton(
                                        tooltip: 'Share Price',
                                        icon: const Icon(Icons.share_outlined,
                                            size: 20, color: Color(0xFF0F766E)),
                                        onPressed: () => _shareItemPrice(
                                            product, variants),
                                      ),
                                    ],
                                  ),
                                  if (variants.isNotEmpty) ...[
                                    const Divider(height: 16),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: variants.map((v) {
                                        final pVal = v['price'] as double;
                                        return InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: ShopSyncService
                                                  .instance.canManageProducts
                                              ? () => _editProductRate(product)
                                              : null,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 5),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF1F5F9),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                  color:
                                                      const Color(0xFFE2E8F0)),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  '${v['label']}: ',
                                                  style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600),
                                                ),
                                                Text(
                                                  currency.format(pVal),
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w900,
                                                    color: Color(0xFF0F766E),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
