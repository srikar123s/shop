import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shop/models/order.dart';
import 'package:shop/services/shop_customization_service.dart';
import 'package:shop/services/shop_sync_service.dart';

class InvoicePdfService {
  InvoicePdfService._();
  static final InvoicePdfService instance = InvoicePdfService._();

  Future<Uint8List> generatePdfBytes(
    OrderDetails details, {
    bool isDeliveryChallan = false,
    bool isThermal58mm = false,
    int? customerBillNumber,
    bool? useGivenQuantities,
  }) async {
    final pdf = pw.Document();
    final shopService = ShopCustomizationService.instance;
    final shopName = shopService.shopName;
    final shopPhone = shopService.shopPhone;
    final shopAddress = shopService.shopAddress;
    final gstin = shopService.gstin;
    final digitalStamp = shopService.digitalStamp;
    final upiId = shopService.upiId;
    final liveRateUrl = shopService.isPureOfflineMode
        ? null
        : ShopSyncService.instance.liveRateCardUrl;
    final whatsappChannelUrl = shopService.whatsappChannelUrl;

    final order = details.order;
    final resolved =
        details.resolveBillForShare(useGivenQuantities: useGivenQuantities);
    final items = resolved.items;
    final quantities = resolved.quantities;
    final breakdown = resolved.breakdown;
    final grandTotal = resolved.grandTotal;

    final isRetailMode = ShopCustomizationService.instance.isPureOfflineMode;
    final dateStr =
        DateFormat('dd-MM-yyyy hh:mm a').format(order.createdAt);
    final docTitle = isDeliveryChallan
        ? 'DELIVERY CHALLAN'
        : (!resolved.isFinalized && resolved.isUsingGivenQuantities
            ? 'LIVE ESTIMATE (GIVEN)'
            : (isRetailMode ? 'RETAIL CASH ESTIMATE / RECEIPT' : 'TAX INVOICE'));

    final thermalHeightMm = math.max(
      120.0,
      78.0 +
          (items.length * 14.0) +
          (24.0 + breakdown.otherCharges.length * 8.0),
    );
    final pageFormat = isThermal58mm
        ? PdfPageFormat(
            58 * PdfPageFormat.mm,
            thermalHeightMm * PdfPageFormat.mm,
            marginAll: 3 * PdfPageFormat.mm,
          )
        : PdfPageFormat.a4;

    if (isThermal58mm) {
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          build: (pw.Context context) {
            return _buildThermalLayout(
              shopName: shopName,
              shopPhone: shopPhone,
              shopAddress: shopAddress,
              gstin: gstin,
              upiId: upiId,
              docTitle: docTitle,
              order: order,
              items: items,
              quantities: quantities,
              breakdown: breakdown,
              grandTotal: grandTotal,
              isFinalized: resolved.isFinalized,
              isUsingGivenQuantities: resolved.isUsingGivenQuantities,
              dateStr: dateStr,
              isDeliveryChallan: isDeliveryChallan,
              digitalStamp: digitalStamp,
              customerBillNumber: customerBillNumber,
            );
          },
        ),
      );
    } else {
      pdf.addPage(
        pw.MultiPage(
          pageFormat: pageFormat,
          build: (pw.Context context) => [
              // Header
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        shopName,
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.teal900,
                        ),
                      ),
                      if (shopAddress.isNotEmpty)
                        pw.Text(shopAddress,
                            style: const pw.TextStyle(fontSize: 10)),
                      if (shopPhone.isNotEmpty)
                        pw.Text('Phone: $shopPhone',
                            style: const pw.TextStyle(fontSize: 10)),
                      if (gstin.isNotEmpty)
                        pw.Text('GSTIN: $gstin',
                            style: pw.TextStyle(
                                fontSize: 10,
                                fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: isDeliveryChallan
                          ? PdfColors.amber100
                          : (isRetailMode ? PdfColors.orange50 : PdfColors.teal50),
                      borderRadius: pw.BorderRadius.circular(6),
                      border: pw.Border.all(
                        color: isDeliveryChallan
                            ? PdfColors.amber800
                            : (isRetailMode ? PdfColors.orange700 : PdfColors.teal700),
                      ),
                    ),
                    child: pw.Text(
                      docTitle,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                        color: isDeliveryChallan
                            ? PdfColors.amber900
                            : (isRetailMode ? PdfColors.orange900 : PdfColors.teal900),
                      ),
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 10),
              pw.Divider(thickness: 1, color: PdfColors.grey300),
              pw.SizedBox(height: 6),

              // Order & Customer Details
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Customer: ${order.customerNameSnapshot}',
                          style: pw.TextStyle(
                              fontWeight: pw.FontWeight.bold, fontSize: 12)),
                      if (order.customerPhone != null &&
                          order.customerPhone!.isNotEmpty)
                        pw.Text('Phone: ${order.customerPhone}',
                            style: const pw.TextStyle(fontSize: 10)),
                      if (order.customerAddress != null &&
                          order.customerAddress!.isNotEmpty)
                        pw.Text('Address: ${order.customerAddress}',
                            style: const pw.TextStyle(fontSize: 10)),
                      if (order.takenBy != null && order.takenBy!.isNotEmpty)
                        pw.Text('Billed by: ${order.takenBy}',
                            style: const pw.TextStyle(fontSize: 10)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        customerBillNumber != null
                            ? 'Bill #$customerBillNumber (${order.formattedOrderId})'
                            : order.formattedOrderId,
                        style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 13,
                            color: PdfColors.teal800),
                      ),
                      pw.Text('Date: $dateStr',
                          style: const pw.TextStyle(fontSize: 10)),
                      pw.Text('Status: ${orderStatusLabel(order.status)}',
                          style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 14),

              // Items Table
              pw.TableHelper.fromTextArray(
                border: pw.TableBorder.all(color: PdfColors.grey300),
                headerStyle: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                    fontSize: 10),
                headerDecoration:
                    const pw.BoxDecoration(color: PdfColors.teal700),
                cellStyle: const pw.TextStyle(fontSize: 9),
                cellAlignment: pw.Alignment.centerLeft,
                headers: [
                  '#',
                  'Item & Description',
                  'Qty',
                  'Unit',
                  if (!isDeliveryChallan) 'Rate (Rs. )',
                  if (!isDeliveryChallan) 'Amount (Rs. )',
                ],
                data: List.generate(items.length, (i) {
                  final item = items[i];
                  final effectiveQty = quantities[i];
                  String details = item.description?.isNotEmpty == true
                      ? '\n${item.description}'
                      : '';
                  if (!resolved.isFinalized &&
                      resolved.isUsingGivenQuantities &&
                      effectiveQty < item.quantityOrdered) {
                    final gStr = effectiveQty % 1 == 0
                        ? effectiveQty.toInt()
                        : effectiveQty;
                    final oStr = item.quantityOrdered % 1 == 0
                        ? item.quantityOrdered.toInt()
                        : item.quantityOrdered;
                    final sQty = (item.quantityOrdered - effectiveQty)
                        .clamp(0.0, item.quantityOrdered);
                    final sStr = sQty % 1 == 0 ? sQty.toInt() : sQty;
                    details +=
                        '\n(Given: $gStr of $oStr ${item.unit}, Short: $sStr)';
                  }
                  return [
                    '${i + 1}',
                    '${item.itemName}$details',
                    '${effectiveQty % 1 == 0 ? effectiveQty.toInt() : effectiveQty}',
                    item.unit,
                    if (!isDeliveryChallan)
                      item.unitPrice.toStringAsFixed(2),
                    if (!isDeliveryChallan)
                      (item.unitPrice * effectiveQty)
                          .toStringAsFixed(2),
                  ];
                }),
              ),
              pw.SizedBox(height: 12),

              // Totals and Signatory
              if (!isDeliveryChallan) ...[
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    // UPI QR code (encodes remaining due when partial payment already made)
                    if (upiId.isNotEmpty && grandTotal > 0)
                      pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: PdfColors.grey300),
                          borderRadius: pw.BorderRadius.circular(6),
                        ),
                        child: pw.Column(
                          children: [
                            pw.BarcodeWidget(
                              barcode: pw.Barcode.qrCode(),
                              data:
                                  'upi://pay?pa=$upiId&pn=${Uri.encodeComponent(shopName)}&am=${((grandTotal - order.paidAmount) > 0.01 ? (grandTotal - order.paidAmount) : grandTotal).toStringAsFixed(2)}&cu=INR&tn=${Uri.encodeComponent(order.formattedOrderId)}',
                              width: 75,
                              height: 75,
                            ),
                            pw.SizedBox(height: 4),
                            pw.Text('Scan & Pay via UPI',
                                style: const pw.TextStyle(fontSize: 8)),
                          ],
                        ),
                      )
                    else
                      pw.SizedBox(width: 80),

                    // Bill Breakdown Box
                    pw.Container(
                      width: 200,
                      child: pw.Column(
                        children: [
                          _buildPdfRow('Items Subtotal:',
                              'Rs. ${breakdown.subtotal.toStringAsFixed(2)}'),
                          if (breakdown.discountAmount > 0)
                            _buildPdfRow('Discount:',
                                '- Rs. ${breakdown.discountAmount.toStringAsFixed(2)}'),
                          if (breakdown.applyGst)
                            _buildPdfRow(
                                'GST (${breakdown.gstRate}%):',
                                '+ Rs. ${breakdown.gstAmount.toStringAsFixed(2)}'),
                          if (breakdown.otherChargesTotal > 0)
                            _buildPdfRow('Other Charges:',
                                '+ Rs. ${breakdown.otherChargesTotal.toStringAsFixed(2)}'),
                          pw.Divider(color: PdfColors.grey400),
                          _buildPdfRow(
                            'TOTAL AMOUNT:',
                            'Rs. ${grandTotal.toStringAsFixed(2)}',
                            isBold: true,
                          ),
                          if (order.paidAmount > 0.01) ...[
                            _buildPdfRow(
                              'Paid Amount:',
                              'Rs. ${order.paidAmount.toStringAsFixed(2)}',
                            ),
                            if ((grandTotal - order.paidAmount) > 0.01)
                              _buildPdfRow(
                                'Balance Due:',
                                'Rs. ${(grandTotal - order.paidAmount).toStringAsFixed(2)}',
                                isBold: true,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],

              pw.SizedBox(height: 20),
              pw.Divider(color: PdfColors.grey300),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Expanded(
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        if (liveRateUrl != null && liveRateUrl.isNotEmpty) ...[
                          pw.BarcodeWidget(
                            barcode: pw.Barcode.qrCode(),
                            data: liveRateUrl,
                            width: 44,
                            height: 44,
                          ),
                          pw.SizedBox(width: 8),
                        ],
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text('Thank you for your business! - $shopName',
                                  style: const pw.TextStyle(
                                      fontSize: 9, color: PdfColors.grey700)),
                              if (liveRateUrl != null && liveRateUrl.isNotEmpty)
                                pw.Text('Live Rates: $liveRateUrl',
                                    style: const pw.TextStyle(
                                        fontSize: 7.5, color: PdfColors.teal800)),
                              if (whatsappChannelUrl.isNotEmpty)
                                pw.Text('Rate Updates Channel: $whatsappChannelUrl',
                                    style: const pw.TextStyle(
                                        fontSize: 7.5, color: PdfColors.green800)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 12),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        digitalStamp.isNotEmpty
                            ? digitalStamp
                            : 'Authorized Signatory',
                        style: pw.TextStyle(
                            fontSize: 9, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.Text('For $shopName',
                          style: const pw.TextStyle(fontSize: 8)),
                    ],
                  ),
                ],
              ),
          ],
          footer: (pw.Context context) => pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
              pw.Text('$shopName - $docTitle',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
            ],
          ),
        ),
      );
    }

    return pdf.save();
  }

  pw.Widget _buildThermalLayout({
    required String shopName,
    required String shopPhone,
    required String shopAddress,
    required String gstin,
    required String upiId,
    required String docTitle,
    required OrderEntity order,
    required List<OrderItemEntity> items,
    required List<double> quantities,
    required BillBreakdown breakdown,
    required double grandTotal,
    required bool isFinalized,
    required bool isUsingGivenQuantities,
    required String dateStr,
    required bool isDeliveryChallan,
    required String digitalStamp,
    int? customerBillNumber,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        // Shop Name & Header (Centered)
        pw.Center(
          child: pw.Text(
            shopName,
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            textAlign: pw.TextAlign.center,
          ),
        ),
        if (shopAddress.isNotEmpty) ...[
          pw.SizedBox(height: 1),
          pw.Center(
            child: pw.Text(
              shopAddress,
              style: const pw.TextStyle(fontSize: 7.5),
              textAlign: pw.TextAlign.center,
            ),
          ),
        ],
        if (shopPhone.isNotEmpty || gstin.isNotEmpty) ...[
          pw.SizedBox(height: 1),
          pw.Center(
            child: pw.Text(
              [
                if (shopPhone.isNotEmpty) 'Tel: $shopPhone',
                if (gstin.isNotEmpty) 'GSTIN: $gstin',
              ].join('  |  '),
              style: const pw.TextStyle(fontSize: 7.5),
              textAlign: pw.TextAlign.center,
            ),
          ),
        ],
        pw.SizedBox(height: 4),
        pw.Center(
          child: pw.Text(
            '*** $docTitle ***',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          ),
        ),
        pw.SizedBox(height: 3),
        pw.Divider(thickness: 0.8),

        // Order metadata
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              customerBillNumber != null
                  ? 'Bill: Bill #$customerBillNumber (${order.formattedOrderId})'
                  : 'Order: ${order.formattedOrderId}',
              style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(dateStr, style: const pw.TextStyle(fontSize: 7.5)),
          ],
        ),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Cust: ${order.customerNameSnapshot}',
                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
            if (order.customerPhone != null && order.customerPhone!.isNotEmpty)
              pw.Text(order.customerPhone!, style: const pw.TextStyle(fontSize: 7.5)),
          ],
        ),
        if (order.takenBy != null && order.takenBy!.trim().isNotEmpty && order.takenBy!.trim() != 'Store')
          pw.Text('Billed by: ${order.takenBy}',
              style: const pw.TextStyle(fontSize: 7)),

        pw.SizedBox(height: 3),
        pw.Divider(thickness: 0.8),

        // Table Header
        pw.Row(
          children: [
            pw.Expanded(
              flex: 5,
              child: pw.Text('ITEM DESCRIPTION',
                  style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold)),
            ),
            pw.Expanded(
              flex: 2,
              child: pw.Text('QTY',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold)),
            ),
            if (!isDeliveryChallan) ...[
              pw.Expanded(
                flex: 2,
                child: pw.Text('RATE',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold)),
              ),
              pw.Expanded(
                flex: 3,
                child: pw.Text('AMOUNT',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold)),
              ),
            ],
          ],
        ),
        pw.Divider(thickness: 0.5),

        // Item List
        ...List.generate(items.length, (i) {
          final item = items[i];
          final effectiveQty = quantities[i];
          final opts = item.options.map((o) => '${o.optionName}: ${o.optionValue}').join(', ');
          final qtyStr = effectiveQty % 1 == 0
              ? effectiveQty.toInt().toString()
              : effectiveQty.toString();
          final lineTotal = item.unitPrice * effectiveQty;
          final shortNote = (!isFinalized &&
                  isUsingGivenQuantities &&
                  effectiveQty < item.quantityOrdered)
              ? 'Given $qtyStr of ${item.quantityOrdered % 1 == 0 ? item.quantityOrdered.toInt() : item.quantityOrdered} ${item.unit}'
              : '';

          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      flex: 5,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            item.itemName,
                            style: pw.TextStyle(
                                fontSize: 8, fontWeight: pw.FontWeight.bold),
                          ),
                          if (opts.isNotEmpty)
                            pw.Text(
                              opts,
                              style: const pw.TextStyle(
                                  fontSize: 6.5, color: PdfColors.grey700),
                            ),
                          if (shortNote.isNotEmpty)
                            pw.Text(
                              shortNote,
                              style: const pw.TextStyle(
                                  fontSize: 6.5, color: PdfColors.grey700),
                            ),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        '$qtyStr ${item.unit}',
                        textAlign: pw.TextAlign.center,
                        style: const pw.TextStyle(fontSize: 7.5),
                      ),
                    ),
                    if (!isDeliveryChallan) ...[
                      pw.Expanded(
                        flex: 2,
                        child: pw.Text(
                          item.unitPrice.toStringAsFixed(2),
                          textAlign: pw.TextAlign.right,
                          style: const pw.TextStyle(fontSize: 7.5),
                        ),
                      ),
                      pw.Expanded(
                        flex: 3,
                        child: pw.Text(
                          lineTotal.toStringAsFixed(2),
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(
                              fontSize: 8, fontWeight: pw.FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          );
        }),

        pw.Divider(thickness: 0.8),

        // Financial Breakdown (Matching WhatsApp Bill)
        if (!isDeliveryChallan) ...[
          _buildThermalRow('Subtotal:', 'Rs. ${breakdown.subtotal.toStringAsFixed(2)}'),
          if (breakdown.discountAmount > 0)
            _buildThermalRow('Discount:', '- Rs. ${breakdown.discountAmount.toStringAsFixed(2)}'),
          if (breakdown.applyGst)
            _buildThermalRow('GST (${breakdown.gstRate}%):', '+ Rs. ${breakdown.gstAmount.toStringAsFixed(2)}'),
          for (final charge in breakdown.otherCharges)
            _buildThermalRow('${charge.name}:', '+ Rs. ${charge.amount.toStringAsFixed(2)}'),
          pw.Divider(thickness: 0.5),
          // Grand Total
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('GRAND TOTAL:',
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
              pw.Text('Rs. ${grandTotal.toStringAsFixed(2)}',
                  style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            ],
          ),
          pw.SizedBox(height: 3),
          if (order.paidAmount > 0 || order.dueAmount > 0) ...[
            pw.Divider(thickness: 0.5),
            _buildThermalRow('Paid Amount:', 'Rs. ${order.paidAmount.toStringAsFixed(2)}'),
            if ((grandTotal - order.paidAmount) > 0.01)
              _buildThermalRow('Balance Due (Khata):', 'Rs. ${(grandTotal - order.paidAmount).toStringAsFixed(2)}', isBold: true),
            if (order.paidAmount > grandTotal && grandTotal > 0)
              _buildThermalRow('Advance Credit:', 'Rs. ${(order.paidAmount - grandTotal).toStringAsFixed(2)}'),
          ],
          pw.Divider(thickness: 0.8),
        ],

        // UPI QR Code
        if (upiId.isNotEmpty && grandTotal > 0 && !isDeliveryChallan) ...[
          pw.Center(
            child: pw.Column(
              children: [
                pw.SizedBox(height: 3),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data:
                      'upi://pay?pa=$upiId&pn=${Uri.encodeComponent(shopName)}&am=${((grandTotal - order.paidAmount) > 0.01 ? (grandTotal - order.paidAmount) : grandTotal).toStringAsFixed(2)}&cu=INR&tn=${Uri.encodeComponent(order.formattedOrderId)}',
                  width: 65,
                  height: 65,
                ),
                pw.SizedBox(height: 2),
                pw.Text('Scan with PhonePe / GPay / Paytm to Pay',
                    style: const pw.TextStyle(fontSize: 6.5)),
                pw.SizedBox(height: 3),
              ],
            ),
          ),
          pw.Divider(thickness: 0.5),
        ],

        // Footer
        pw.Center(
          child: pw.Text(
            'Thank you for your business! Visit again.',
            style: const pw.TextStyle(fontSize: 7.5),
            textAlign: pw.TextAlign.center,
          ),
        ),
        if (digitalStamp.isNotEmpty) ...[
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Text(
              digitalStamp,
              style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold),
              textAlign: pw.TextAlign.center,
            ),
          ),
        ],
        if (!ShopCustomizationService.instance.isPureOfflineMode &&
            ShopSyncService.instance.liveRateCardUrl != null) ...[
          pw.SizedBox(height: 3),
          pw.Center(
            child: pw.Text(
              'Live Rates: ${ShopSyncService.instance.liveRateCardUrl}',
              style: const pw.TextStyle(fontSize: 6.5),
              textAlign: pw.TextAlign.center,
            ),
          ),
        ],
        if (ShopCustomizationService.instance.whatsappChannelUrl.isNotEmpty) ...[
          pw.SizedBox(height: 2),
          pw.Center(
            child: pw.Text(
              'Rate Channel: ${ShopCustomizationService.instance.whatsappChannelUrl}',
              style: const pw.TextStyle(fontSize: 6.5),
              textAlign: pw.TextAlign.center,
            ),
          ),
        ],
        pw.SizedBox(height: 8),
      ],
    );
  }

  /// Generates and opens/prints a full A4 Shop Counter QR Poster for customers to scan Live Rates
  /// (and optional WhatsApp Channel) at the shop counter.
  Future<void> printCounterRateQrPoster({
    required String shopName,
    required String shopCode,
    required String rateUrl,
    String whatsappChannelUrl = '',
    String shopPhone = '',
  }) async {
    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (context) => pw.Center(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(28),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.teal700, width: 3),
              borderRadius: pw.BorderRadius.circular(16),
            ),
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                pw.Text(
                  shopName.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 24,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.teal900,
                  ),
                  textAlign: pw.TextAlign.center,
                ),
                if (shopPhone.isNotEmpty) ...[
                  pw.SizedBox(height: 4),
                  pw.Text('Phone: $shopPhone',
                      style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
                ],
                pw.SizedBox(height: 18),
                pw.Text(
                  'SCAN FOR LIVE PRODUCT RATES',
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.teal800,
                  ),
                ),
                pw.SizedBox(height: 14),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: rateUrl,
                  width: 210,
                  height: 210,
                ),
                pw.SizedBox(height: 10),
                pw.Text(rateUrl,
                    style: const pw.TextStyle(fontSize: 10, color: PdfColors.teal900)),
                if (whatsappChannelUrl.isNotEmpty) ...[
                  pw.SizedBox(height: 22),
                  pw.Divider(color: PdfColors.grey400),
                  pw.SizedBox(height: 14),
                  pw.Text(
                    'JOIN WHATSAPP CHANNEL FOR DAILY RATE UPDATES',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.green800,
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: whatsappChannelUrl,
                    width: 130,
                    height: 130,
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(whatsappChannelUrl,
                      style: const pw.TextStyle(fontSize: 9, color: PdfColors.green900)),
                ],
                pw.SizedBox(height: 14),
                pw.Text('Shop Code: $shopCode',
                    style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
              ],
            ),
          ),
        ),
      ),
    );
    await Printing.layoutPdf(
      onLayout: (format) async => pdf.save(),
      name: '${shopName.replaceAll(' ', '_')}_Live_Rate_QR.pdf',
    );
  }

  pw.Widget _buildThermalRow(String label, String value, {bool isBold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildPdfRow(String label, String value, {bool isBold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label,
              style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight:
                      isBold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          pw.Text(value,
              style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight:
                      isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                  color: isBold ? PdfColors.teal900 : PdfColors.black)),
        ],
      ),
    );
  }

  /// Generates Customer Statement of Account / Khata Ledger PDF
  Future<Uint8List> generateCustomerKhataStatementPdf({
    required String customerName,
    String? customerPhone,
    required List<Map<String, dynamic>> ledgerEntries,
    required double totalDue,
    required double totalBilled,
    required double totalPaid,
  }) async {
    final pdf = pw.Document();
    final shopService = ShopCustomizationService.instance;
    final shopName = shopService.shopName;
    final shopPhone = shopService.shopPhone;
    final shopAddress = shopService.shopAddress;
    final gstin = shopService.gstin;
    final upiId = shopService.upiId;
    final dateStr = DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now());

    final upiUri = upiId.isNotEmpty
        ? 'upi://pay?pa=$upiId&pn=${Uri.encodeComponent(shopName)}&am=${totalDue > 0 ? totalDue.toStringAsFixed(2) : "0"}&cu=INR'
        : '';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) {
          return [
            // Header
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      shopName,
                      style: pw.TextStyle(
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.teal900,
                      ),
                    ),
                    if (shopAddress.isNotEmpty)
                      pw.Text(shopAddress,
                          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                    if (shopPhone.isNotEmpty)
                      pw.Text('Phone: $shopPhone',
                          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                    if (gstin.isNotEmpty)
                      pw.Text('GSTIN: $gstin',
                          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.teal50,
                    borderRadius: pw.BorderRadius.circular(8),
                    border: pw.Border.all(color: PdfColors.teal300),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'KHATA STATEMENT',
                        style: pw.TextStyle(
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.teal900,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text('Date: $dateStr',
                          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 14),
            pw.Divider(thickness: 1, color: PdfColors.grey300),
            pw.SizedBox(height: 8),

            // Customer Info Box & Balance Banner
            pw.Row(
              children: [
                pw.Expanded(
                  flex: 3,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(10),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey100,
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('STATEMENT FOR:',
                            style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColors.grey600)),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          customerName,
                          style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
                        ),
                        if (customerPhone != null && customerPhone.isNotEmpty)
                          pw.Text('Phone: $customerPhone',
                              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  flex: 2,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(10),
                    decoration: pw.BoxDecoration(
                      color: totalDue > 0.01 ? PdfColors.red50 : PdfColors.green50,
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(
                        color: totalDue > 0.01 ? PdfColors.red300 : PdfColors.green300,
                      ),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.Text(
                          totalDue > 0.01
                              ? 'NET BALANCE DUE'
                              : (totalDue < -0.01
                                  ? 'ADVANCE CREDIT'
                                  : 'ACCOUNT STATUS'),
                          style: pw.TextStyle(
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                            color: totalDue > 0.01 ? PdfColors.red900 : PdfColors.green900,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          totalDue > 0.01
                              ? 'Rs. ${totalDue.toStringAsFixed(2)}'
                              : (totalDue < -0.01
                                  ? 'Rs. ${(-totalDue).toStringAsFixed(2)}'
                                  : 'ALL SETTLED'),
                          style: pw.TextStyle(
                            fontSize: 16,
                            fontWeight: pw.FontWeight.bold,
                            color: totalDue > 0.01 ? PdfColors.red900 : PdfColors.green900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 14),

            // Ledger Table
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: const {
                0: pw.FlexColumnWidth(2.2),
                1: pw.FlexColumnWidth(3.8),
                2: pw.FlexColumnWidth(2.0),
                3: pw.FlexColumnWidth(2.0),
                4: pw.FlexColumnWidth(2.2),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.teal700),
                  children: [
                    _cellHeader('Date'),
                    _cellHeader('Particulars / Ref'),
                    _cellHeader('Debit (Gave Rs. )'),
                    _cellHeader('Credit (Got Rs. )'),
                    _cellHeader('Balance (Rs. )'),
                  ],
                ),
                ...ledgerEntries.map((e) {
                  final date = e['date'] as DateTime? ?? DateTime.now();
                  final dateFormatted = DateFormat('dd/MM/yyyy').format(date);
                  final title = e['title'] as String? ?? '';
                  final subtitle = (e['subtitle'] as String?)?.trim() ?? '';
                  final particulars =
                      subtitle.isNotEmpty ? '$title\n$subtitle' : title;
                  final debit = (e['debit'] as num?)?.toDouble() ?? 0.0;
                  final credit = (e['credit'] as num?)?.toDouble() ?? 0.0;
                  final bal = (e['running_balance'] as num?)?.toDouble() ?? 0.0;

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: debit > 0 ? PdfColors.white : PdfColors.green50,
                    ),
                    children: [
                      _cellText(dateFormatted, align: pw.TextAlign.center),
                      _cellText(particulars),
                      _cellText(
                        debit > 0 ? debit.toStringAsFixed(2) : '-',
                        align: pw.TextAlign.right,
                        color: debit > 0 ? PdfColors.red900 : PdfColors.black,
                      ),
                      _cellText(
                        credit > 0 ? credit.toStringAsFixed(2) : '-',
                        align: pw.TextAlign.right,
                        color: credit > 0 ? PdfColors.green900 : PdfColors.black,
                      ),
                      _cellText(
                        bal.toStringAsFixed(2),
                        align: pw.TextAlign.right,
                        bold: true,
                      ),
                    ],
                  );
                }),
              ],
            ),
            pw.SizedBox(height: 14),

            // Summary & QR Block
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                if (upiId.isNotEmpty && totalDue > 0.01)
                  pw.Row(
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: upiUri,
                        width: 75,
                        height: 75,
                      ),
                      pw.SizedBox(width: 10),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Scan to Pay via UPI',
                              style: pw.TextStyle(
                                  fontWeight: pw.FontWeight.bold, fontSize: 10)),
                          pw.Text('UPI ID: $upiId',
                              style: const pw.TextStyle(
                                  fontSize: 8, color: PdfColors.grey700)),
                          pw.Text('GPay / PhonePe / Paytm',
                              style: const pw.TextStyle(
                                  fontSize: 8, color: PdfColors.grey600)),
                        ],
                      ),
                    ],
                  )
                else
                  pw.SizedBox(width: 10),
                pw.Container(
                  width: 200,
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.grey100,
                    borderRadius: pw.BorderRadius.circular(8),
                    border: pw.Border.all(color: PdfColors.grey300),
                  ),
                  child: pw.Column(
                    children: [
                      _summaryRow('Total Billed:', 'Rs. ${totalBilled.toStringAsFixed(2)}'),
                      pw.SizedBox(height: 4),
                      _summaryRow('Total Paid:', 'Rs. ${totalPaid.toStringAsFixed(2)}'),
                      pw.Divider(thickness: 0.5, color: PdfColors.grey400),
                      _summaryRow(
                        'Net Balance Due:',
                        'Rs. ${totalDue.toStringAsFixed(2)}',
                        bold: true,
                        color: totalDue > 0 ? PdfColors.red900 : PdfColors.green900,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 24),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Computer-generated Khata Statement',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500)),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('For $shopName',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
                    pw.SizedBox(height: 20),
                    pw.Text('Authorized Signatory',
                        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
                  ],
                ),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  /// Generates Market Udhaar Outstanding Summary PDF report for the business owner
  Future<Uint8List> generateKhataMarketSummaryPdf(
    List<Map<String, dynamic>> khataList,
    Map<String, dynamic> metrics,
  ) async {
    final pdf = pw.Document();
    final shopService = ShopCustomizationService.instance;
    final shopName = shopService.shopName;
    final dateStr = DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now());

    final totalDue = (metrics['totalMarketDue'] as num?)?.toDouble() ?? 0.0;
    final overdue30 = (metrics['overdue30Days'] as num?)?.toDouble() ?? 0.0;
    final dueCount = (metrics['dueCustomersCount'] as num?)?.toInt() ?? 0;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) {
          return [
            // Header
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      shopName,
                      style: pw.TextStyle(
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.teal900,
                      ),
                    ),
                    pw.Text('MARKET CREDIT & UDHAAR REPORT',
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.red900,
                        )),
                  ],
                ),
                pw.Text('Generated: $dateStr',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Divider(thickness: 1, color: PdfColors.grey300),
            pw.SizedBox(height: 8),

            // 3 Summary Metric Cards
            pw.Row(
              children: [
                pw.Expanded(
                  child: _metricCard('TOTAL OUTSTANDING', 'Rs. ${totalDue.toStringAsFixed(2)}',
                      PdfColors.red900, PdfColors.red50),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  child: _metricCard('OVERDUE (>30 DAYS)', 'Rs. ${overdue30.toStringAsFixed(2)}',
                      PdfColors.orange900, PdfColors.orange50),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  child: _metricCard('ACTIVE DEBTORS', '$dueCount Customers',
                      PdfColors.teal900, PdfColors.teal50),
                ),
              ],
            ),
            pw.SizedBox(height: 14),

            // Customers Table
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: const {
                0: pw.FlexColumnWidth(0.8),
                1: pw.FlexColumnWidth(3.5),
                2: pw.FlexColumnWidth(2.2),
                3: pw.FlexColumnWidth(1.8),
                4: pw.FlexColumnWidth(2.2),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey800),
                  children: [
                    _cellHeader('#', color: PdfColors.white),
                    _cellHeader('Customer Name', color: PdfColors.white),
                    _cellHeader('Phone', color: PdfColors.white),
                    _cellHeader('Ageing (Days)', color: PdfColors.white),
                    _cellHeader('Balance Due (Rs. )', color: PdfColors.white),
                  ],
                ),
                ...khataList.asMap().entries.map((entry) {
                  final index = entry.key + 1;
                  final item = entry.value;
                  final name = item['customer_name'] as String? ?? '';
                  final phone = item['customer_phone'] as String? ?? '-';
                  final due = (item['balance_due'] as num?)?.toDouble() ?? 0.0;
                  final days = (item['days_overdue'] as num?)?.toInt() ?? 0;

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: days >= 30 ? PdfColors.red50 : PdfColors.white,
                    ),
                    children: [
                      _cellText('$index', align: pw.TextAlign.center),
                      _cellText(name, bold: true),
                      _cellText(phone, align: pw.TextAlign.center),
                      _cellText(
                        days > 0 ? '$days days' : 'Current',
                        align: pw.TextAlign.center,
                        color: days >= 30 ? PdfColors.red900 : PdfColors.grey800,
                        bold: days >= 30,
                      ),
                      _cellText(
                        due.toStringAsFixed(2),
                        align: pw.TextAlign.right,
                        bold: true,
                        color: due > 0 ? PdfColors.red900 : PdfColors.green900,
                      ),
                    ],
                  );
                }),
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Total market balance across all customers: Rs. ${totalDue.toStringAsFixed(2)}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text('Shop Management System',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500)),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  static pw.Widget _metricCard(
      String title, String value, PdfColor textColor, PdfColor bgColor) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: bgColor,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: textColor, width: 0.5),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title,
              style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: textColor)),
          pw.SizedBox(height: 2),
          pw.Text(value,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: textColor)),
        ],
      ),
    );
  }

  static pw.Widget _summaryRow(String label, String value,
      {bool bold = false, PdfColor? color}) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label,
            style: pw.TextStyle(
                fontSize: 9,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        pw.Text(value,
            style: pw.TextStyle(
                fontSize: 9,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: color ?? PdfColors.black)),
      ],
    );
  }

  static pw.Widget _cellHeader(String text, {PdfColor color = PdfColors.white}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(
        text,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(color: color, fontSize: 8, fontWeight: pw.FontWeight.bold),
      ),
    );
  }

  static pw.Widget _cellText(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    PdfColor color = PdfColors.black,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
        ),
      ),
    );
  }

  /// Shares Customer Khata Statement PDF
  Future<void> shareCustomerKhataStatement({
    required String customerName,
    String? customerPhone,
    required List<Map<String, dynamic>> ledgerEntries,
    required double totalDue,
    required double totalBilled,
    required double totalPaid,
  }) async {
    final bytes = await generateCustomerKhataStatementPdf(
      customerName: customerName,
      customerPhone: customerPhone,
      ledgerEntries: ledgerEntries,
      totalDue: totalDue,
      totalBilled: totalBilled,
      totalPaid: totalPaid,
    );
    final tempDir = await getTemporaryDirectory();
    final cleanName = customerName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
    final file = File('${tempDir.path}/Khata_Statement_$cleanName.pdf');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Khata Statement of Account for $customerName (Due: Rs. ${totalDue.toStringAsFixed(2)})',
    );
  }

  /// Prints Customer Khata Statement PDF
  Future<void> printCustomerKhataStatement({
    required String customerName,
    String? customerPhone,
    required List<Map<String, dynamic>> ledgerEntries,
    required double totalDue,
    required double totalBilled,
    required double totalPaid,
  }) async {
    final bytes = await generateCustomerKhataStatementPdf(
      customerName: customerName,
      customerPhone: customerPhone,
      ledgerEntries: ledgerEntries,
      totalDue: totalDue,
      totalBilled: totalBilled,
      totalPaid: totalPaid,
    );
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      name: 'Khata_Statement_$customerName',
    );
  }

  /// Shares Market Udhaar Summary PDF
  Future<void> shareKhataMarketSummary(
    List<Map<String, dynamic>> khataList,
    Map<String, dynamic> metrics,
  ) async {
    final bytes = await generateKhataMarketSummaryPdf(khataList, metrics);
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/Market_Udhaar_Summary_${DateFormat("ddMMyyyy").format(DateTime.now())}.pdf');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Market Udhaar Summary Report - Total Outstanding: Rs. ${(metrics["totalMarketDue"] as num?)?.toDouble().toStringAsFixed(2) ?? "0"}',
    );
  }

  /// Generates crisp vector PDF bytes for receipts/bills (kept under the legacy
  /// method name for caller compatibility without bitmap rasterization).
  Future<Uint8List> generateReceiptImagePdfBytes(
    OrderDetails details, {
    int? customerBillNumber,
  }) {
    return generatePdfBytes(
      details,
      customerBillNumber: customerBillNumber,
    );
  }

  static Future<void> cleanupStaleTempPdfs() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      await for (final entity in tempDir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.pdf')) {
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
  }

  /// Prints to Bluetooth printer, thermal printer, or system printer
  /// using compact vector PDF output.
  Future<void> printReceipt(
    OrderDetails details, {
    bool isDeliveryChallan = false,
    bool isThermal58mm = false,
    int? customerBillNumber,
    bool? useGivenQuantities,
  }) async {
    unawaited(cleanupStaleTempPdfs());
    final resolved =
        details.resolveBillForShare(useGivenQuantities: useGivenQuantities);
    final thermalHeightMm = math.max(
      120.0,
      78.0 + (resolved.items.length * 14.0) + 32.0,
    );
    final pageFormat = isThermal58mm
        ? PdfPageFormat(
            58 * PdfPageFormat.mm,
            thermalHeightMm * PdfPageFormat.mm,
            marginAll: 2 * PdfPageFormat.mm,
          )
        : PdfPageFormat.a4;
    final bytes = await generatePdfBytes(
      details,
      isDeliveryChallan: isDeliveryChallan,
      isThermal58mm: isThermal58mm,
      customerBillNumber: customerBillNumber,
      useGivenQuantities: useGivenQuantities,
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      format: pageFormat,
      name:
          '${details.order.formattedOrderId}_${isThermal58mm ? "Thermal" : (isDeliveryChallan ? "Challan" : "Invoice")}',
    );
  }

  /// Shares PDF as a file via WhatsApp or other apps
  Future<void> sharePdf(
    OrderDetails details, {
    bool isDeliveryChallan = false,
    int? customerBillNumber,
    bool? useGivenQuantities,
  }) async {
    final bytes = await generatePdfBytes(
      details,
      isDeliveryChallan: isDeliveryChallan,
      customerBillNumber: customerBillNumber,
      useGivenQuantities: useGivenQuantities,
    );
    final tempDir = await getTemporaryDirectory();
    final filename =
        '${details.order.formattedOrderId}_${isDeliveryChallan ? "Challan" : "Bill"}.pdf';
    final file = File('${tempDir.path}/$filename');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text:
          '${isDeliveryChallan ? "Delivery Challan" : "Order Receipt"} for ${details.order.customerNameSnapshot} (${details.order.formattedOrderId})',
    );
  }

  /// Generates and shares Daily Collections Report PDF
  Future<void> shareDailyCollectionsPdf(
    DateTime date,
    List<Map<String, dynamic>> collections,
  ) async {
    final pdf = pw.Document();
    final shopService = ShopCustomizationService.instance;
    final shopName = shopService.shopName;
    final shopPhone = shopService.shopPhone;
    final shopAddress = shopService.shopAddress;
    final dateStr = DateFormat('dd MMMM yyyy (EEEE)').format(date);

    double totalAmount = 0;
    for (final c in collections) {
      totalAmount += (c['amount'] as num?)?.toDouble() ?? 0.0;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) => [
          // Header
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    shopName,
                    style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.teal900,
                    ),
                  ),
                  if (shopAddress.isNotEmpty)
                    pw.Text(shopAddress, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                  if (shopPhone.isNotEmpty)
                    pw.Text('Phone: $shopPhone', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.teal800,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      'DAILY COLLECTION REPORT',
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(dateStr, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Divider(thickness: 1, color: PdfColors.teal700),
          pw.SizedBox(height: 8),

          // Summary Box
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.teal50,
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: PdfColors.teal200),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Total Collected Entries: ${collections.length}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11, color: PdfColors.teal900)),
                pw.Text('Total Amount Collected: Rs. ${totalAmount.toStringAsFixed(2)}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13, color: PdfColors.teal900)),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // Collections Table
          pw.TableHelper.fromTextArray(
            headers: ['#', 'Customer & Location', 'Phone', 'Mode', 'Time', 'Collected', 'Remaining Due'],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: {
              0: const pw.FixedColumnWidth(24),
              1: const pw.FlexColumnWidth(3.0),
              2: const pw.FlexColumnWidth(1.8),
              3: const pw.FlexColumnWidth(1.2),
              4: const pw.FlexColumnWidth(1.4),
              5: const pw.FlexColumnWidth(1.6),
              6: const pw.FlexColumnWidth(1.6),
            },
            data: List<List<dynamic>>.generate(collections.length, (index) {
              final item = collections[index];
              final name = item['customer_name'] as String? ?? 'Customer';
              final loc = (item['customer_location'] as String?)?.trim() ?? '';
              final nameWithLoc = loc.isNotEmpty ? '$name\n($loc)' : name;
              final phone = item['customer_phone'] as String? ?? '-';
              final mode = (item['payment_mode'] as String? ?? 'Cash').toUpperCase();
              final dtStr = item['created_at'] as String?;
              String timeStr = '-';
              if (dtStr != null) {
                final dt = DateTime.tryParse(dtStr);
                if (dt != null) timeStr = DateFormat('hh:mm a').format(dt);
              }
              final amt = (item['amount'] as num?)?.toDouble() ?? 0.0;
              final remDue = (item['remaining_due'] as num?)?.toDouble() ?? 0.0;

              return [
                '${index + 1}',
                nameWithLoc,
                phone,
                mode,
                timeStr,
                'Rs. ${amt.toStringAsFixed(2)}',
                'Rs. ${remDue.toStringAsFixed(2)}',
              ];
            }),
          ),
          pw.SizedBox(height: 12),

          // Footer
          pw.Divider(thickness: 0.5, color: PdfColors.grey400),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Generated by Shop Management Notebook App',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
              pw.Text('Page 1 of 1 • Total: Rs. ${totalAmount.toStringAsFixed(2)}',
                  style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
            ],
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final tempDir = await getTemporaryDirectory();
    final filename = 'Daily_Collections_${DateFormat("yyyyMMdd").format(date)}.pdf';
    final file = File('${tempDir.path}/$filename');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '$shopName - Daily Collections Report ($dateStr) - Total: Rs. ${totalAmount.toStringAsFixed(2)}',
    );
  }

  /// Generates and shares Lifetime Business Report PDF
  Future<void> shareLifetimeReportPdf(
    Map<String, dynamic> report, {
    String? locationFilter,
    String? staffFilter,
    String? dateRangeLabel,
  }) async {
    final pdf = pw.Document();
    final shopService = ShopCustomizationService.instance;
    final shopName = shopService.shopName;
    final shopPhone = shopService.shopPhone;
    final shopAddress = shopService.shopAddress;

    final totalSales = (report['totalSales'] as num?)?.toDouble() ?? 0.0;
    final totalCollected = (report['totalCollected'] as num?)?.toDouble() ?? 0.0;
    final totalMarketDue = (report['totalMarketDue'] as num?)?.toDouble() ?? 0.0;
    final advancePool = (report['advancePoolTotal'] as num?)?.toDouble() ?? 0.0;
    final totalOrders = (report['totalOrders'] as num?)?.toInt() ?? 0;
    final completedOrders = (report['completedOrders'] as num?)?.toInt() ?? 0;
    final pendingOrders = (report['pendingOrders'] as num?)?.toInt() ?? 0;
    final aov = (report['averageOrderValue'] as num?)?.toDouble() ?? 0.0;
    final basketSize = (report['avgBasketSize'] as num?)?.toDouble() ?? 0.0;
    final totalDiscounts = (report['totalDiscountsGiven'] as num?)?.toDouble() ?? 0.0;
    final totalGst = (report['totalGstBilled'] as num?)?.toDouble() ?? 0.0;
    final cash = (report['cashCollected'] as num?)?.toDouble() ?? 0.0;
    final upi = (report['upiCollected'] as num?)?.toDouble() ?? 0.0;
    final healthGrade = report['healthGrade'] as String? ?? 'Grade A';
    final healthScore = (report['healthScore'] as num?)?.toInt() ?? 85;
    final repeatRate = (report['repeatRatePercentage'] as num?)?.toDouble() ?? 0.0;
    final dsoDays = (report['avgDsoDays'] as num?)?.toInt() ?? 14;

    final topProducts = (report['topProducts'] as List?) ?? [];
    final topBuyers = (report['topBuyers'] as List?) ?? [];
    final topPayers = (report['topPayers'] as List?) ?? [];
    final highestDues = (report['highestDueCustomers'] as List?) ?? [];
    final categorySales = (report['categorySales'] as List?) ?? [];
    final staffLeaderboard = (report['staffLeaderboard'] as List?) ?? [];

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) => [
          // Header
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    shopName,
                    style: pw.TextStyle(
                      fontSize: 22,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.teal900,
                    ),
                  ),
                  if (shopAddress.isNotEmpty)
                    pw.Text(shopAddress, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                  if (shopPhone.isNotEmpty)
                    pw.Text('Phone: $shopPhone', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.teal800,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      'LIFETIME BUSINESS ANALYTICS',
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'Period: ${dateRangeLabel ?? "All Time"}${locationFilter != null ? " • Loc: $locationFilter" : ""}',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Divider(thickness: 1, color: PdfColors.teal700),
          pw.SizedBox(height: 8),

          // Financial Health & KPI Highlights
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: pw.BorderRadius.circular(6),
              border: pw.Border.all(color: PdfColors.grey300),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('STORE FINANCIAL HEALTH: $healthGrade ($healthScore/100)',
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
                pw.Text('Repeat Rate: ${repeatRate.toStringAsFixed(1)}% • Avg Debt Clearance: $dsoDays Days',
                    style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey800)),
              ],
            ),
          ),
          pw.SizedBox(height: 8),

          // KPI Box Grid
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.teal50,
                    borderRadius: pw.BorderRadius.circular(6),
                    border: pw.Border.all(color: PdfColors.teal200),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('TOTAL SALES (BILLED)', style: const pw.TextStyle(fontSize: 8, color: PdfColors.teal800)),
                      pw.SizedBox(height: 2),
                      pw.Text('Rs. ${totalSales.toStringAsFixed(0)}',
                          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
                      pw.Text('$totalOrders Orders ($completedOrders Done • $pendingOrders Pend)',
                          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 6),
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.blue50,
                    borderRadius: pw.BorderRadius.circular(6),
                    border: pw.Border.all(color: PdfColors.blue200),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('TOTAL COLLECTED', style: const pw.TextStyle(fontSize: 8, color: PdfColors.blue800)),
                      pw.SizedBox(height: 2),
                      pw.Text('Rs. ${totalCollected.toStringAsFixed(0)}',
                          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                      pw.Text('Cash Rs. ${cash.toStringAsFixed(0)} | UPI Rs. ${upi.toStringAsFixed(0)}', style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 6),
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.red50,
                    borderRadius: pw.BorderRadius.circular(6),
                    border: pw.Border.all(color: PdfColors.red200),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('MARKET UDHAAR (DUE)', style: const pw.TextStyle(fontSize: 8, color: PdfColors.red800)),
                      pw.SizedBox(height: 2),
                      pw.Text('Rs. ${totalMarketDue.toStringAsFixed(0)}',
                          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
                      pw.Text('Advance Pool: Rs. ${advancePool.toStringAsFixed(0)}', style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 6),
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.amber50,
                    borderRadius: pw.BorderRadius.circular(6),
                    border: pw.Border.all(color: PdfColors.amber200),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('AVG ORDER (AOV)', style: pw.TextStyle(fontSize: 8, color: PdfColors.amber900)),
                      pw.SizedBox(height: 2),
                      pw.Text('Rs. ${aov.toStringAsFixed(0)}',
                          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.amber900)),
                      pw.Text('${basketSize.toStringAsFixed(1)} items/bill', style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Total Discounts Given: Rs. ${totalDiscounts.toStringAsFixed(0)}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
              pw.Text('Total GST Tax Billed: Rs. ${totalGst.toStringAsFixed(0)}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
            ],
          ),
          pw.SizedBox(height: 14),

          // Top Selling Products Section
          pw.Text('TOP SELLING PRODUCTS', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['#', 'Product Name', 'Total Qty Sold', 'Total Revenue'],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            data: List<List<dynamic>>.generate(topProducts.take(8).length, (index) {
              final p = topProducts[index];
              final name = p['item_name'] as String? ?? '';
              final unit = p['unit'] as String? ?? '';
              final qty = (p['total_qty'] as num?)?.toDouble() ?? 0.0;
              final rev = (p['total_rev'] as num?)?.toDouble() ?? 0.0;
              return [
                '${index + 1}',
                name,
                '${qty % 1 == 0 ? qty.toInt() : qty.toStringAsFixed(1)} $unit',
                'Rs. ${rev.toStringAsFixed(2)}',
              ];
            }),
          ),
          pw.SizedBox(height: 16),

          // Customer Insights: Top Buyers & Top Payers Side by Side
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('TOP HIGH-VALUE BUYERS', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
                    pw.SizedBox(height: 6),
                    pw.TableHelper.fromTextArray(
                      headers: ['Customer', 'Location', 'Total Bought'],
                      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: PdfColors.white),
                      headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
                      cellStyle: const pw.TextStyle(fontSize: 8),
                      data: List<List<dynamic>>.generate(topBuyers.take(6).length, (index) {
                        final b = topBuyers[index];
                        final name = b['name'] as String? ?? '';
                        final loc = b['location'] as String? ?? '-';
                        final val = (b['total_bought'] as num?)?.toDouble() ?? 0.0;
                        return [name, loc, 'Rs. ${val.toStringAsFixed(0)}'];
                      }),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('TOP HIGHEST OUTSTANDING DUES', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
                    pw.SizedBox(height: 6),
                    pw.TableHelper.fromTextArray(
                      headers: ['Customer', 'Location', 'Balance Due'],
                      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: PdfColors.white),
                      headerDecoration: const pw.BoxDecoration(color: PdfColors.red700),
                      cellStyle: const pw.TextStyle(fontSize: 8),
                      data: List<List<dynamic>>.generate(highestDues.take(6).length, (index) {
                        final d = highestDues[index];
                        final name = d['customer_name'] as String? ?? '';
                        final loc = (d['customer_location'] as String?)?.trim() ?? '-';
                        final val = (d['balance_due'] as num?)?.toDouble() ?? 0.0;
                        return [name, loc.isNotEmpty ? loc : '-', 'Rs. ${val.toStringAsFixed(0)}'];
                      }),
                    ),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          if (topPayers.isNotEmpty) ...[
            pw.Text('TOP PAYERS (CASH & UPI RECOVERED)', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: ['Customer', 'Location', 'Total Paid'],
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.blue700),
              cellStyle: const pw.TextStyle(fontSize: 8),
              data: List<List<dynamic>>.generate(topPayers.take(6).length, (index) {
                final p = topPayers[index];
                final name = p['customer_name'] as String? ?? '';
                final loc = (p['customer_location'] as String?)?.trim() ?? '-';
                final val = (p['total_paid'] as num?)?.toDouble() ?? 0.0;
                return [name, loc.isNotEmpty ? loc : '-', 'Rs. ${val.toStringAsFixed(0)}'];
              }),
            ),
            pw.SizedBox(height: 16),
          ],

          if (categorySales.isNotEmpty) ...[
            pw.Text('CATEGORY & DEPARTMENT SALES', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: ['Category / Department', 'Total Sales', 'Items Count'],
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
              cellStyle: const pw.TextStyle(fontSize: 8),
              data: List<List<dynamic>>.generate(categorySales.take(5).length, (index) {
                final cat = categorySales[index];
                final name = cat['category'] as String? ?? 'General';
                final s = (cat['category_sales'] as num?)?.toDouble() ?? 0.0;
                final count = (cat['item_count'] as num?)?.toInt() ?? 0;
                return [name, 'Rs. ${s.toStringAsFixed(0)}', '$count items'];
              }),
            ),
            pw.SizedBox(height: 16),
          ],

          if (staffLeaderboard.isNotEmpty) ...[
            pw.Text('PARTNER & DEVICE PERFORMANCE LEADERBOARD', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: ['Partner / Counter', 'Orders Taken', 'Total Billed', 'Direct Collected'],
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
              cellStyle: const pw.TextStyle(fontSize: 8),
              data: List<List<dynamic>>.generate(staffLeaderboard.take(5).length, (index) {
                final st = staffLeaderboard[index];
                final name = st['staff_name'] as String? ?? 'Store';
                final ords = (st['orders_taken'] as num?)?.toInt() ?? 0;
                final sales = (st['total_sales'] as num?)?.toDouble() ?? 0.0;
                final col = (st['direct_collected'] as num?)?.toDouble() ?? 0.0;
                return [name, '$ords orders', 'Rs. ${sales.toStringAsFixed(0)}', 'Rs. ${col.toStringAsFixed(0)}'];
              }),
            ),
            pw.SizedBox(height: 16),
          ],

          pw.Divider(thickness: 0.5, color: PdfColors.grey400),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('Lifetime Business Analytics Summary • Generated automatically',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
              pw.Text('Shop Management Notebook App',
                  style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900)),
            ],
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final tempDir = await getTemporaryDirectory();
    final filename = 'Lifetime_Business_Report_${DateFormat("yyyyMMdd").format(DateTime.now())}.pdf';
    final file = File('${tempDir.path}/$filename');
    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '$shopName - Lifetime Business Analytics Report (Sales: Rs. ${totalSales.toStringAsFixed(2)})',
    );
  }
}
