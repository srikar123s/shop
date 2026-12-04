import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shop/database/database_helper.dart';
import 'package:shop/l10n/app_localizations.dart';
import 'package:shop/models/customer.dart';
import 'package:shop/models/customer_rate_history.dart';
import 'package:shop/models/order.dart';
import 'package:shop/models/product.dart';
import 'package:shop/repositories/customer_repository.dart';
import 'package:shop/repositories/order_repository.dart';
import 'package:shop/repositories/product_repository.dart';
import 'package:shop/screens/bulk_product_options_screen.dart';
import 'package:shop/screens/order_preview_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeProductRepository extends ProductRepository {
  _FakeProductRepository(this._products) : super(DatabaseHelper.instance);

  final List<Product> _products;

  @override
  Future<List<Product>> getAllProducts({
    bool includeInactive = true,
    int? limit,
    int? offset,
  }) async =>
      _products;
}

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
    tempDir = await Directory.systemTemp.createTemp('shop_rate_hist_test_');
    testCounter++;
    await DatabaseHelper.instance.close();
    DatabaseHelper.testDbPathOverride =
        p.join(tempDir.path, 'test_rates_$testCounter.db');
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

  test(
      'Resolves latest completed rates per product & variant across multiple bills while ignoring open, zero-given, and deleted orders',
      () async {
    final cust = await customerRepo.createCustomer(
      name: 'Ravi Traders',
      phone: '9876543210',
    );
    final otherCust = await customerRepo.createCustomer(
      name: 'Other Customer',
      phone: '9111111111',
    );
    final custId = cust.id!;

    Future<int> createProd(String name, double price) {
      return productRepo.upsertProduct(
        Product(
          name: name,
          category: 'Hardware',
          isActive: true,
          configuration: ProductConfiguration(
            steps: const [],
            defaultUnit: 'Piece',
            unitOptions: const ['Piece', 'Box'],
            basePrice: price,
          ),
        ),
      );
    }

    final p1 = await createProd('Prod 1', 500);
    final p2 = await createProd('Prod 2', 300);
    final p3 = await createProd('Prod 3', 200);
    final p4 = await createProd('Prod 4', 400);
    final p5 = await createProd('Prod 5', 600);

    // Bill 1 (Older completed bill): has Prod 1 (@480), Prod 3 (@175), Prod 4 (@360), Prod 5 Variant A (@520)
    final bill1Id = await orderRepo.createOrder(
      DraftOrder(
        customer: cust,
        items: [
          DraftOrderItem(
            productId: p1,
            itemName: 'Prod 1',
            options: const {},
            quantity: 5,
            unit: 'Piece',
            unitPrice: 480,
          ),
          DraftOrderItem(
            productId: p3,
            itemName: 'Prod 3',
            options: const {},
            quantity: 2,
            unit: 'Piece',
            unitPrice: 175,
          ),
          DraftOrderItem(
            productId: p4,
            itemName: 'Prod 4',
            options: const {},
            quantity: 4,
            unit: 'Piece',
            unitPrice: 360,
          ),
          DraftOrderItem(
            productId: p5,
            itemName: 'Prod 5',
            options: const {'size': '4 inch'},
            quantity: 3,
            unit: 'Piece',
            unitPrice: 520,
          ),
        ],
      ),
    );
    await orderRepo.closeOrderWithAllGiven(bill1Id);

    // Bill 2 (Latest completed bill): has Prod 1 (@460), Prod 2 (@270), Prod 5 Variant B (@580)
    // Also includes Prod 3 with 0 quantity_given to verify zero-delivered lines don't overwrite Bill 1!
    final bill2Id = await orderRepo.createOrder(
      DraftOrder(
        customer: cust,
        items: [
          DraftOrderItem(
            productId: p1,
            itemName: 'Prod 1',
            options: const {},
            quantity: 5,
            unit: 'Piece',
            unitPrice: 460,
          ),
          DraftOrderItem(
            productId: p2,
            itemName: 'Prod 2',
            options: const {},
            quantity: 3,
            unit: 'Piece',
            unitPrice: 270,
          ),
          DraftOrderItem(
            productId: p5,
            itemName: 'Prod 5',
            options: const {'size': '7 inch'},
            quantity: 2,
            unit: 'Piece',
            unitPrice: 580,
          ),
        ],
      ),
    );
    await orderRepo.closeOrderWithAllGiven(bill2Id);

    // Insert an undelivered (quantity_given = 0) item on Bill 2 to ensure it is skipped
    final db = await dbHelper.database;
    await db.insert('order_items', {
      'order_id': bill2Id,
      'product_id': p3,
      'item_name': 'Prod 3',
      'quantity_ordered': 2,
      'quantity_given': 0,
      'unit': 'Piece',
      'unit_price': 199,
      'status': 'NOT GIVEN',
      'is_other_item': 0,
      'procurement_status': 'notRequired',
      'product_snapshot': '{"unitPrice": 199}',
    });

    // Ensure distinct timestamps so SQL ordering is deterministic even in ms execution
    await db.update('orders', {'created_at': '2026-11-10T10:00:00.000'},
        where: 'id = ?', whereArgs: [bill1Id]);
    await db.update('orders', {'created_at': '2026-11-20T10:00:00.000'},
        where: 'id = ?', whereArgs: [bill2Id]);

    // Bill 3 (Pending / unclosed order): must be IGNORED
    final pendingOrderId = await orderRepo.createOrder(
      DraftOrder(
        customer: cust,
        items: [
          DraftOrderItem(
            productId: p1,
            itemName: 'Prod 1',
            options: const {},
            quantity: 1,
            unit: 'Piece',
            unitPrice: 999,
          ),
        ],
      ),
    );
    await db.update('orders', {'created_at': '2026-11-25T10:00:00.000'},
        where: 'id = ?', whereArgs: [pendingOrderId]);

    // Bill 4 (Soft-deleted completed order): must be IGNORED
    final deletedOrderId = await orderRepo.createOrder(
      DraftOrder(
        customer: cust,
        items: [
          DraftOrderItem(
            productId: p2,
            itemName: 'Prod 2',
            options: const {},
            quantity: 1,
            unit: 'Piece',
            unitPrice: 888,
          ),
        ],
      ),
    );
    await orderRepo.closeOrderWithAllGiven(deletedOrderId);
    await db.update(
      'orders',
      {
        'created_at': '2026-11-26T10:00:00.000',
        'deleted_at': '2026-11-26T11:00:00.000',
      },
      where: 'id = ?',
      whereArgs: [deletedOrderId],
    );

    // Other customer's completed bill: must NOT mix with cust
    final otherBillId = await orderRepo.createOrder(
      DraftOrder(
        customer: otherCust,
        items: [
          DraftOrderItem(
            productId: p5,
            itemName: 'Prod 5',
            options: const {'size': '10 inch'},
            quantity: 1,
            unit: 'Piece',
            unitPrice: 777,
          ),
        ],
      ),
    );
    await orderRepo.closeOrderWithAllGiven(otherBillId);

    final history = await orderRepo.getCustomerLastCompletedRates(
      custId,
      customerName: cust.name,
      customerPhone: cust.phone,
    );

    // Prod 1 appeared in both Bill 1 (480) & Bill 2 (460) -> latest completed Bill 2 wins
    expect(
      history.findRate(productId: p1, itemName: 'Prod 1', unit: 'Piece')?.unitPrice,
      460.0,
    );
    // Prod 2 from Bill 2
    expect(
      history.findRate(productId: p2, itemName: 'Prod 2', unit: 'Piece')?.unitPrice,
      270.0,
    );
    // Prod 3 & Prod 4 were NOT delivered in Bill 2 -> found cleanly in Bill 1
    expect(
      history.findRate(productId: p3, itemName: 'Prod 3', unit: 'Piece')?.unitPrice,
      175.0,
    );
    expect(
      history.findRate(productId: p4, itemName: 'Prod 4', unit: 'Piece')?.unitPrice,
      360.0,
    );
    // Prod 5 variants split across Bill 1 & Bill 2
    expect(
      history
          .findRate(
            productId: p5,
            itemName: 'Prod 5',
            unit: 'Piece',
            options: const {'size': '4 inch'},
          )
          ?.unitPrice,
      520.0,
    );
    expect(
      history
          .findRate(
            productId: p5,
            itemName: 'Prod 5',
            unit: 'Piece',
            options: const {'size': '7 inch'},
          )
          ?.unitPrice,
      580.0,
    );
    // Unseen variant for this customer (bought only by otherCust) -> null
    expect(
      history.findRate(
        productId: p5,
        itemName: 'Prod 5',
        unit: 'Piece',
        options: const {'size': '10 inch'},
      ),
      isNull,
    );
    // Different unit (Box vs Piece) -> null
    expect(
      history.findRate(productId: p1, itemName: 'Prod 1', unit: 'Box'),
      isNull,
    );
  });

  testWidgets(
      'BulkProductOptionsScreen auto-fills Last Rate, shows Max + Use Max button, and toggles back via Use Last',
      (WidgetTester tester) async {
    final product = Product(
      id: 10,
      name: 'PVC Pipe',
      category: 'Plumbing',
      isActive: true,
      configuration: const ProductConfiguration(
        steps: [
          ProductStep(
            key: 'size',
            label: 'Size',
            type: 'select',
            values: ['4 inch', '7 inch'],
          ),
        ],
        defaultUnit: 'Piece',
        unitOptions: ['Piece'],
        variantPrices: {
          '4 inch': 500.0,
          '7 inch': 700.0,
        },
      ),
    );

    final history = CustomerRateHistory.fromEntriesNewestFirst([
      CustomerRateEntry(
        productId: 10,
        itemName: 'PVC Pipe',
        unit: 'Piece',
        options: const {'size': '4 inch'},
        rate: CustomerLastRate(
          unitPrice: 460.0,
          orderDate: DateTime(2026, 11, 20),
          unit: 'Piece',
        ),
      ),
    ]);

    List<DraftOrderItem>? returnedItems;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                returnedItems = await Navigator.push<List<DraftOrderItem>>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => BulkProductOptionsScreen(
                      product: product,
                      customerRateHistory: history,
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Auto-filled 4 inch to ₹460.00, while 7 inch stays at Catalog Max ₹700.00
    expect(find.text('₹460.00 / Piece'), findsOneWidget);
    expect(find.text('₹700.00 / Piece'), findsOneWidget);
    expect(find.text('Last Rate'), findsOneWidget);
    expect(find.text('Max: ₹500'), findsOneWidget);
    expect(find.text('Use Max'), findsOneWidget);

    // Tap Use Max -> reverts 4 inch to ₹500.00 and offers Use Last
    await tester.tap(find.text('Use Max'));
    await tester.pumpAndSettle();
    expect(find.text('₹500.00 / Piece'), findsOneWidget);
    expect(find.text('Last: ₹460'), findsOneWidget);
    expect(find.text('Use Last'), findsOneWidget);

    // Tap Use Last -> switches 4 inch back to ₹460.00
    await tester.tap(find.text('Use Last'));
    await tester.pumpAndSettle();
    expect(find.text('₹460.00 / Piece'), findsOneWidget);

    // Add 10 qty on 4 inch and confirm emitted DraftOrderItem carries ₹460
    await tester.tap(find.widgetWithText(InkWell, '+10').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ADD ITEM (1)'));
    await tester.pumpAndSettle();

    expect(returnedItems, isNotNull);
    expect(returnedItems!.length, 1);
    expect(returnedItems!.first.unitPrice, 460.0);
  });

  testWidgets(
      'OrderPreviewScreen shows Max + Use Max chip and updates item & estimate totals on tap',
      (WidgetTester tester) async {
    const product = Product(
      id: 42,
      name: 'Premier Paint',
      category: 'Paints',
      isActive: true,
      configuration: ProductConfiguration(
        steps: [],
        defaultUnit: 'Box',
        unitOptions: ['Box'],
        basePrice: 500.0,
      ),
    );
    final fakeProductRepo = _FakeProductRepository(const [product]);
    final customer = Customer(
      name: 'Anand Paints',
      createdAt: DateTime(2026, 11, 1),
    );

    final history = CustomerRateHistory.fromEntriesNewestFirst([
      CustomerRateEntry(
        productId: 42,
        itemName: 'Premier Paint',
        unit: 'Box',
        options: const {},
        rate: CustomerLastRate(
          unitPrice: 460.0,
          orderDate: DateTime(2026, 11, 20),
          unit: 'Box',
        ),
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: OrderPreviewScreen(
          draftOrder: DraftOrder(
            customer: customer,
            items: [
              DraftOrderItem(
                productId: 42,
                itemName: 'Premier Paint',
                options: const {},
                quantity: 2,
                unit: 'Box',
                unitPrice: 460.0,
              ),
            ],
          ),
          orderRepository: orderRepo,
          customerRateHistory: history,
          productRepository: fakeProductRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Max: ₹500'), findsOneWidget);
    expect(find.text('Use Max'), findsOneWidget);
    expect(find.text('₹ 920.00'), findsWidgets);

    await tester.tap(find.text('Use Max'));
    await tester.pumpAndSettle();

    expect(find.text('₹ 1000.00'), findsWidgets);
    expect(find.text('Use Last'), findsOneWidget);
  });

  testWidgets(
      'BulkProductOptionsScreen highlights raised Max rate after last bill and supports inline custom rate editing',
      (WidgetTester tester) async {
    final product = Product(
      id: 11,
      name: 'Primer Bucket',
      category: 'Paints',
      isActive: true,
      priceUpdatedAt: DateTime(2026, 11, 25), // Raised AFTER customer's last bill
      configuration: const ProductConfiguration(
        steps: [
          ProductStep(
            key: 'size',
            label: 'Size',
            type: 'select',
            values: ['10L'],
          ),
        ],
        defaultUnit: 'Piece',
        unitOptions: ['Piece'],
        variantPrices: {
          '10L': 580.0,
        },
      ),
    );

    final history = CustomerRateHistory.fromEntriesNewestFirst([
      CustomerRateEntry(
        productId: 11,
        itemName: 'Primer Bucket',
        unit: 'Piece',
        options: const {'size': '10L'},
        rate: CustomerLastRate(
          unitPrice: 460.0,
          orderDate: DateTime(2026, 11, 20),
          unit: 'Piece',
        ),
      ),
    ]);

    List<DraftOrderItem>? returnedItems;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                returnedItems = await Navigator.push<List<DraftOrderItem>>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => BulkProductOptionsScreen(
                      product: product,
                      customerRateHistory: history,
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Auto-fills ₹460.00, while highlighting Max raised ↑ ₹580
    expect(find.text('₹460.00 / Piece'), findsOneWidget);
    expect(find.text('Max raised ↑ ₹580'), findsOneWidget);
    expect(find.byIcon(Icons.trending_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

    // Tap rate row to open inline custom rate dialog and set middle price ₹520
    await tester.tap(find.text('₹460.00 / Piece'));
    await tester.pumpAndSettle();

    expect(find.text('Custom Rate per Piece (₹)'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '520');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    // Row updates to ₹520.00 and offers quick switches back to either ₹460 or ₹580
    expect(find.text('₹520.00 / Piece'), findsOneWidget);
    expect(find.text('Last: ₹460'), findsOneWidget);
    expect(find.text('Max raised ↑ ₹580'), findsOneWidget);

    await tester.tap(find.widgetWithText(InkWell, '+10').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ADD ITEM (1)'));
    await tester.pumpAndSettle();

    expect(returnedItems, isNotNull);
    expect(returnedItems!.single.unitPrice, 520.0);
  });

  testWidgets(
      'OrderPreviewScreen auto-fills unpriced items from Last Rate and opens showCustomItemRateDialog on edit tap',
      (WidgetTester tester) async {
    final product = Product(
      id: 43,
      name: 'Wall Putty 20kg',
      category: 'Paints',
      isActive: true,
      priceUpdatedAt: DateTime(2026, 11, 28),
      configuration: const ProductConfiguration(
        steps: [],
        defaultUnit: 'Bag',
        unitOptions: ['Bag'],
        basePrice: 500.0,
      ),
    );
    final fakeProductRepo = _FakeProductRepository([product]);
    final customer = Customer(
      name: 'Raju Painters',
      createdAt: DateTime(2026, 11, 1),
    );
    final history = CustomerRateHistory.fromEntriesNewestFirst([
      CustomerRateEntry(
        productId: 43,
        itemName: 'Wall Putty 20kg',
        unit: 'Bag',
        options: const {},
        rate: CustomerLastRate(
          unitPrice: 460.0,
          orderDate: DateTime(2026, 11, 20),
          unit: 'Bag',
        ),
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: OrderPreviewScreen(
          draftOrder: DraftOrder(
            customer: customer,
            items: [
              DraftOrderItem(
                productId: 43,
                itemName: 'Wall Putty 20kg',
                options: const {},
                quantity: 2,
                unit: 'Bag',
                unitPrice: null,
              ),
            ],
          ),
          orderRepository: orderRepo,
          customerRateHistory: history,
          productRepository: fakeProductRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Auto-filled with ₹460 -> 2 x 460 = ₹ 920.00 and shows Last Rate + Max raised ↑ ₹500
    expect(find.text('₹ 920.00'), findsWidgets);
    expect(find.textContaining('Last Rate'), findsOneWidget);
    expect(find.text('Max raised ↑ ₹500'), findsOneWidget);

    // Tap edit icon to open showCustomItemRateDialog with Last & Max quick-tap chips
    await tester.tap(find.byTooltip('Compare & Edit Rate (Last / Max)'));
    await tester.pumpAndSettle();

    expect(find.text('Custom Rate per Bag (₹)'), findsOneWidget);
    expect(find.text('Last: ₹460'), findsOneWidget);
    expect(find.text('Max: ₹500'), findsOneWidget);

    await tester.tap(find.text('Max: ₹500'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(find.text('₹ 1000.00'), findsWidgets);
    expect(find.text('Last: ₹460'), findsOneWidget);
  });
}
