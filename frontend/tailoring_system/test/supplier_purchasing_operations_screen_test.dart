import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tailoring_system/core/authenticated_api_client.dart';
import 'package:tailoring_system/models/supplier_purchasing_models.dart';
import 'package:tailoring_system/repositories/supplier_purchasing_repository.dart';
import 'package:tailoring_system/screens/supplier_purchasing_operations_screen.dart';
import 'package:tailoring_system/services/auth_state.dart';

class _LineLifecycleProbe extends StatefulWidget {
  const _LineLifecycleProbe();

  @override
  State<_LineLifecycleProbe> createState() => _LineLifecycleProbeState();
}

class _LineLifecycleProbeState extends State<_LineLifecycleProbe> {
  final lines = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
  ];

  @override
  void dispose() {
    for (final line in lines) {
      line.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => StatefulBuilder(
                builder: (context, setDialogState) => AlertDialog(
                  title: const Text('اختبار دورة الحياة'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var index = 0; index < lines.length; index++)
                        TextField(controller: lines[index]),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => setDialogState(() {
                        lines.removeAt(0);
                      }),
                      child: const Text('حذف السطر'),
                    ),
                  ],
                ),
              ),
            ),
            child: const Text('فتح الحوار'),
          ),
        ),
      ),
    );
  }
}

class _InvoiceSaveProbe extends StatefulWidget {
  const _InvoiceSaveProbe();

  @override
  State<_InvoiceSaveProbe> createState() => _InvoiceSaveProbeState();
}

class _DialogGuardProbe extends StatefulWidget {
  const _DialogGuardProbe();

  @override
  State<_DialogGuardProbe> createState() => _DialogGuardProbeState();
}

class _DialogGuardProbeState extends State<_DialogGuardProbe> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<bool> _confirmDiscard(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تغييرات غير محفوظة'),
        content: const Text('لديك بيانات غير محفوظة. هل تريد إلغاء الإدخال؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('متابعة التحرير'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('إلغاء الإدخال'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (dialogContext) => PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, result) async {
                  if (!didPop && controller.text.trim().isNotEmpty) {
                    final shouldDiscard = await _confirmDiscard(dialogContext);
                    if (shouldDiscard && Navigator.of(dialogContext).mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                  }
                },
                child: AlertDialog(
                  title: const Text('فاتورة مورد جديدة'),
                  content: TextField(
                    controller: controller,
                    decoration:
                        const InputDecoration(labelText: 'رقم الفاتورة'),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () async {
                        if (controller.text.trim().isEmpty) {
                          Navigator.of(dialogContext).pop();
                          return;
                        }
                        final shouldDiscard =
                            await _confirmDiscard(dialogContext);
                        if (shouldDiscard) {
                          Navigator.of(dialogContext).pop();
                        }
                      },
                      child: const Text('إلغاء'),
                    ),
                  ],
                ),
              ),
            ),
            child: const Text('فتح الحوار'),
          ),
        ),
      ),
    );
  }
}

class _InvoiceSaveProbeState extends State<_InvoiceSaveProbe> {
  final controller = TextEditingController();
  bool _busy = false;
  int saveCount = 0;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => StatefulBuilder(
                builder: (context, setDialogState) => AlertDialog(
                  title: const Text('فاتورة مورد جديدة'),
                  content: SizedBox(
                    width: 420,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: controller,
                          decoration: const InputDecoration(
                            labelText: 'رقم الفاتورة',
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () {
                              setDialogState(() => _busy = true);
                              setState(() => saveCount += 1);
                              Future<void>.microtask(() {
                                if (mounted) {
                                  setState(() => _busy = false);
                                }
                                if (Navigator.of(dialogContext).mounted) {
                                  Navigator.of(dialogContext).pop();
                                }
                              });
                            },
                      child: const Text('حفظ الفاتورة'),
                    ),
                  ],
                ),
              ),
            ),
            child: const Text('فتح الحوار'),
          ),
        ),
      ),
    );
  }
}

class _FakeSupplierPurchasingRepository extends SupplierPurchasingRepository {
  _FakeSupplierPurchasingRepository()
      : super(AuthenticatedApiClient(
            auth: AuthState(baseUrl: 'http://127.0.0.1:1')));

