import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoodie_shop/core/app_theme.dart';
import 'package:hoodie_shop/core/formatters.dart';
import 'package:hoodie_shop/core/hoodie_colors.dart';
import 'package:hoodie_shop/core/image_storage.dart';
import 'package:hoodie_shop/data/backup_service.dart';
import 'package:hoodie_shop/data/database_helper.dart';
import 'package:hoodie_shop/data/export_service.dart';
import 'package:hoodie_shop/data/firebase_sync_service.dart';
import 'package:hoodie_shop/data/imgbb_service.dart';
import 'package:hoodie_shop/data/inventory_repository.dart';
import 'package:hoodie_shop/data/order_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:hoodie_shop/models/app_settings.dart';
import 'package:hoodie_shop/models/enums.dart';
import 'package:hoodie_shop/models/order.dart';
import 'package:hoodie_shop/models/order_item.dart';
import 'package:hoodie_shop/models/payment.dart';
import 'package:hoodie_shop/models/product.dart';
import 'package:hoodie_shop/providers/dashboard_provider.dart';
import 'package:hoodie_shop/providers/database_provider.dart';
import 'package:hoodie_shop/providers/inventory_provider.dart';
import 'package:hoodie_shop/providers/orders_provider.dart';
import 'package:hoodie_shop/providers/sync_provider.dart';
import 'package:hoodie_shop/screens/inventory_screen.dart';
import 'package:hoodie_shop/screens/main_shell.dart';
import 'package:hoodie_shop/screens/order_form_screen.dart';
import 'package:hoodie_shop/screens/orders_screen.dart';
import 'package:hoodie_shop/widgets/app_image.dart';
import 'package:hoodie_shop/widgets/sync_status_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late DatabaseHelper dbHelper;
  late InventoryRepository inventoryRepo;
  late OrderRepository orderRepo;
  late BackupService backupService;

  setUp(() async {
    dbHelper = DatabaseHelper.forTesting();
    await dbHelper.database;
    inventoryRepo = InventoryRepository(dbHelper);
    orderRepo = OrderRepository(dbHelper);
    backupService = BackupService(dbHelper);
  });

  Future<void> seedTestData(DatabaseHelper helper) async {
    final inv = InventoryRepository(helper);
    final ord = OrderRepository(helper);
    final now = DateTime.now();
    final p1 = await inv.addProduct(Product(
      name: 'هودي قطن ثقيل أوفرسايز',
      color: 'أسود',
      costPrice: 65,
      sellingPrice: 130,
      qtyS: 4,
      qtyM: 8,
      qtyL: 2,
      qtyXL: 0,
      qtyXXL: 5,
      qtyXXXL: 2,
      createdAt: now,
      updatedAt: now,
    ));
    await inv.addProduct(Product(
      name: 'هودي قطن ثقيل أوفرسايز',
      color: 'بيج',
      costPrice: 65,
      sellingPrice: 130,
      qtyS: 6,
      qtyM: 3,
      qtyL: 7,
      qtyXL: 4,
      qtyXXL: 0,
      qtyXXXL: 0,
      createdAt: now,
      updatedAt: now,
    ));
    await ord.createOrder(
      customerName: 'أحمد خالد',
      customerPhone: '0599123456',
      customerAddress: 'غزة - الرمال',
      orderDate: now.subtract(const Duration(days: 5)),
      expectedDeliveryDate: now.subtract(const Duration(days: 1)),
      initialDeposit: 100,
      items: [
        OrderItem(
          orderId: 0,
          productId: p1,
          productName: 'هودي قطن ثقيل أوفرسايز',
          productColor: 'أسود',
          size: HoodieSize.l,
          quantity: 1,
          unitPrice: 130,
          unitCost: 65,
        ),
      ],
    );
  }

  tearDown(() async {
    await dbHelper.close();
  });

  Future<int> insertSampleProduct({
    String name = 'هودي قطن',
    String color = 'أسود',
    int qtyM = 10,
    int qtyL = 5,
  }) {
    final now = DateTime.now();
    return inventoryRepo.addProduct(
      Product(
        name: name,
        color: color,
        costPrice: 60,
        sellingPrice: 120,
        qtyS: 4,
        qtyM: qtyM,
        qtyL: qtyL,
        qtyXL: 2,
        qtyXXL: 0,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  test('خصم المخزون تلقائياً عند إنشاء طلب واسترجاعه عند الإلغاء', () async {
    final productId = await insertSampleProduct(qtyM: 10);

    final orderId = await orderRepo.createOrder(
      customerName: 'محمد علي',
      customerPhone: '0599000111',
      orderDate: DateTime(2026, 11, 1),
      expectedDeliveryDate: DateTime(2026, 11, 5),
      initialDeposit: 50,
      items: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 3,
          unitPrice: 120,
          unitCost: 60,
        ),
      ],
    );

    final afterCreate = await inventoryRepo.getProductById(productId);
    expect(afterCreate!.qtyM, 7);

    // إلغاء الطلب يجب أن يرجع الكمية كاملة إلى 10
    await orderRepo.cancelOrder(orderId, reason: 'تراجع الزبون');

    final afterCancel = await inventoryRepo.getProductById(productId);
    expect(afterCancel!.qtyM, 10);

    final details = await orderRepo.getOrderDetails(orderId);
    expect(details!.order.status, OrderStatus.cancelled);

    // التأكد من استبعاد الطلب الملغي من الإجمالي النشط وإجمالي المبيعات
    final stats = await orderRepo.getDashboardStats(3);
    expect(stats.activeOrdersCount, 0);
    expect(stats.allNonCancelledTotal, 0);
  });

  test('إعادة احتساب المخزون عند تعديل الطلب (تغيير المقاس والكمية)', () async {
    final productId = await insertSampleProduct(qtyM: 10, qtyL: 5);

    final orderId = await orderRepo.createOrder(
      customerName: 'سالم',
      customerPhone: '0599111222',
      orderDate: DateTime(2026, 11, 1),
      expectedDeliveryDate: DateTime(2026, 11, 6),
      items: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 4,
          unitPrice: 120,
        ),
      ],
    );

    expect((await inventoryRepo.getProductById(productId))!.qtyM, 6);
    expect((await inventoryRepo.getProductById(productId))!.qtyL, 5);

    // تعديل الطلب: تغيير من 4 مقاس M إلى 2 مقاس M و 3 مقاس L
    await orderRepo.updateOrder(
      orderId: orderId,
      customerName: 'سالم',
      customerPhone: '0599111222',
      orderDate: DateTime(2026, 11, 1),
      expectedDeliveryDate: DateTime(2026, 11, 6),
      notes: 'تعديل المقاسات',
      newItems: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 2,
          unitPrice: 120,
        ),
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.l,
          quantity: 3,
          unitPrice: 120,
        ),
      ],
    );

    final updatedProduct = await inventoryRepo.getProductById(productId);
    expect(updatedProduct!.qtyM, 8); // تم إرجاع 2 من أصل 4
    expect(updatedProduct.qtyL, 2); // تم خصم 3 من أصل 5

    final details = await orderRepo.getOrderDetails(orderId);
    expect(details!.order.totalPrice, 600);
  });

  test('إضافة قطع ومبلغ إضافي وتسجيل دفعات متعددة وتأجيل الطلب', () async {
    final productId = await insertSampleProduct(qtyM: 10, qtyL: 5);

    final orderId = await orderRepo.createOrder(
      customerName: 'دانا',
      customerPhone: '0598111333',
      orderDate: DateTime(2026, 11, 2),
      expectedDeliveryDate: DateTime(2026, 11, 7),
      initialDeposit: 40,
      items: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 1,
          unitPrice: 120,
        ),
      ],
    );

    // إضافة قطعة جديدة للطلب
    await orderRepo.addItemsToOrder(
      orderId: orderId,
      newItems: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.l,
          quantity: 2,
          unitPrice: 120,
        ),
      ],
    );

    final prodAfterAdd = await inventoryRepo.getProductById(productId);
    expect(prodAfterAdd!.qtyM, 9);
    expect(prodAfterAdd.qtyL, 3);

    // زيادة سعر الطلب بمبلغ إضافي
    await orderRepo.addExtraCharge(
      orderId: orderId,
      amount: 30,
      reason: 'تطريز إضافي وتغليف',
    );

    // تسجيل دفعة ثانية
    await orderRepo.recordPayment(
      orderId: orderId,
      amount: 100,
      paymentDate: DateTime(2026, 11, 3),
      note: 'دفعة ثانية',
    );

    // تأجيل الطلب
    await orderRepo.postponeOrder(
      orderId: orderId,
      newDeliveryDate: DateTime(2026, 11, 12),
      reason: 'طلب الزبون التأجيل',
    );

    final details = await orderRepo.getOrderDetails(orderId);
    expect(details!.order.totalPrice, 390); // 120 + 240 + 30
    expect(details.order.paidAmount, 140); // 40 + 100
    expect(details.order.remainingBalance, 250);
    expect(details.order.status, OrderStatus.postponed);
    expect(details.extras.length, 1);
    expect(details.payments.length, 2);
    expect(details.postponements.length, 1);
  });

  test('حذف الطلب يرجع المخزون إذا لم يُسلم ولا يرجعه إذا تم التسليم', () async {
    final productId = await insertSampleProduct(qtyM: 10);

    // طلب نشط يُحذف -> يرجع المخزون
    final activeOrderId = await orderRepo.createOrder(
      customerName: 'طلب نشط',
      customerPhone: '0591',
      orderDate: DateTime(2026, 11, 1),
      expectedDeliveryDate: DateTime(2026, 11, 4),
      items: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 3,
          unitPrice: 120,
        ),
      ],
    );
    expect((await inventoryRepo.getProductById(productId))!.qtyM, 7);

    await orderRepo.deleteOrder(activeOrderId);
    expect((await inventoryRepo.getProductById(productId))!.qtyM, 10);

    // طلب مسلم يُحذف -> لا يرجع المخزون
    final deliveredOrderId = await orderRepo.createOrder(
      customerName: 'طلب مسلم',
      customerPhone: '0592',
      orderDate: DateTime(2026, 11, 1),
      expectedDeliveryDate: DateTime(2026, 11, 4),
      items: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 2,
          unitPrice: 120,
        ),
      ],
    );
    await orderRepo.changeStatus(deliveredOrderId, OrderStatus.delivered);
    expect((await inventoryRepo.getProductById(productId))!.qtyM, 8);

    await orderRepo.deleteOrder(deliveredOrderId);
    expect((await inventoryRepo.getProductById(productId))!.qtyM, 8);
  });

  test('منع حذف منتج مرتبط بطلب نشط وفحص نقص المخزون والنسخ الاحتياطي', () async {
    final productId = await insertSampleProduct(qtyM: 2);

    // فحص توفر كمية أكبر من المتاح
    final shortages = await orderRepo.checkStockAvailability([
      OrderItem(
        productId: productId,
        productName: 'هودي قطن',
        productColor: 'أسود',
        size: HoodieSize.m,
        quantity: 5,
        unitPrice: 120,
      ),
    ]);
    expect(shortages.length, 1);
    expect(shortages.first.availableQty, 2);
    expect(shortages.first.requestedQty, 5);

    // إنشاء طلب نشط ثم محاولة حذف المنتج
    final orderId = await orderRepo.createOrder(
      customerName: 'رامي',
      customerPhone: '0593',
      orderDate: DateTime(2026, 11, 1),
      expectedDeliveryDate: DateTime(2026, 11, 4),
      items: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 1,
          unitPrice: 120,
        ),
      ],
    );

    expect(
      () => inventoryRepo.deleteProduct(productId),
      throwsA(isA<ActiveOrdersLinkedException>()),
    );

    // تصدير واستعادة النسخة الاحتياطية JSON
    final backupJson = await backupService.buildBackupJson(
      const AppSettings(
        lowStockThreshold: 5,
        currencySymbol: '\$',
        isDarkMode: true,
      ),
    );
    await orderRepo.cancelOrder(orderId);
    await inventoryRepo.deleteProduct(productId);
    expect((await inventoryRepo.getAllProducts()).length, 0);

    final restoredSettings =
        await backupService.restoreFromBackupJson(backupJson);
    expect(restoredSettings!.currencySymbol, '\$');
    expect(restoredSettings.lowStockThreshold, 5);
    expect((await inventoryRepo.getAllProducts()).length, 1);
    expect((await orderRepo.getAllOrders()).length, 1);
  });

  test('تصدير تقرير الطلبات PDF و CSV محلياً باستخدام خط Cairo المدمج', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final tempDir = await Directory.systemTemp.createTemp('hoodie_export_test');

    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return tempDir.path;
      }
      return tempDir.path;
    });

    await seedTestData(dbHelper);
    final orders = await orderRepo.getAllOrders();
    expect(orders.isNotEmpty, isTrue);

    final exportService = ExportService();
    final pdfFile = await exportService.exportOrdersPdf(
      orders: orders,
      currencySymbol: '₪',
    );
    final csvFile = await exportService.exportOrdersCsv(
      orders: orders,
      currencySymbol: '₪',
    );

    expect(await pdfFile.exists(), isTrue);
    expect(await pdfFile.length(), greaterThan(1000));
    expect(await csvFile.exists(), isTrue);
    expect((await csvFile.readAsString()).contains('أحمد خالد'), isTrue);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await tempDir.delete(recursive: true);
  });

  test('فتح قاعدة البيانات بشكل متزامن من عدة مزودات تكون فارغة بدون أي بيانات وهمية', () async {
    final freshHelper = DatabaseHelper.forTesting();
    final dbs = await Future.wait([
      freshHelper.database,
      freshHelper.database,
      freshHelper.database,
    ]);
    expect(dbs[0], same(dbs[1]));
    expect(dbs[1], same(dbs[2]));

    final invRepo = InventoryRepository(freshHelper);
    final ordRepo = OrderRepository(freshHelper);
    expect(await invRepo.getAllProducts(), isEmpty);
    expect(await ordRepo.getAllOrders(), isEmpty);
    expect(await invRepo.getStockMovements(), isEmpty);
    expect(await freshHelper.getPendingSyncCount(), 0);
    await freshHelper.close();
  });

  testWidgets('اختبار شاشات التطبيق الأساسية بالبيانات التجريبية بدون أخطاء تخطيط', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    late List<Product> seededProducts;
    late List<ShopOrder> seededOrders;
    late DashboardStats seededStats;

    await tester.runAsync(() async {
      final seededHelper = DatabaseHelper.forTesting();
      await seededHelper.database;
      await seedTestData(seededHelper);
      final invRepo = InventoryRepository(seededHelper);
      final ordRepo = OrderRepository(seededHelper);
      seededProducts = await invRepo.getAllProducts();
      seededOrders = await ordRepo.getAllOrders();
      seededStats = await ordRepo.getDashboardStats(3);
      await seededHelper.close();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
          productsProvider.overrideWith(() => _FakeProductsNotifier(seededProducts)),
          ordersProvider.overrideWith(() => _FakeOrdersNotifier(seededOrders)),
          dashboardStatsProvider.overrideWith((ref) async => seededStats),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
          home: const MainShell(),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('متجر الهوديز والتطريز'), findsOneWidget);
    expect(find.text('إجمالي الهوديز بالمخزون'), findsOneWidget);

    // الانتقال إلى تبويب المخزون
    await tester.tap(find.text('المخزون'));
    await tester.pumpAndSettle();
    expect(find.text('إدارة المخزون'), findsOneWidget);

    // الانتقال إلى تبويب الطلبات
    await tester.tap(find.text('الطلبات'));
    await tester.pumpAndSettle();
    expect(find.text('إدارة الطلبات'), findsOneWidget);

    // الانتقال إلى تبويب الإعدادات
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    expect(find.text('الإعدادات والنسخ الاحتياطي'), findsOneWidget);
  });

  test('تعديل سعر الطلبية والدفعات المالية والرصيد المتبقي من شاشة التعديل', () async {
    final productId = await insertSampleProduct(qtyM: 10);

    final orderId = await orderRepo.createOrder(
      customerName: 'عماد',
      customerPhone: '0599445566',
      orderDate: DateTime(2026, 12, 1),
      expectedDeliveryDate: DateTime(2026, 12, 5),
      initialDeposit: 50,
      items: [
        OrderItem(
          productId: productId,
          productName: 'هودي قطن',
          productColor: 'أسود',
          size: HoodieSize.m,
          quantity: 2,
          unitPrice: 120,
        ),
      ],
    );

    final before = await orderRepo.getOrderDetails(orderId);
    expect(before!.order.totalPrice, 240);
    expect(before.order.paidAmount, 50);
    expect(before.order.remainingBalance, 190);

    // تعديل السعر إلى 210 وتعديل الدفعات لتصبح 110 (فالمتبقي 100)
    await orderRepo.updateOrder(
      orderId: orderId,
      customerName: 'عماد',
      customerPhone: '0599445566',
      orderDate: DateTime(2026, 12, 1),
      expectedDeliveryDate: DateTime(2026, 12, 5),
      newItems: before.items,
      notes: 'خصم خاص',
      customTotalPrice: 210,
      updatedPayments: [
        Payment(
          orderId: orderId,
          amount: 50,
          paymentDate: DateTime(2026, 12, 1),
          note: 'عربون',
        ),
        Payment(
          orderId: orderId,
          amount: 60,
          paymentDate: DateTime(2026, 12, 2),
          note: 'دفعة معدلة',
        ),
      ],
    );

    final after = await orderRepo.getOrderDetails(orderId);
    expect(after!.order.totalPrice, 210);
    expect(after.order.paidAmount, 110);
    expect(after.order.remainingBalance, 100);
    expect(after.payments.length, 2);
  });

  testWidgets('اختبار الضغط المطول لنقل الطلب لمنتهي وظهور تعديل السعر والدفعات في نموذج التعديل', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    late List<Product> seededProducts;
    late List<ShopOrder> seededOrders;
    late OrderDetails firstOrderDetails;

    await tester.runAsync(() async {
      final seededHelper = DatabaseHelper.forTesting();
      await seededHelper.database;
      await seedTestData(seededHelper);
      final invRepo = InventoryRepository(seededHelper);
      final ordRepo = OrderRepository(seededHelper);
      seededProducts = await invRepo.getAllProducts();
      seededOrders = await ordRepo.getAllOrders();
      final activeOrder = seededOrders.firstWhere((o) => o.status.isActive);
      firstOrderDetails = (await ordRepo.getOrderDetails(activeOrder.id!))!;
      await seededHelper.close();
    });

    final fakeOrdersNotifier = _FakeOrdersNotifier(seededOrders);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
          productsProvider.overrideWith(() => _FakeProductsNotifier(seededProducts)),
          ordersProvider.overrideWith(() => fakeOrdersNotifier),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
          home: const OrdersScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // الضغط المطول على أول طلب نشط
    final activeOrder = seededOrders.firstWhere((o) => o.status.isActive);
    await tester.longPress(find.textContaining(activeOrder.customerName).first);
    await tester.pumpAndSettle();

    expect(find.text('نقل الطلب إلى طلب منتهي'), findsOneWidget);
    await tester.tap(find.text('نقل إلى منتهي'));
    await tester.pumpAndSettle();

    expect(fakeOrdersNotifier.lastChangedId, activeOrder.id);
    expect(fakeOrdersNotifier.lastChangedStatus, OrderStatus.delivered);

    // اختبار فتح شاشة تعديل الطلب والتحقق من حقول السعر والدفعات والمتبقي
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('edit_form_scope'),
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
          productsProvider.overrideWith(() => _FakeProductsNotifier(seededProducts)),
          ordersProvider.overrideWith(() => fakeOrdersNotifier),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
          home: OrderFormScreen(existingDetails: firstOrderDetails),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('تعديل السعر والدفعات المالية'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('تعديل السعر والدفعات المالية'), findsOneWidget);
    expect(find.textContaining('سعر الطلبية الإجمالي'), findsOneWidget);
    expect(find.textContaining('كم ضايل على الزبون'), findsOneWidget);
    expect(find.text('إضافة دفعة'), findsOneWidget);
  });

  test('حفظ عنوان الزبون وصورة الهودي المرفقة وإدراج العمليات في طابور المزامنة بدون إنترنت', () async {
    final now = DateTime.now();
    final prodId = await inventoryRepo.addProduct(
      Product(
        name: 'هودي مطرز فاخر',
        color: 'عنابي',
        imagePath: '/tmp/hoodie_burgundy.jpg',
        costPrice: 70,
        sellingPrice: 150,
        qtyM: 5,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final orderId = await orderRepo.createOrder(
      customerName: 'فهد المنصور',
      customerPhone: '0599778899',
      customerAddress: 'غزة - تل الهوا - شارع 8',
      orderDate: now,
      expectedDeliveryDate: now.add(const Duration(days: 3)),
      items: [
        OrderItem(
          productId: prodId,
          productName: 'هودي مطرز فاخر',
          productColor: 'عنابي',
          size: HoodieSize.m,
          quantity: 1,
          unitPrice: 150,
        ),
      ],
    );

    final orders = await orderRepo.getAllOrders();
    expect(orders.length, 1);
    expect(orders.first.customerAddress, 'غزة - تل الهوا - شارع 8');
    // بما أن القطعة لا تملك صورة تصميم خاصة، يعرض صورة الهودي المرتبط تلقائياً
    expect(orders.first.previewImagePath, '/tmp/hoodie_burgundy.jpg');
    expect(orders.first.itemsSummary.contains('هودي مطرز فاخر'), isTrue);

    // تعديل عنوان الزبون وحذف الطلب لاحقاً والتحقق من طابور المزامنة
    await orderRepo.updateOrder(
      orderId: orderId,
      customerName: 'فهد المنصور',
      customerPhone: '0599778899',
      customerAddress: 'خانيونس - القراره',
      orderDate: now,
      expectedDeliveryDate: now.add(const Duration(days: 3)),
      newItems: [
        OrderItem(
          productId: prodId,
          productName: 'هودي مطرز فاخر',
          productColor: 'عنابي',
          size: HoodieSize.m,
          quantity: 1,
          designImagePath: '/tmp/custom_design.jpg',
          unitPrice: 150,
        ),
      ],
      notes: '',
    );

    final afterEdit = await orderRepo.getAllOrders();
    expect(afterEdit.first.customerAddress, 'خانيونس - القراره');
    expect(afterEdit.first.previewImagePath, '/tmp/custom_design.jpg');

    final db = await dbHelper.database;
    final outboxBeforeDelete = await db.query('sync_outbox');
    expect(
      outboxBeforeDelete.any(
        (r) => r['entity_type'] == 'order' && r['action'] == 'upsert',
      ),
      isTrue,
    );

    // حذف الطلب بدون إنترنت يجب أن يحول حالة الطلب في الطابور إلى delete
    await orderRepo.deleteOrder(orderId);
    final orderOutboxAfterDelete = await db.query(
      'sync_outbox',
      where: "entity_type = 'order'",
    );
    expect(orderOutboxAfterDelete.length, 1);
    expect(orderOutboxAfterDelete.first['action'], 'delete');
  });

  testWidgets('عرض عنوان الزبون في شاشة إضافة الطلب وصورة الهودي ومكان التوصيل في شاشة الطلبات', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime.now();
    final sampleOrders = [
      ShopOrder(
        id: 101,
        customerName: 'سامي العلي',
        customerPhone: '0591231234',
        customerAddress: 'رام الله - الماصيون',
        orderDate: now,
        expectedDeliveryDate: now.add(const Duration(days: 2)),
        totalPrice: 140,
        paidAmount: 40,
        status: OrderStatus.newOrder,
        createdAt: now,
        updatedAt: now,
        totalPieces: 1,
        itemsSummary: 'هودي أوفرسايز (أسود - L)',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
          ordersProvider.overrideWith(() => _FakeOrdersNotifier(sampleOrders)),
          productsProvider.overrideWith(() => _FakeProductsNotifier([])),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
          home: const OrdersScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('سامي العلي'), findsOneWidget);
    expect(find.text('رام الله - الماصيون'), findsOneWidget);
    expect(find.byType(AppImage), findsOneWidget);

    // فتح شاشة إضافة طلب جديد والتحقق من حقل عنوان الزبون
    await tester.tap(find.text('طلب جديد'));
    await tester.pumpAndSettle();
    expect(find.text('عنوان الزبون / مكان التوصيل'), findsOneWidget);
  });

  test('ضغط الصورة لتصغير حجمها ورفعها إلى ImgBB واسترجاع رابطها', () async {
    // إنشاء صورة كبيرة 1600x1600 بتدرج لوني يحاكي صورة كاميرا عالية الجودة
    final bigImage = img.Image(width: 1600, height: 1600);
    for (int y = 0; y < 1600; y++) {
      for (int x = 0; x < 1600; x++) {
        bigImage.setPixelRgba(
          x,
          y,
          (x * 255) ~/ 1600,
          (y * 255) ~/ 1600,
          ((x + y) * 127) ~/ 1600,
          255,
        );
      }
    }
    final rawBytes = Uint8List.fromList(img.encodeJpg(bigImage, quality: 95));

    final compressed = await LocalImageStorage.compressImageBytes(rawBytes);
    expect(compressed.length, lessThan(rawBytes.length));
    final decodedCompressed = img.decodeImage(compressed);
    expect(decodedCompressed, isNotNull);
    expect(decodedCompressed!.width, lessThanOrEqualTo(900));

    final tempDir = await Directory.systemTemp.createTemp('imgbb_test');
    final imgFile = File('${tempDir.path}/hoodie.jpg');
    await imgFile.writeAsBytes(rawBytes);

    String? capturedKey;
    String? capturedImageB64;
    final mockClient = MockClient((request) async {
      expect(request.url.toString(), 'https://api.imgbb.com/1/upload');
      capturedKey = request.bodyFields['key'];
      capturedImageB64 = request.bodyFields['image'];
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'url': 'https://i.ibb.co/sample/hoodie.jpg',
            'display_url': 'https://i.ibb.co/sample/hoodie.jpg',
          },
        }),
        200,
      );
    });

    final imgbb = ImgbbService(client: mockClient);
    final uploadedUrl = await imgbb.uploadImageFile(imgFile, name: 'hoodie_test');

    expect(capturedKey, ImgbbService.defaultApiKey);
    expect(capturedImageB64, isNotNull);
    expect(
      base64Decode(capturedImageB64!).length,
      lessThan(rawBytes.length),
    );
    expect(uploadedUrl, 'https://i.ibb.co/sample/hoodie.jpg');

    await tempDir.delete(recursive: true);
  });

  test('تحليل الأرقام العربية والفواصل العشرية في حقول الإدخال بدون أخطاء', () {
    expect(AppFormatters.tryParseInt('١٥'), 15);
    expect(AppFormatters.tryParseInt(' ٠ '), 0);
    expect(AppFormatters.tryParseDouble('١٢٥٫٥'), 125.5);
    expect(AppFormatters.tryParseDouble('٢٠٠،٧٥'), 200.75);
    expect(AppFormatters.tryParseDouble(''), isNull);
    expect(AppFormatters.tryParseInt('abc'), isNull);
  });

  testWidgets('الضغط على زر المزامنة يعيد المحاولة من حالة الخطأ أو الأوفلاين ويُحدّث الواجهة', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    late _FakeSyncStatusNotifier fakeSyncNotifier;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
          syncStatusProvider.overrideWith((ref) {
            fakeSyncNotifier = _FakeSyncStatusNotifier(
              ref,
              initialState: const SyncStatusState(
                phase: SyncPhase.error,
                isFirebaseReady: true,
                isOnline: true,
                pendingCount: 1,
                errorMessage: 'temporary error',
              ),
              afterSyncState: const SyncStatusState(
                phase: SyncPhase.synced,
                isFirebaseReady: true,
                isOnline: true,
                pendingCount: 0,
              ),
            );
            return fakeSyncNotifier;
          }),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
          home: Scaffold(
            appBar: AppBar(actions: const [SyncStatusBadge()]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('خطأ'), findsOneWidget);
    await tester.tap(find.byType(SyncStatusBadge));
    await tester.pumpAndSettle();

    expect(fakeSyncNotifier.syncCalls, 1);
    expect(find.text('متزامن'), findsOneWidget);
    expect(
      find.text('متصل ومتزامن تلقائياً مع Firebase وImgBB'),
      findsOneWidget,
    );
  });

  test('تحويل أسماء ألوان الهوديات العربية والإنجليزية وكود Hex إلى ألوان مرئية', () {
    expect(HoodieColors.resolve('أسود'), const Color(0xFF1A1A1A));
    expect(HoodieColors.resolve('بيج'), const Color(0xFFD6C2A3));
    expect(HoodieColors.resolve('كحلي'), const Color(0xFF1B2A4A));
    expect(HoodieColors.resolve('navy'), const Color(0xFF1B2A4A));
    expect(HoodieColors.resolve('#FF5500'), const Color(0xFFFF5500));
    expect(HoodieColors.resolve('لون غير معروف'), isNull);
  });

  testWidgets('شاشة المخزون تعرض مربع لون الهودي بدلاً من صورة المنتج', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final sampleProducts = [
      Product(
        id: 1,
        name: 'هودي قطن سادة',
        color: 'كحلي',
        costPrice: 50,
        sellingPrice: 120,
        qtyS: 3,
        qtyM: 5,
        qtyL: 2,
        qtyXL: 0,
        qtyXXL: 1,
        createdAt: now,
        updatedAt: now,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseHelperProvider.overrideWithValue(dbHelper),
          productsProvider.overrideWith(() => _FakeProductsNotifier(sampleProducts)),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
          home: const InventoryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HoodieColorSwatch), findsOneWidget);
    expect(find.byType(AppImage), findsNothing);
    expect(find.text('هودي قطن سادة'), findsOneWidget);
    expect(find.textContaining('اللون: كحلي'), findsOneWidget);
  });
}

class _FakeProductsNotifier extends ProductsNotifier {
  final List<Product> _items;
  _FakeProductsNotifier(this._items);
  @override
  Future<List<Product>> build() async => _items;
}

class _FakeOrdersNotifier extends OrdersNotifier {
  final List<ShopOrder> _items;
  int? lastChangedId;
  OrderStatus? lastChangedStatus;

  _FakeOrdersNotifier(this._items);
  @override
  Future<List<ShopOrder>> build() async => _items;

  @override
  Future<void> changeStatus(int orderId, OrderStatus newStatus) async {
    lastChangedId = orderId;
    lastChangedStatus = newStatus;
    state = AsyncData(
      _items
          .map((o) => o.id == orderId ? o.copyWith(status: newStatus) : o)
          .toList(),
    );
  }
}

class _FakeSyncStatusNotifier extends SyncStatusNotifier {
  final SyncStatusState afterSyncState;
  int syncCalls = 0;

  _FakeSyncStatusNotifier(
    super.ref, {
    required SyncStatusState initialState,
    required this.afterSyncState,
  }) : super(autoStart: false) {
    state = initialState;
  }

  @override
  Future<void> syncNow({bool forceAttempt = false}) async {
    syncCalls++;
    state = afterSyncState;
  }
}
