import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shop/models/order.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/services/shop_customization_service.dart';
import 'package:shop/services/shop_sync_service.dart';

class ShareService {
  static Future<void> shareDraftEstimate(DraftOrder draftOrder,
      {double? totalOverride, BillBreakdown? billBreakdown}) async {
    final subtotal = draftOrder.items.fold<double>(
      0, (sum, item) => sum + (item.unitPrice ?? 0) * item.quantity);
    final breakdown = billBreakdown ??
        BillBreakdown.calculate(
          subtotal: subtotal,
          applyDiscount: draftOrder.applyDiscount,
          discountType: draftOrder.discountType,
          discountValue: draftOrder.discountValue,
          applyGst: draftOrder.applyGst,
          gstRate: draftOrder.gstRate,
          otherCharges: draftOrder.otherCharges,
          grandTotalOverride: totalOverride ?? draftOrder.estimateTotal,
        );
    final total = totalOverride ?? breakdown.grandTotal;

    final orderIdStr = 'DRAFT-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';

    final itemsData = draftOrder.items.map((item) {
      final opts = item.options.entries.map((e) => '${e.key}: ${e.value}').join(', ');
      final qtyStr = item.quantity % 1 == 0 ? item.quantity.toInt().toString() : item.quantity.toString();
      final price = item.unitPrice ?? 0.0;
      final amount = price * item.quantity;

      return {
        'name': item.itemName,
        'options': opts,
        'qtyStr': '$qtyStr ${item.unit}',
        'price': price,
        'amount': amount,
      };
    }).toList();

    try {
      final imageFiles = await _generateEstimateImages(
        title: 'ORDER ESTIMATE',
        orderId: orderIdStr,
        customerName: draftOrder.customer.name,
        phone: draftOrder.customer.phone ?? '',
        dateStr: DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now()),
        items: itemsData,
        grandTotal: total,
        billBreakdown: breakdown,
      );

      await Share.shareXFiles(
        imageFiles.map((f) => XFile(f.path)).toList(),
        text: 'Order Estimate for ${draftOrder.customer.name}',
      );
    } catch (_) {
      // Fallback to text if image generation/sharing fails
      await _shareDraftAsText(draftOrder, totalOverride: total, billBreakdown: breakdown);
    }
  }

  static Future<void> shareOrderDetails(
    OrderDetails details, {
    int? customerBillNumber,
    bool? useGivenQuantities,
  }) async {
    final order = details.order;
    final resolved =
        details.resolveBillForShare(useGivenQuantities: useGivenQuantities);

    final itemsData = List.generate(resolved.items.length, (i) {
      final item = resolved.items[i];
      final effectiveQty = resolved.quantities[i];
      final seenOpts = <String>{};
      final distinctOpts = <String>[];
      for (final e in item.options) {
        final k =
            '${e.optionName.trim().toLowerCase()}:${e.optionValue.trim().toLowerCase()}';
        if (e.optionName.trim().isNotEmpty && seenOpts.add(k)) {
          distinctOpts.add('${e.optionName}: ${e.optionValue}');
        }
      }
      if (resolved.isUsingGivenQuantities &&
          !resolved.isFinalized &&
          effectiveQty < item.quantityOrdered) {
        final shortQty =
            (item.quantityOrdered - effectiveQty).clamp(0.0, item.quantityOrdered);
        final oStr = item.quantityOrdered % 1 == 0
            ? item.quantityOrdered.toInt().toString()
            : item.quantityOrdered.toString();
        final sStr = shortQty % 1 == 0
            ? shortQty.toInt().toString()
            : shortQty.toString();
        distinctOpts.add('Ordered $oStr, Short $sStr');
      }
      final opts = distinctOpts.join(', ');
      final qtyStr = effectiveQty % 1 == 0
          ? effectiveQty.toInt().toString()
          : effectiveQty.toString();

      final price = item.unitPrice;
      final amount = price * effectiveQty;

      return {
        'name': item.itemName,
        'options': opts,
        'qtyStr': '$qtyStr ${item.unit}',
        'price': price,
        'amount': amount,
      };
    });

    final breakdown = resolved.breakdown;
    final finalTotal = resolved.grandTotal;
    final title = resolved.isFinalized
        ? 'ORDER RECEIPT'
        : (resolved.isUsingGivenQuantities ? 'LIVE ESTIMATE' : 'ORDER ESTIMATE');

    final billLabel = customerBillNumber != null
        ? 'Bill #$customerBillNumber (${order.formattedOrderId})'
        : order.formattedOrderId;
    try {
      final imageFiles = await _generateEstimateImages(
        title: title,
        orderId: billLabel,
        customerName: order.customerNameSnapshot,
        phone: order.customerPhone ?? '',
        dateStr: DateFormat('dd MMM yyyy, hh:mm a').format(order.createdAt),
        items: itemsData,
        grandTotal: finalTotal,
        billBreakdown: breakdown,
      );

      final shareSubject = customerBillNumber != null
          ? 'Bill #$customerBillNumber for ${order.customerNameSnapshot}'
          : 'Bill Receipt ${order.formattedOrderId} for ${order.customerNameSnapshot}';
      await Share.shareXFiles(
        imageFiles.map((f) => XFile(f.path)).toList(),
        text: shareSubject,
      );
    } catch (_) {
      await _shareOrderAsText(
        details,
        billBreakdown: breakdown,
        customerBillNumber: customerBillNumber,
        useGivenQuantities: useGivenQuantities,
      );
    }
  }

  /// Generates the exact styled image files matching the WhatsApp receipt
  static Future<List<File>> generateReceiptImages(
    OrderDetails details, {
    int? customerBillNumber,
    String title = 'ORDER RECEIPT',
    bool? useGivenQuantities,
  }) async {
    final order = details.order;
    final resolved =
        details.resolveBillForShare(useGivenQuantities: useGivenQuantities);
    final breakdown = resolved.breakdown;
    final double finalTotal = resolved.grandTotal;

    final billLabel = customerBillNumber != null
        ? 'Bill #$customerBillNumber (${order.formattedOrderId})'
        : order.formattedOrderId;

    final itemsData = List.generate(resolved.items.length, (idx) {
      final i = resolved.items[idx];
      final effectiveQty = resolved.quantities[idx];
      final opt = i.options
          .map((o) => '${o.optionName}: ${o.optionValue}')
          .join(', ');
      final qtyFormatted = effectiveQty % 1 == 0
          ? '${effectiveQty.toInt()} ${i.unit}'
          : '$effectiveQty ${i.unit}';
      return {
        'name': i.itemName,
        'options': opt,
        'qty': qtyFormatted,
        'qtyStr': qtyFormatted,
        'rate': i.unitPrice,
        'price': i.unitPrice,
        'amount': i.unitPrice * effectiveQty,
      };
    });

    return _generateEstimateImages(
      title: title,
      orderId: billLabel,
      customerName: order.customerNameSnapshot,
      phone: order.customerPhone ?? '',
      dateStr: DateFormat('dd MMM yyyy, hh:mm a').format(order.createdAt),
      items: itemsData,
      grandTotal: finalTotal,
      billBreakdown: breakdown,
    );
  }

  /// Resolves whether an Order History share/PDF should use `quantityGiven` (`true`)
  /// or `quantityOrdered` (`false`). Returns `null` if user cancelled.
  static Future<bool?> resolveUseGivenForOpenOrder(
    BuildContext context,
    OrderDetails details, {
    required Future<void> Function() onMarkAllGiven,
  }) async {
    final isFinalized = details.order.status == OrderStatus.completed ||
        details.order.status == OrderStatus.closed;
    if (isFinalized || details.hasAnyGivenQuantity) {
      return true;
    }

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('No Items Marked as Given'),
        content: const Text(
          'Currently 0 items are marked as given. Tap "All Given & Share" to mark all items delivered, or share the full ordered estimate.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'ordered'),
            child: const Text('Ordered Estimate'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0F766E),
            ),
            onPressed: () => Navigator.pop(ctx, 'all_given'),
            child: const Text('All Given & Share'),
          ),
        ],
      ),
    );

    if (action == null || action == 'cancel') return null;
    if (action == 'ordered') return false;
    await onMarkAllGiven();
    return true;
  }

  static Future<List<File>> _generateEstimateImages({
    required String title,
    required String orderId,
    required String customerName,
    required String phone,
    required String dateStr,
    required List<Map<String, dynamic>> items,
    required double grandTotal,
    BillBreakdown? billBreakdown,
  }) async {
    const int itemsPerPage = 16;
    final int totalPages = (items.length / itemsPerPage).ceil().clamp(1, 99);
    final tempDir = await getTemporaryDirectory();
    unawaited(_cleanupStaleTempImages(tempDir));
    final List<File> generatedFiles = [];

    final customShopName =
        ShopCustomizationService.instance.shopName.toUpperCase();
    const double width = 800;
    const double headerHeight = 220;
    const double itemHeight = 65;
    final bool hasBreakdown = billBreakdown != null &&
        (billBreakdown.applyDiscount ||
            billBreakdown.applyGst ||
            billBreakdown.otherCharges.isNotEmpty);
    final double breakdownHeight = hasBreakdown
        ? (35.0 +
            (billBreakdown.applyDiscount ? 28.0 : 0.0) +
            (billBreakdown.applyGst ? 28.0 : 0.0) +
            (billBreakdown.otherCharges.length * 28.0) +
            15.0)
        : 0.0;
    const double footerHeight = 160;

    for (int page = 0; page < totalPages; page++) {
      final startIndex = page * itemsPerPage;
      final endIndex = (startIndex + itemsPerPage < items.length)
          ? startIndex + itemsPerPage
          : items.length;
      final pageItems = items.sublist(startIndex, endIndex);
      final isLastPage = (page == totalPages - 1);

      final double height = headerHeight +
          (pageItems.length * itemHeight) +
          (isLastPage ? breakdownHeight : 0.0) +
          (isLastPage ? footerHeight : 90.0);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

      // Paint Background
      final bgPaint = Paint()..color = const Color(0xFFF8FAFC);
      canvas.drawRect(Rect.fromLTWH(0, 0, width, height), bgPaint);

      // Header Banner
      final bannerPaint = Paint()..color = const Color(0xFF0F766E);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(20, 20, width - 40, 140),
            const Radius.circular(16)),
        bannerPaint,
      );

      // Title Text (with Page Number if multi-page)
      final pageIndicator =
          totalPages > 1 ? ' (Page ${page + 1} of $totalPages)' : '';
      final titlePainter = TextPainter(
        text: TextSpan(
          text: '$customShopName • $title$pageIndicator',
          style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      titlePainter.layout(maxWidth: width - 80);
      titlePainter.paint(canvas, const Offset(40, 36));

      // Subheader Date & ID
      final subPainter = TextPainter(
        text: TextSpan(
          text: '$orderId   •   $dateStr',
          style: const TextStyle(color: Color(0xFFCCFBF1), fontSize: 15),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      subPainter.layout();
      subPainter.paint(canvas, const Offset(40, 76));

      // Customer Name & Phone
      final custPainter = TextPainter(
        text: TextSpan(
          text: 'Customer: $customerName ${phone.isNotEmpty ? "($phone)" : ""}',
          style: const TextStyle(
              color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      custPainter.layout(maxWidth: width - 80);
      custPainter.paint(canvas, const Offset(40, 110));

      // Table Header Background
      final thBg = Paint()..color = const Color(0xFFE2E8F0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(20, headerHeight - 30, width - 40, 40),
            const Radius.circular(8)),
        thBg,
      );

      // Table Column Titles
      _drawText(canvas, '#  ITEM & DETAILS', 36, headerHeight - 22, 14,
          FontWeight.bold, const Color(0xFF334155),
          width: 340);
      _drawText(canvas, 'QTY', 384, headerHeight - 22, 14, FontWeight.bold,
          const Color(0xFF334155),
          width: 110);
      _drawText(canvas, 'RATE', 502, headerHeight - 22, 14, FontWeight.bold,
          const Color(0xFF334155),
          width: 116,
          textAlign: TextAlign.right);
      _drawText(canvas, 'AMOUNT', 626, headerHeight - 22, 14, FontWeight.bold,
          const Color(0xFF334155),
          width: 140,
          textAlign: TextAlign.right);

      // Draw Items for this page
      double currentY = headerHeight + 20;

      for (int i = 0; i < pageItems.length; i++) {
        final globalIndex = startIndex + i;
        final item = pageItems[i];
        final name = '${globalIndex + 1}. ${item['name'] as String}';
        final options = item['options'] as String;
        final qtyStr = (item['qtyStr'] ?? item['qty']) as String? ?? '';
        final price = (item['price'] as num?)?.toDouble() ?? (item['rate'] as num?)?.toDouble() ?? 0.0;
        final amount = (item['amount'] as num?)?.toDouble() ?? 0.0;

        // Card row background
        final rowBg = Paint()
          ..color =
              globalIndex % 2 == 0 ? Colors.white : const Color(0xFFF1F5F9);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(20, currentY - 10, width - 40, itemHeight - 8),
              const Radius.circular(8)),
          rowBg,
        );

        // Item Name & details bounded inside left column
        _drawText(canvas, name, 36, currentY - 4, 15, FontWeight.bold,
            const Color(0xFF1E293B),
            width: 340);
        if (options.isNotEmpty) {
          _drawText(canvas, options, 40, currentY + 18, 12, FontWeight.normal,
              const Color(0xFF64748B),
              width: 336);
        }

        _drawText(canvas, qtyStr, 384, currentY + 6, 14, FontWeight.w600,
            const Color(0xFF1E293B),
            width: 110);
        _drawText(
            canvas,
            price > 0 ? '₹${price.toStringAsFixed(2)}' : '-',
            502,
            currentY + 6,
            14,
            FontWeight.normal,
            const Color(0xFF475569),
            width: 116,
            textAlign: TextAlign.right);
        _drawText(
            canvas,
            amount > 0 ? '₹${amount.toStringAsFixed(2)}' : '-',
            626,
            currentY + 6,
            15,
            FontWeight.bold,
            const Color(0xFF0F766E),
            width: 140,
            textAlign: TextAlign.right);

        currentY += itemHeight;
      }

      // Divider Line
      final linePaint = Paint()
        ..color = const Color(0xFFCBD5E1)
        ..strokeWidth = 2;
      canvas.drawLine(Offset(20, currentY + 10),
          Offset(width - 20, currentY + 10), linePaint);
      currentY += 24;

      if (isLastPage) {
        if (hasBreakdown) {
          // Subtotal
          _drawText(canvas, 'Items Subtotal', 40, currentY, 15, FontWeight.w600,
              const Color(0xFF475569),
              width: 440);
          _drawText(canvas, '₹ ${billBreakdown.subtotal.toStringAsFixed(2)}',
              500, currentY, 15, FontWeight.w700, const Color(0xFF1E293B),
              width: 266,
              textAlign: TextAlign.right);
          currentY += 28;

          if (billBreakdown.applyDiscount && billBreakdown.discountAmount > 0) {
            final discLabel = billBreakdown.discountType == 'percent'
                ? 'Discount (${billBreakdown.discountValue % 1 == 0 ? billBreakdown.discountValue.toInt() : billBreakdown.discountValue}%)'
                : 'Discount (Flat)';
            _drawText(canvas, discLabel, 40, currentY, 15, FontWeight.w600,
                const Color(0xFF166534),
                width: 440);
            _drawText(
                canvas,
                '- ₹ ${billBreakdown.discountAmount.toStringAsFixed(2)}',
                500,
                currentY,
                15,
                FontWeight.w700,
                const Color(0xFF166534),
                width: 266,
                textAlign: TextAlign.right);
            currentY += 28;
          }

          if (billBreakdown.applyGst) {
            final rateStr = billBreakdown.gstRate % 1 == 0
                ? billBreakdown.gstRate.toInt().toString()
                : billBreakdown.gstRate.toString();
            _drawText(canvas, 'GST ($rateStr%)', 40, currentY, 15,
                FontWeight.w600, const Color(0xFF475569),
                width: 440);
            _drawText(
                canvas,
                '+ ₹ ${billBreakdown.gstAmount.toStringAsFixed(2)}',
                500,
                currentY,
                15,
                FontWeight.w700,
                const Color(0xFF0F766E),
                width: 266,
                textAlign: TextAlign.right);
            currentY += 28;
          }

          for (final charge in billBreakdown.otherCharges) {
            _drawText(canvas, charge.name, 40, currentY, 15, FontWeight.w600,
                const Color(0xFF475569),
                width: 440);
            _drawText(canvas, '+ ₹ ${charge.amount.toStringAsFixed(2)}', 500,
                currentY, 15, FontWeight.w700, const Color(0xFF0F766E),
                width: 266,
                textAlign: TextAlign.right);
            currentY += 28;
          }

          canvas.drawLine(Offset(20, currentY + 4),
              Offset(width - 20, currentY + 4), linePaint);
          currentY += 16;
        }

        // Total Card Banner
        final totalCard = Paint()..color = const Color(0xFF0F766E);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(20, currentY, width - 40, 70),
              const Radius.circular(12)),
          totalCard,
        );

        _drawText(canvas, 'TOTAL AMOUNT:', 40, currentY + 24, 18,
            FontWeight.bold, Colors.white,
            width: 320);
        _drawText(canvas, '₹ ${grandTotal.toStringAsFixed(2)}', 380,
            currentY + 20, 24, FontWeight.w900, const Color(0xFF5EEAD4),
            width: 380,
            textAlign: TextAlign.right);

        // Footer (centered full width so long shop names never clip)
        _drawText(
            canvas,
            'Thank you for your business! • $customShopName',
            40,
            currentY + 105,
            14,
            FontWeight.normal,
            const Color(0xFF94A3B8),
            width: width - 80,
            textAlign: TextAlign.center);
      } else {
        // Intermediate page bottom banner
        final contBg = Paint()..color = const Color(0xFFE2E8F0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(20, currentY, width - 40, 48),
              const Radius.circular(8)),
          contBg,
        );
        _drawText(
            canvas,
            '--- Continued on Page ${page + 2} of $totalPages ---',
            40,
            currentY + 15,
            15,
            FontWeight.bold,
            const Color(0xFF0F766E),
            width: width - 80,
            textAlign: TextAlign.center);
      }

      final picture = recorder.endRecording();
      final img = await picture.toImage(width.toInt(), height.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      final pngBytes = byteData!.buffer.asUint8List();

      final cleanId = orderId.replaceAll('#', '');
      final pageSuffix = totalPages > 1 ? '_p${page + 1}' : '';
      final file = File('${tempDir.path}/estimate_$cleanId$pageSuffix.png');
      await file.writeAsBytes(pngBytes);
      generatedFiles.add(file);
    }

    return generatedFiles;
  }
  static Future<void> _cleanupStaleTempImages(Directory tempDir) async {
    try {
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      await for (final entity in tempDir.list()) {
        if (entity is File &&
            (entity.path.contains('estimate_') ||
                entity.path.contains('rate_update_')) &&
            entity.path.toLowerCase().endsWith('.png')) {
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
  }

  static void _drawText(Canvas canvas, String text, double x, double y,
      double fontSize, FontWeight weight, Color color,
      {double? width, double maxWidth = 760, TextAlign textAlign = TextAlign.left}) {
    final availableWidth =
        width ?? (maxWidth - x).clamp(80.0, maxWidth).toDouble();
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: weight),
      ),
      textAlign: textAlign,
      textDirection: ui.TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    );
    painter.layout(minWidth: width ?? 0, maxWidth: availableWidth);
    painter.paint(canvas, Offset(x, y));
  }

  static Future<void> _shareDraftAsText(
    DraftOrder draftOrder, {
    double? totalOverride,
    BillBreakdown? billBreakdown,
  }) async {
    final shopName = ShopCustomizationService.instance.shopName;
    final subtotal = draftOrder.items.fold<double>(
        0, (sum, item) => sum + (item.unitPrice ?? 0) * item.quantity);
    final breakdown = billBreakdown ??
        BillBreakdown.calculate(
          subtotal: subtotal,
          applyGst: draftOrder.applyGst,
          gstRate: draftOrder.gstRate,
          otherCharges: draftOrder.otherCharges,
          applyDiscount: draftOrder.applyDiscount,
          discountType: draftOrder.discountType,
          discountValue: draftOrder.discountValue,
          grandTotalOverride: totalOverride ?? draftOrder.estimateTotal,
        );
    final total = totalOverride ?? breakdown.grandTotal;

    final buffer = StringBuffer();
    buffer.writeln('📋 *$shopName • ORDER ESTIMATE*');
    buffer.writeln('Customer: ${draftOrder.customer.name}');
    buffer.writeln(
        'Date: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}');
    buffer.writeln('--------------------------------');
    buffer.writeln('ITEMS:');

    for (int i = 0; i < draftOrder.items.length; i++) {
      final item = draftOrder.items[i];
      final opts =
          item.options.entries.map((e) => '${e.key}: ${e.value}').join(', ');
      final optsStr = opts.isNotEmpty ? ' ($opts)' : '';
      final qtyStr = item.quantity % 1 == 0
          ? item.quantity.toInt().toString()
          : item.quantity.toString();
      final priceStr = item.unitPrice != null && item.unitPrice! > 0
          ? ' @ ₹${item.unitPrice!.toStringAsFixed(2)} = ₹${((item.unitPrice ?? 0) * item.quantity).toStringAsFixed(2)}'
          : '';
      buffer.writeln(
          '${i + 1}. *${item.itemName}*$optsStr - $qtyStr ${item.unit}$priceStr');
    }
    buffer.writeln('--------------------------------');
    if (breakdown.applyDiscount ||
        breakdown.applyGst ||
        breakdown.otherCharges.isNotEmpty) {
      buffer.writeln(
          'Items Subtotal: ₹${breakdown.subtotal.toStringAsFixed(2)}');
      if (breakdown.applyDiscount && breakdown.discountAmount > 0) {
        final discStr = breakdown.discountType == 'percent'
            ? '${breakdown.discountValue % 1 == 0 ? breakdown.discountValue.toInt() : breakdown.discountValue}%'
            : '₹${breakdown.discountValue.toStringAsFixed(2)}';
        buffer.writeln(
            'Discount ($discStr): -₹${breakdown.discountAmount.toStringAsFixed(2)}');
      }
      if (breakdown.applyGst) {
        final rateStr = breakdown.gstRate % 1 == 0
            ? breakdown.gstRate.toInt().toString()
            : breakdown.gstRate.toString();
        buffer.writeln(
            'GST ($rateStr%): +₹${breakdown.gstAmount.toStringAsFixed(2)}');
      }
      for (final charge in breakdown.otherCharges) {
        buffer.writeln('${charge.name}: +₹${charge.amount.toStringAsFixed(2)}');
      }
      buffer.writeln('--------------------------------');
    }
    buffer.writeln('💰 *Total Amount: ₹${total.toStringAsFixed(2)}*');

    final text = buffer.toString();
    try {
      await Share.share(text);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  static Future<void> _shareOrderAsText(
    OrderDetails details, {
    BillBreakdown? billBreakdown,
    int? customerBillNumber,
    bool? useGivenQuantities,
  }) async {
    final shopName = ShopCustomizationService.instance.shopName;
    final order = details.order;
    final resolved =
        details.resolveBillForShare(useGivenQuantities: useGivenQuantities);
    final breakdown = billBreakdown ?? resolved.breakdown;
    final buffer = StringBuffer();
    final billTitle = customerBillNumber != null
        ? 'BILL #$customerBillNumber (${order.formattedOrderId})'
        : 'ORDER ${order.formattedOrderId}';
    buffer.writeln('📋 *$shopName • $billTitle*');
    buffer.writeln('Customer: ${order.customerNameSnapshot}');
    buffer.writeln(
        'Date: ${DateFormat('dd MMM yyyy, hh:mm a').format(order.createdAt)}');
    buffer.writeln('--------------------------------');
    for (int i = 0; i < resolved.items.length; i++) {
      final item = resolved.items[i];
      final effectiveQty = resolved.quantities[i];
      final seenOpts = <String>{};
      final distinctOpts = <String>[];
      for (final e in item.options) {
        final k = '${e.optionName.trim().toLowerCase()}:${e.optionValue.trim().toLowerCase()}';
        if (e.optionName.trim().isNotEmpty && seenOpts.add(k)) {
          distinctOpts.add('${e.optionName}: ${e.optionValue}');
        }
      }
      if (resolved.isUsingGivenQuantities &&
          !resolved.isFinalized &&
          effectiveQty < item.quantityOrdered) {
        final shortQty =
            (item.quantityOrdered - effectiveQty).clamp(0.0, item.quantityOrdered);
        final oStr = item.quantityOrdered % 1 == 0
            ? item.quantityOrdered.toInt().toString()
            : item.quantityOrdered.toString();
        final sStr = shortQty % 1 == 0
            ? shortQty.toInt().toString()
            : shortQty.toString();
        distinctOpts.add('Ordered $oStr, Short $sStr');
      }
      final opts = distinctOpts.join(', ');
      final optsStr = opts.isNotEmpty ? ' ($opts)' : '';
      final orderedStr = effectiveQty % 1 == 0
          ? effectiveQty.toInt().toString()
          : effectiveQty.toString();
      final priceStr = item.unitPrice > 0
          ? ' @ ₹${item.unitPrice.toStringAsFixed(2)} = ₹${(item.unitPrice * effectiveQty).toStringAsFixed(2)}'
          : '';
      buffer.writeln(
          '${i + 1}. *${item.itemName}*$optsStr - $orderedStr ${item.unit}$priceStr');
    }
    buffer.writeln('--------------------------------');
    if (breakdown.applyDiscount ||
        breakdown.applyGst ||
        breakdown.otherCharges.isNotEmpty) {
      buffer.writeln(
          'Items Subtotal: ₹${breakdown.subtotal.toStringAsFixed(2)}');
      if (breakdown.applyDiscount && breakdown.discountAmount > 0) {
        final discStr = breakdown.discountType == 'percent'
            ? '${breakdown.discountValue % 1 == 0 ? breakdown.discountValue.toInt() : breakdown.discountValue}%'
            : '₹${breakdown.discountValue.toStringAsFixed(2)}';
        buffer.writeln(
            'Discount ($discStr): -₹${breakdown.discountAmount.toStringAsFixed(2)}');
      }
      if (breakdown.applyGst) {
        final rateStr = breakdown.gstRate % 1 == 0
            ? breakdown.gstRate.toInt().toString()
            : breakdown.gstRate.toString();
        buffer.writeln(
            'GST ($rateStr%): +₹${breakdown.gstAmount.toStringAsFixed(2)}');
      }
      for (final charge in breakdown.otherCharges) {
        buffer.writeln('${charge.name}: +₹${charge.amount.toStringAsFixed(2)}');
      }
      buffer.writeln('--------------------------------');
    }
    if (resolved.grandTotal > 0) {
      buffer.writeln(
          '💰 *Total Amount: ₹${resolved.grandTotal.toStringAsFixed(2)}*');
    }
    if (breakdown.note != null && breakdown.note!.isNotEmpty) {
      buffer.writeln('📝 *Note:* ${breakdown.note}');
    }
    final liveUrl = ShopSyncService.instance.liveRateCardUrl;
    final waUrl = ShopCustomizationService.instance.whatsappChannelUrl;
    if (liveUrl != null && liveUrl.isNotEmpty) {
      buffer.writeln('🏷️ Live Rates: $liveUrl');
    }
    if (waUrl.isNotEmpty) {
      buffer.writeln('📢 Rate Updates Channel: $waUrl');
    }

    final text = buffer.toString();
    try {
      await Share.share(text);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  static String _formatRate(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

  /// Generates a clean Rate Change Poster PNG (or multi-page PNGs) and shares it with a formatted
  /// WhatsApp summary + Live Rate Card link + WhatsApp Channel link.
  static Future<void> sharePriceChanges(
    List<PriceChangeEntry> changes, {
    String windowLabel = 'Recent',
  }) async {
    final custom = ShopCustomizationService.instance;
    final shopName = custom.shopName;
    final liveUrl = ShopSyncService.instance.liveRateCardUrl;
    final waUrl = custom.whatsappChannelUrl;

    final sb = StringBuffer();
    sb.writeln('📢 *$shopName — Rate Update ($windowLabel)*');
    sb.writeln('Date: ${DateFormat('dd MMM yyyy').format(DateTime.now())}');
    sb.writeln('--------------------------------');
    for (final c in changes.take(35)) {
      final arrow = c.isIncrease ? '📈 ↑' : '📉 ↓';
      final variant = (c.variantLabel.isNotEmpty && c.variantLabel != 'Standard')
          ? ' (${c.variantLabel})'
          : '';
      sb.writeln(
          '• *${c.productName}$variant*: ₹${_formatRate(c.oldPrice)} → ₹${_formatRate(c.newPrice)} / ${c.unit} $arrow');
    }
    if (changes.length > 35) {
      sb.writeln('...and ${changes.length - 35} more updates.');
    }
    sb.writeln('--------------------------------');
    if (liveUrl != null && liveUrl.isNotEmpty) {
      sb.writeln('🔗 Check All Live Rates 24/7:\n$liveUrl');
    }
    if (waUrl.isNotEmpty) {
      sb.writeln('📲 Join our WhatsApp Rate Channel:\n$waUrl');
    }
    final caption = sb.toString();

    if (changes.isEmpty) {
      await Share.share(caption);
      return;
    }

    try {
      final files = await _generatePriceChangePosterImages(
        shopName: shopName,
        shopPhone: custom.shopPhone,
        windowLabel: windowLabel,
        changes: changes,
        liveUrl: liveUrl,
      );
      await Share.shareXFiles(
        files.map((f) => XFile(f.path)).toList(),
        text: caption,
      );
    } catch (_) {
      await Share.share(caption);
    }
  }

  static Future<List<File>> _generatePriceChangePosterImages({
    required String shopName,
    required String shopPhone,
    required String windowLabel,
    required List<PriceChangeEntry> changes,
    String? liveUrl,
  }) async {
    final tempDir = await getTemporaryDirectory();
    const double width = 800;
    const int itemsPerPage = 16;
    final int totalPages = (changes.length / itemsPerPage).ceil().clamp(1, 10);
    final files = <File>[];

    for (var page = 0; page < totalPages; page++) {
      final start = page * itemsPerPage;
      final end = (start + itemsPerPage) > changes.length
          ? changes.length
          : (start + itemsPerPage);
      final chunk = changes.sublist(start, end);
      final isLastPage = page == totalPages - 1;

      double height = 210 + (chunk.length * 64.0) + (isLastPage ? 120.0 : 50.0);
      if (height < 520) height = 520;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, width, height),
        Paint()..color = Colors.white,
      );

      canvas.drawRect(
        const Rect.fromLTWH(0, 0, width, 118),
        Paint()..color = const Color(0xFF0F766E),
      );
      _drawText(canvas, shopName.toUpperCase(), 36, 24, 24, FontWeight.w800,
          Colors.white,
          width: width - 72);
      final pageTag = totalPages > 1 ? ' (Page ${page + 1}/$totalPages)' : '';
      _drawText(
        canvas,
        'RATE UPDATE • $windowLabel$pageTag',
        36,
        60,
        15,
        FontWeight.w700,
        const Color(0xFFCCFBF1),
        width: width - 72,
      );
      _drawText(
        canvas,
        '${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}${shopPhone.isNotEmpty ? ' • Ph: $shopPhone' : ''}',
        36,
        86,
        12.5,
        FontWeight.normal,
        const Color(0xFFE2E8F0),
        width: width - 72,
      );

      double y = 136;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(28, y, width - 56, 36), const Radius.circular(8)),
        Paint()..color = const Color(0xFFF1F5F9),
      );
      _drawText(canvas, 'PRODUCT', 42, y + 10, 12.5, FontWeight.bold,
          const Color(0xFF475569));
      _drawText(canvas, 'OLD RATE', 410, y + 10, 12.5, FontWeight.bold,
          const Color(0xFF475569),
          width: 130, textAlign: TextAlign.right);
      _drawText(canvas, 'NEW RATE', 560, y + 10, 12.5, FontWeight.bold,
          const Color(0xFF475569),
          width: 185, textAlign: TextAlign.right);
      y += 46;

      for (final c in chunk) {
        final variant = (c.variantLabel.isNotEmpty && c.variantLabel != 'Standard')
            ? c.variantLabel
            : c.category;
        _drawText(canvas, c.productName, 42, y + 6, 15.5, FontWeight.w700,
            const Color(0xFF0F172A),
            width: 350);
        _drawText(canvas, '$variant • / ${c.unit}', 42, y + 29, 12,
            FontWeight.normal, const Color(0xFF64748B),
            width: 350);

        _drawText(canvas, '₹${_formatRate(c.oldPrice)}', 410, y + 14, 14,
            FontWeight.w600, const Color(0xFF64748B),
            width: 130, textAlign: TextAlign.right);

        final color =
            c.isIncrease ? const Color(0xFFB91C1C) : const Color(0xFF047857);
        final arrow = c.isIncrease ? '▲' : '▼';
        _drawText(
          canvas,
          '₹${_formatRate(c.newPrice)} $arrow',
          560,
          y + 12,
          16.5,
          FontWeight.w800,
          color,
          width: 185,
          textAlign: TextAlign.right,
        );

        y += 58;
        canvas.drawLine(
          Offset(32, y),
          Offset(width - 32, y),
          Paint()
            ..color = const Color(0xFFE2E8F0)
            ..strokeWidth = 1,
        );
        y += 6;
      }

      if (isLastPage) {
        y += 12;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(28, y, width - 56, 74), const Radius.circular(12)),
          Paint()..color = const Color(0xFFF0FDFA),
        );
        _drawText(
          canvas,
          liveUrl != null && liveUrl.isNotEmpty
              ? 'View all live shop rates anytime:'
              : 'Contact $shopName for bulk orders.',
          44,
          y + 14,
          13.5,
          FontWeight.w700,
          const Color(0xFF0F766E),
          width: width - 88,
        );
        if (liveUrl != null && liveUrl.isNotEmpty) {
          _drawText(
            canvas,
            liveUrl,
            44,
            y + 38,
            13,
            FontWeight.w600,
            const Color(0xFF115E59),
            width: width - 88,
          );
        }
      }

      final picture = recorder.endRecording();
      final img = await picture.toImage(width.toInt(), height.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      final file = File(
        '${tempDir.path}/rate_update_${DateTime.now().millisecondsSinceEpoch}_p${page + 1}.png',
      );
      await file.writeAsBytes(byteData!.buffer.asUint8List());
      files.add(file);
    }

    return files;
  }
}