  int createSupplierCalls = 0;

  @override
  Future<List<SupplierPurchasingSupplier>> getSuppliers() async => const [];

  @override
  Future<SupplierPurchasingSupplier> createSupplier({
    required String code,
    required String name,
    String? phone,
    String? email,
    String? address,
  }) async {
    createSupplierCalls++;
    return SupplierPurchasingSupplier(
      id: 9001,
      code: code,
      name: name,
      phone: phone,
      email: email,
    );
  }
}

class _ReceiptRepository extends _FakeSupplierPurchasingRepository {
  int receiptSaveCalls = 0;

  @override
  Future<List<SupplierPurchasingSupplier>> getSuppliers() async => const [
        SupplierPurchasingSupplier(id: 1, name: 'مورد اختبار', code: 'TEST'),
      ];

  @override
  Future<List<SupplierPurchasingOrder>> getOrders() async => const [];

  @override
  Future<List<SupplierPurchasingInvoice>> getInvoices() async => const [];

  @override
  Future<List<SupplierPurchasingPayment>> getPayments() async => const [];

  @override
  Future<List<SupplierPurchasingReceipt>> getReceipts() async => const [];

  @override
  Future<List<SupplierPurchasingCashAccount>> getCashAccounts() async =>
      const [];

  @override
  Future<void> createReceipt({
    required int supplierId,
    int? purchaseOrderId,
    int? warehouseId,
    required String receiptNumber,
    required DateTime receiptDate,
    required List<Map<String, dynamic>> items,
    String? notes,
  }) async {
    receiptSaveCalls++;
  }
}

