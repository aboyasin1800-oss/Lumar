import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tailoring_system/models/finance_models.dart';
import 'package:tailoring_system/models/order_models.dart';
import 'package:tailoring_system/repositories/order_repository.dart';
import 'package:tailoring_system/screens/delivery/order_delivery_screen.dart';

class _FakeOrderRepository extends OrderRepository {
  _FakeOrderRepository(
    this.data, {
    this.deliveryError,
    this.settlementError,
  });

  final OrderDetailsData data;
  final Object? deliveryError;
  final Object? settlementError;
  int deliveryCalls = 0;
  int waiverCalls = 0;
  int settlementCalls = 0;
  double? lastSettlementAmount;
  double? lastSettlementDiscount;
  int? lastSettlementCashAccountId;

  @override
  Future<OrderDetailsData> getDetails(
    int orderId, {
    bool includeTracking = true,
    bool includeExtendedData = true,
  }) async => data;

  @override
  Future<OrderDetails> collectCustomerPayment(
    int orderId,
    double amount,
    String referenceNumber, {
    String? paymentMethod,
    int? cashAccountId,
    String? notes,
  }) async {
    final updatedOrder = OrderDetails(
      id: data.order.id,
      number: data.order.number,
      customerId: data.order.customerId,
      orderDate: data.order.orderDate,
      deliveryDate: data.order.deliveryDate,
      totalAmount: data.order.totalAmount,
      discountAmount: data.order.discountAmount,
      paidAmount: data.order.paidAmount + amount,
      remainingAmount: data.order.remainingAmount - amount,
      urgencyStatus: data.order.urgencyStatus,
      status: data.order.status,
      notes: data.order.notes,
      createdDate: data.order.createdDate,
      updatedDate: data.order.updatedDate,
      cancellationReason: data.order.cancellationReason,
      cancelledAt: data.order.cancelledAt,
      cancelledBy: data.order.cancelledBy,
      saleCategory: data.order.saleCategory,
      revenueRecognized: data.order.revenueRecognized,
      revenueRecognizedAt: data.order.revenueRecognizedAt,
      revenueReversalCreated: data.order.revenueReversalCreated,
      revenueReversalCreatedAt: data.order.revenueReversalCreatedAt,
    );

    return updatedOrder;
  }

  @override
  Future<OrderDetails> settleCustomerBalance(
    int orderId,
    double amount,
    double discountAmount,
    String referenceNumber, {
    String? paymentMethod,
    int? cashAccountId,
    String? notes,
  }) async {
    settlementCalls++;
    if (settlementError != null) throw settlementError!;
    lastSettlementAmount = amount;
    lastSettlementDiscount = discountAmount;
    lastSettlementCashAccountId = cashAccountId;
    return data.order;
  }

  @override
  Future<OrderDetails> deliverOrder(int orderId) async {
    deliveryCalls++;
    if (deliveryError != null) throw deliveryError!;
    return data.order;
  }

  @override
  Future<OrderDetails> waiveRemainingBalance(int orderId) async {
    waiverCalls++;
    return data.order;
  }
}

OrderDetailsData _readyDeliveryData() {
  final order = OrderDetails(
    id: 77,
    number: 'ORD-2002',
    customerId: 12,
    orderDate: DateTime(2026, 9, 5),
    deliveryDate: DateTime(2026, 9, 6),
    totalAmount: 1800,
    discountAmount: 50,
    paidAmount: 1100,
    remainingAmount: 650,
    urgencyStatus: 'Normal',
    status: 'ReadyForDelivery',
    notes: 'طلب جاهز للتسليم',
    createdDate: DateTime(2026, 9, 5),
    updatedDate: null,
    cancellationReason: null,
    cancelledAt: null,
    cancelledBy: null,
    saleCategory: 'TailoringOrder',
    revenueRecognized: false,
    revenueRecognizedAt: null,
    revenueReversalCreated: false,
    revenueReversalCreatedAt: null,
  );
  return OrderDetailsData(
    order: order,
    customer: const OrderCustomer(
      id: 12,
      code: 'C-12',
      name: 'عميل جاهز',
      phoneNumber: '0555555555',
    ),
    items: const [],
    pieces: const [],
    fabrics: const [],
    payments: const [],
    trackingEvents: const [],
    financialTransactions: const [],
    ledgerEntries: const [],
  );
}

Future<void> _pumpReadyDeliveryScreen(
  WidgetTester tester,
  _FakeOrderRepository repository,
) => tester.pumpWidget(
      MaterialApp(
        home: OrderDeliveryScreen(
          orderId: 77,
          repository: repository,
          cashAccountsFuture: Future.value([
            CashAccount(
              id: 1,
              accountName: 'الصندوق الرئيسي',
              derivedBalance: 0,
              historicalSnapshotBalance: 0,
              isActive: true,
              isReceiptEnabled: true,
              currencyCode: 'YER',
              createdAt: DateTime.utc(2026, 9, 26),
            ),
          ]),
        ),
      ),
    );

