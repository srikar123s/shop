import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shop/database/database_helper.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/models/customer.dart';
import 'package:shop/models/order.dart';
import 'package:shop/models/product.dart';
import 'package:shop/repositories/customer_repository.dart';
import 'package:shop/repositories/order_repository.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/services/draft_order_service.dart';
import 'package:shop/services/excel_product_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late CustomerRepository customerRepo;
  late ProductRepository productRepo;
  late OrderRepository orderRepo;
  var testCounter = 0;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('shop_high_impact_test_');
    testCounter++;
    await DatabaseHelper.instance.close();
    DatabaseHelper.testDbPathOverride =
        p.join(tempDir.path, 'high_impact_$testCounter.db');
    dbHelper = DatabaseHelper.instance;
    customerRepo = CustomerRepository(dbHelper);
    productRepo = ProductRepository(dbHelper);
    orderRepo = OrderRepository(dbHelper);
    await dbHelper.database;
  });

  tearDown(() async {
    await dbHelper.close();
    DatabaseHelper.testDbPathOverride = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('ExcelProductService.parsePriceValue handles Rs/INR/symbols cleanly', () {
    expect(ExcelProductService.parsePriceValue('Rs. 120'), 120.0);
    expect(ExcelProductService.parsePriceValue('₹ 1,250.50'), 1250.5);
    expect(ExcelProductService.parsePriceValue('INR 400'), 400.0);
    expect(ExcelProductService.parsePriceValue('rs199'), 199.0);
    expect(ExcelProductService.parsePriceValue('abc'), 0.0);
  });

  test('Customer.formatWhatsAppPhone normalizes Indian & international numbers', () {
    expect(Customer.formatWhatsAppPhone('09876543210'), '919876543210');
    expect(Customer.formatWhatsAppPhone('+91 98765-43210'), '919876543210');
    expect(Customer.formatWhatsAppPhone('9876543210'), '919876543210');
    expect(Customer.formatWhatsAppPhone('00919876543210'), '919876543210');
    expect(Customer.formatWhatsAppPhone('123'), '');
  });

  test('AppLocalizations.reverseCatalogSearchTerms and ProductRepository match Telugu search', () async {
    final terms = AppLocalizations.reverseCatalogSearchTerms('పెయింట్స్');
    expect(terms, contains('paints'));

    await productRepo.upsertProduct(
      const Product(
        name: 'Royal Emulsion',
        category: 'Paints',
        isActive: true,
        configuration: ProductConfiguration(
          steps: <ProductStep>[],
          defaultUnit: 'Litre',
          basePrice: 350.0,
        ),
      ),
    );

    final matches = await productRepo.searchProducts('పెయింట్స్');
    expect(matches.map((p) => p.name), contains('Royal Emulsion'));
  });

  test('DraftOrderService reports saved non-empty customer drafts and counts', () async {
    final svc = DraftOrderService();
    final c1 = Customer(id: 11, name: 'Suresh', createdAt: DateTime.utc(2026, 12, 1));
    final c2 = Customer(id: 12, name: 'Ramesh', createdAt: DateTime.utc(2026, 12, 1));

    await svc.saveDraft(
      DraftOrder(
        customer: c1,
        items: [
          DraftOrderItem(
            itemName: 'Cement Bag',
            options: const <String, String>{},
            quantity: 2,
            unit: 'Bag',
            unitPrice: 400,
          ),
          DraftOrderItem(
            itemName: 'Steel Rod',
            options: const <String, String>{},
            quantity: 5,
            unit: 'Kg',
            unitPrice: 70,
          ),
        ],
      ),
      customerId: 11,
    );
    await svc.saveDraft(DraftOrder(customer: c2, items: const []), customerId: 12);

    final counts = await svc.getDraftItemCountsByCustomer();
    expect(counts[11], 2);
    expect(counts.containsKey(12), isFalse);

    final all = await svc.getAllSavedDrafts();
    expect(all.length, 1);
    expect(all.first.customer.name, 'Suresh');
  });

  test('applyCustomerAdvanceToOrder credits paidAmount without duplicate cash payment row', () async {
    final cust = await customerRepo.createCustomer(
      name: 'Mahesh Hardware',
      phone: '9876543210',
    );
    final orderId = await orderRepo.createOrder(
      DraftOrder(
        customer: cust,
        items: [
          DraftOrderItem(
            itemName: 'Pipe',
            options: const <String, String>{},
            quantity: 2,
            unit: 'Piece',
            unitPrice: 250,
          ),
        ],
      ),
      estimateTotal: 500,
      billBreakdown: BillBreakdown.calculate(subtotal: 500),
    );

    await dbHelper.applyCustomerAdvanceToOrder(
      orderId: orderId,
      advanceAmount: 300,
    );

    final db = await dbHelper.database;
    final orderRows = await db.query('orders', where: 'id = ?', whereArgs: [orderId]);
    expect((orderRows.first['paid_amount'] as num).toDouble(), 300.0);
    expect(orderRows.first['payment_status'], 'partial');
    expect(orderRows.first['payment_mode'], 'Advance');

    final paymentRows = await db.query(
      'customer_payments',
      where: 'customer_id = ?',
      whereArgs: [cust.id],
    );
    expect(paymentRows, isEmpty);
  });

  test('Analytics and OrderRepository exclude khata_debit orders and support phone/status search', () async {
    final cust = await customerRepo.createCustomer(
      name: 'kiran',
      phone: '98765 00112',
    );
    final normalOrderId = await orderRepo.createOrder(
      DraftOrder(
        customer: cust,
        items: [
          DraftOrderItem(
            itemName: 'Brush',
            options: const <String, String>{},
            quantity: 4,
            unit: 'Piece',
            unitPrice: 50,
          ),
        ],
      ),
      estimateTotal: 200,
      billBreakdown: BillBreakdown.calculate(subtotal: 200),
    );

    final db = await dbHelper.database;
    await db.insert('orders', {
      'customer_id': cust.id,
      'customer_name_snapshot': cust.name,
      'customer_phone': cust.phone,
      'created_at': DateTime.now().toIso8601String(),
      'status': 'COMPLETED',
      'estimate_total': 999.0,
      'paid_amount': 0.0,
      'notes': 'khata_debit legacy adjustment',
      'updated_at': DateTime.now().toIso8601String(),
    });

    final now = DateTime.now();
    final evening = await dbHelper.getEveningClosingReport(now);
    expect((evening['totalSales'] as num).toDouble(), 200.0);
    expect(evening['totalOrders'], 1);

    final monthStats = await orderRepo.getMonthOrderStats(now.year, now.month);
    expect(monthStats.count, 1);
    expect(monthStats.total, 200.0);

    final byPhone = await orderRepo.searchOrderSummaries(
      '9876500112',
      statusesLower: const <String>['pending', 'partially completed'],
    );
    expect(byPhone.map((o) => o.orderId), contains(normalOrderId));
    expect(byPhone.length, 1);
  });
}