void main() {
  testWidgets('successful receipt save closes without disposed controllers',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = AuthState(baseUrl: 'http://127.0.0.1:1')
      ..initialized = true
      ..user = const AuthUser(
        userId: 1,
        username: 'admin',
        fullName: 'مدير الاختبار',
        isActive: true,
        role: 'System Administrator',
        accountType: 'Employee',
      );
    final repository = _ReceiptRepository();
    await tester.pumpWidget(MaterialApp(
      home: SupplierPurchasingOperationsScreen(
          auth: auth, repository: repository),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الاستلام'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('استلام بضاعة جديد'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byType(DropdownButtonFormField<SupplierPurchasingSupplier>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مورد اختبار (TEST)').last);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'رقم الاستلام'), 'TEST-RECEIPT');
    await tester.tap(find.text('إضافة صنف'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'وصف البضاعة المستلمة'),
        'صنف اختبار');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'الكمية المستلمة'), '2');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'تكلفة الوحدة المستلمة'), '10');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'العدد المستلم'), '2');
    await tester.tap(find.text('حفظ الاستلام'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(repository.receiptSaveCalls, 1);
    expect(find.text('استلام بضاعة جديد'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'supplier operations no test mode button and admin operations remain available',
      (tester) async {
    final auth = AuthState(baseUrl: 'http://127.0.0.1:1')
      ..initialized = true
      ..user = const AuthUser(
        userId: 1,
        username: 'admin',
        fullName: 'مدير الاختبار',
        isActive: true,
        role: 'System Administrator',
        accountType: 'Employee',
      );
    final repository = _FakeSupplierPurchasingRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SupplierPurchasingOperationsScreen(
          auth: auth,
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تفعيل وضع التنفيذ'), findsNothing);
    expect(find.text('وضع التنفيذ مفعل'), findsNothing);
    expect(find.text('إضافة مورد'), findsOneWidget);
    expect(find.text('أوامر الشراء'), findsOneWidget);
    expect(find.text('الفواتير'), findsOneWidget);
    expect(find.text('الدفعات'), findsOneWidget);
    expect(find.text('الاستلام'), findsOneWidget);

    expect(find.text('فاتورة مورد جديدة'), findsNothing);
    expect(find.text('دفعة مورد جديدة'), findsNothing);
    expect(find.text('استلام بضاعة جديد'), findsNothing);
  });

  testWidgets(
      'supplier purchasing operations screen renders and handles load failure without crashing',
      (tester) async {
    final auth = AuthState(baseUrl: 'http://127.0.0.1:1');

    await tester.pumpWidget(
      MaterialApp(
        home: SupplierPurchasingOperationsScreen(auth: auth),
      ),
    );

    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    expect(find.text('الموردون والمشتريات'), findsOneWidget);
  });

  testWidgets(
      'adding supplier cancel direct and with data creates no supplier and keeps screen stable',
      (tester) async {
    final auth = AuthState(baseUrl: 'http://127.0.0.1:1')
      ..initialized = true
      ..user = const AuthUser(
        userId: 1,
        username: 'admin',
        fullName: 'مدير الاختبار',
        isActive: true,
        role: 'System Administrator',
        accountType: 'Employee',
      );
    final repository = _FakeSupplierPurchasingRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SupplierPurchasingOperationsScreen(
          auth: auth,
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('إضافة مورد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    expect(find.text('إضافة مورد'), findsOneWidget);
    expect(repository.createSupplierCalls, 0);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('إضافة مورد'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'SUP-CANCEL',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'مورد ملغى',
    );
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    expect(find.text('إضافة مورد'), findsOneWidget);
    expect(repository.createSupplierCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adding supplier valid save still creates supplier once',
      (tester) async {
    final auth = AuthState(baseUrl: 'http://127.0.0.1:1')
      ..initialized = true
      ..user = const AuthUser(
        userId: 1,
        username: 'admin',
        fullName: 'مدير الاختبار',
        isActive: true,
        role: 'System Administrator',
        accountType: 'Employee',
      );
    final repository = _FakeSupplierPurchasingRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SupplierPurchasingOperationsScreen(
          auth: auth,
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('إضافة مورد'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'SUP-SAVE',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'مورد محفوظ',
    );
    await tester.tap(find.text('حفظ المورد'));
    await tester.pumpAndSettle();

    expect(repository.createSupplierCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'removing a dialog row should not dispose active text controllers while the dialog is still mounted',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: const _LineLifecycleProbe()));
    await tester.tap(find.text('فتح الحوار'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('حذف السطر'));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'single-line invoice dialog saves once without framework assertion',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _InvoiceSaveProbe()));
    await tester.tap(find.text('فتح الحوار'));
    await tester.pumpAndSettle();

    expect(find.text('حفظ الفاتورة'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await tester.tap(find.text('حفظ الفاتورة'));
    await tester.pump();
    await tester.pump();

    final state =
        tester.state(find.byType(_InvoiceSaveProbe)) as _InvoiceSaveProbeState;
    expect(state.saveCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'dirty dialog stays open when tapping outside the barrier and confirms before cancel',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _DialogGuardProbe()));
    await tester.tap(find.text('فتح الحوار'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'INV-1001');
    await tester.pump();

    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.text('إلغاء'), findsOneWidget);
    expect(find.text('فاتورة مورد جديدة'), findsOneWidget);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(find.text('تغييرات غير محفوظة'), findsOneWidget);

    await tester.tap(find.text('إلغاء الإدخال'));
    await tester.pumpAndSettle();
    expect(find.text('فاتورة مورد جديدة'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test(
      'fabric invoice itemCount remains nullable when blank and rejects invalid numeric text',
      () {
    expect(SupplierPurchasingOperationsScreen.parseOptionalDecimal(''), isNull);
    expect(
        SupplierPurchasingOperationsScreen.parseOptionalDecimal('12.5'), 12.5);
    expect(
      () => SupplierPurchasingOperationsScreen.parseOptionalDecimal('abc'),
      throwsFormatException,
    );
  });

  test('fabric invoice validation requires a positive roll count before save',
      () {
    expect(
      SupplierPurchasingOperationsScreen.validateInvoiceLine(
        invoiceType: 'fabric',
        description: 'قماش',
        quantityText: '5',
        costText: '10',
        itemCountText: '',
        productTypeText: '',
        unitCodeText: 'ياردة',
        rollCountText: '3',
        isImportedUnitApproved: (_) => false,
      ),
      isTrue,
    );

    expect(
      SupplierPurchasingOperationsScreen.validateInvoiceLine(
        invoiceType: 'fabric',
        description: 'قماش',
        quantityText: '5',
        costText: '10',
        itemCountText: '',
        productTypeText: '',
        unitCodeText: 'ياردة',
        rollCountText: '',
        isImportedUnitApproved: (_) => false,
      ),
      isFalse,
    );
  });
}