void main() {
  testWidgets('delivery screen renders settlement summary and validates amount',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final order = OrderDetails(
      id: 42,
      number: 'ORD-1001',
      customerId: 7,
      orderDate: DateTime(2026, 9, 1),
      deliveryDate: DateTime(2026, 9, 2),
      totalAmount: 1500,
      discountAmount: 100,
      paidAmount: 500,
      remainingAmount: 900,
      urgencyStatus: 'Normal',
      status: 'Delivered',
      notes: 'طلب تجريبي',
      createdDate: DateTime(2026, 9, 1),
      updatedDate: null,
      cancellationReason: null,
      cancelledAt: null,
      cancelledBy: null,
      saleCategory: 'TailoringOrder',
      revenueRecognized: true,
      revenueRecognizedAt: DateTime(2026, 9, 2),
      revenueReversalCreated: false,
      revenueReversalCreatedAt: null,
    );

    final repository = _FakeOrderRepository(
      OrderDetailsData(
        order: order,
        customer: const OrderCustomer(
          id: 7,
          code: 'C-7',
          name: 'عميل تجريبي',
          phoneNumber: '0500000000',
        ),
        items: const [],
        pieces: const [],
        fabrics: const [],
        payments: const [],
        trackingEvents: const [],
        financialTransactions: const [],
        ledgerEntries: const [],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: OrderDeliveryScreen(
          orderId: 42,
          repository: repository,
          cashAccountsFuture: Future.value([
            CashAccount(
              id: 1,
              accountName: 'Petty Cash 0719001842',
              derivedBalance: 0,
              historicalSnapshotBalance: 0,
              isActive: true,
              isReceiptEnabled: true,
              currencyCode: 'YER',
              createdAt: DateTime.utc(2026, 9, 26),
            ),
          ]),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('رقم الطلب'), findsOneWidget);
    expect(find.text('ORD-1001'), findsOneWidget);
    expect(find.text('المبلغ المتبقي'), findsOneWidget);
    expect(find.text('المبلغ الذي سيُحصّل'), findsWidgets);
    expect(find.text('900.00'), findsWidgets);
    expect(find.text('تحصيل كامل المتبقي'), findsOneWidget);
    expect(find.text('تحصيل جزئي'), findsOneWidget);
    expect(find.text('تبرع بالرصيد'), findsOneWidget);

    final fullCollectionButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'تحصيل كامل المتبقي'),
    );
    fullCollectionButton.onPressed?.call();
    final discountField = find.byType(TextField).at(1);
    await tester.ensureVisible(discountField);
    await tester.enterText(discountField, '100');
    final confirmCollectionButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'تأكيد التحصيل'),
    );
    confirmCollectionButton.onPressed?.call();
    await tester.pumpAndSettle();
    expect(repository.settlementCalls, 1);
    expect(repository.lastSettlementAmount, 800);
    expect(repository.lastSettlementDiscount, 100);
    expect(repository.lastSettlementCashAccountId, 1);

    final waiveButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'تبرع بالرصيد'),
    );
    waiveButton.onPressed?.call();
    await tester.pumpAndSettle();
    expect(find.text('تأكيد التبرع'), findsOneWidget);
    final confirmWaiverButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'تأكيد التبرع'),
    );
    confirmWaiverButton.onPressed?.call();
    await tester.pumpAndSettle();
    expect(repository.waiverCalls, 1);
  });

  testWidgets('ready-for-delivery screen confirms delivery',
      (WidgetTester tester) async {
    final repository = _FakeOrderRepository(_readyDeliveryData());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return Card(
                child: ListTile(
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => Dialog.fullscreen(
                      child: OrderDeliveryScreen(
                        orderId: 77,
                        repository: repository,
                        cashAccountsFuture: Future.value([
                          CashAccount(
                            id: 1,
                            accountName: 'الصندوق الرئيسي',
                            derivedBalance: 0,
                            historicalSnapshotBalance: 0,
                            isActive: true,
                            isReceiptEnabled: true,
                            currencyCode: 'YER',
                            createdAt: DateTime.utc(2026, 9, 26),
                          ),
                        ]),
                      ),
                    ),
                  ),
                  title: const Text('الطلب ORD-2002'),
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(OrderDeliveryScreen), findsOneWidget);
    expect(find.text('تسليم الطلب'), findsOneWidget);

    await tester.tap(find.text('تسليم الطلب'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('تحصيل كامل المتبقي'), findsOneWidget);
    await tester.tap(find.text('تنفيذ التسليم'));
    await tester.pumpAndSettle();
    expect(repository.deliveryCalls, 1);
    expect(repository.settlementCalls, 1);
    expect(repository.lastSettlementAmount, 650);
    expect(repository.lastSettlementDiscount, 0);
    expect(repository.lastSettlementCashAccountId, 1);
  });

  testWidgets('does not collect when delivery fails', (WidgetTester tester) async {
    final repository = _FakeOrderRepository(
      _readyDeliveryData(),
      deliveryError: StateError('فشل التسليم'),
    );
    await _pumpReadyDeliveryScreen(tester, repository);
    await tester.pumpAndSettle();

    await tester.tap(find.text('تسليم الطلب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تنفيذ التسليم'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(repository.deliveryCalls, 1);
    expect(repository.settlementCalls, 0);
    expect(find.text('تعذر إتمام العملية'), findsOneWidget);
    expect(find.text('رمز المتابعة: GEN-001'), findsOneWidget);
    expect(find.text('StateError'), findsNothing);
    await tester.tap(find.text('حسنًا'));
    await tester.pump();
    await tester.pump();
  });

  testWidgets('does not retry delivery when collection fails',
      (WidgetTester tester) async {
    final repository = _FakeOrderRepository(
      _readyDeliveryData(),
      settlementError: StateError('فشل التحصيل'),
    );
    await _pumpReadyDeliveryScreen(tester, repository);
    await tester.pumpAndSettle();

    await tester.tap(find.text('تسليم الطلب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تنفيذ التسليم'));
    await tester.pump();

    expect(find.text('تعذر إتمام العملية'), findsOneWidget);
    expect(find.text('رمز المتابعة: GEN-001'), findsOneWidget);
    expect(find.text('StateError'), findsNothing);
    await tester.tap(find.text('حسنًا'));
    await tester.pump();
    await tester.pump();

    expect(repository.deliveryCalls, 1);
    expect(repository.settlementCalls, 1);
  });
}
