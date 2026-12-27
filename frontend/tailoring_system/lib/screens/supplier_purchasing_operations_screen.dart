import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/app_navigation.dart';
import '../core/authenticated_api_client.dart';
import '../models/supplier_purchasing_models.dart';
import '../repositories/supplier_purchasing_repository.dart';
import '../services/auth_state.dart';
import 'financial/finance_views.dart';

class _SupplierDetailsScreen extends StatefulWidget {
  const _SupplierDetailsScreen({
    required this.supplier,
  });

  final SupplierPurchasingSupplier supplier;

  @override
  State<_SupplierDetailsScreen> createState() => _SupplierDetailsScreenState();
}

class _SupplierDetailsScreenState extends State<_SupplierDetailsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_handleTabChanged);
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    if (!_tabController.indexIsChanging) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _tabController.index;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.supplier.name),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.supplier.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('رمز المورد: ${widget.supplier.code}'),
                    if (widget.supplier.phone != null &&
                        widget.supplier.phone!.trim().isNotEmpty)
                      Text('الهاتف: ${widget.supplier.phone!}'),
                    if (widget.supplier.email != null &&
                        widget.supplier.email!.trim().isNotEmpty)
                      Text('البريد: ${widget.supplier.email!}'),
                  ],
                ),
              ),
            ),
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  text: 'كشف الحساب',
                ),
                Tab(
                  icon: Icon(Icons.receipt_long_outlined),
                  text: 'الفواتير',
                ),
                Tab(
                  icon: Icon(Icons.payments_outlined),
                  text: 'المدفوعات',
                ),
              ],
            ),
            Expanded(
              child: IndexedStack(
                index: selectedIndex,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SupplierLedgerScreen(
                      supplierId: widget.supplier.id,
                      embedded: true,
                      autoLoad: selectedIndex == 0,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SupplierInvoicesScreen(
                      supplierId: widget.supplier.id,
                      embedded: true,
                      autoLoad: selectedIndex == 1,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SupplierPaymentsScreen(
                      supplierId: widget.supplier.id,
                      embedded: true,
                      autoLoad: selectedIndex == 2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _SupplierFieldBuilder = Widget Function(
  TextEditingController controller,
  String label, {
  bool required,
  bool number,
  bool email,
  bool autofocus,
  bool last,
  int? maxLength,
  VoidCallback? onSubmitted,
});

class _SupplierCreateResult {
  const _SupplierCreateResult({
    required this.code,
    required this.name,
    required this.phone,
    required this.email,
    required this.address,
  });

  final String code;
  final String name;
  final String? phone;
  final String? email;
  final String? address;
}

class _SupplierCreateDialog extends StatefulWidget {
  const _SupplierCreateDialog({
    required this.fieldBuilder,
    required this.onSave,
  });

  final _SupplierFieldBuilder fieldBuilder;
  final void Function(_SupplierCreateResult result) onSave;

  @override
  State<_SupplierCreateDialog> createState() => _SupplierCreateDialogState();
}

class _SupplierCreateDialogState extends State<_SupplierCreateDialog> {
  final formKey = GlobalKey<FormState>();
  final code = TextEditingController();
  final name = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final address = TextEditingController();

  @override
  void dispose() {
    code.dispose();
    name.dispose();
    phone.dispose();
    email.dispose();
    address.dispose();
    super.dispose();
  }

  String? _nullable(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  void _save() {
    if (formKey.currentState?.validate() != true) return;
    widget.onSave(_SupplierCreateResult(
      code: code.text.trim(),
      name: name.text.trim(),
      phone: _nullable(phone.text),
      email: _nullable(email.text),
      address: _nullable(address.text),
    ));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إضافة مورد'),
      content: SizedBox(
        width: 480,
        child: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              widget.fieldBuilder(
                code,
                'رمز المورد',
                required: true,
                autofocus: true,
                maxLength: 50,
              ),
              widget.fieldBuilder(
                name,
                'اسم المورد',
                required: true,
                maxLength: 200,
              ),
              widget.fieldBuilder(phone, 'رقم الهاتف', maxLength: 50),
              widget.fieldBuilder(
                email,
                'البريد الإلكتروني',
                email: true,
                maxLength: 200,
              ),
              widget.fieldBuilder(
                address,
                'العنوان',
                last: true,
                maxLength: 500,
                onSubmitted: _save,
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إلغاء'),
        ),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.save),
          label: const Text('حفظ المورد'),
        ),
      ],
    );
  }
}

class SupplierPurchasingOperationsScreen extends StatefulWidget {
  const SupplierPurchasingOperationsScreen({
    super.key,
    required this.auth,
    this.repository,
  });

  final AuthState auth;
  final SupplierPurchasingRepository? repository;

  static double? parseOptionalDecimal(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null) {
      throw const FormatException('القيمة الرقمية غير صالحة.');
    }
    return parsed;
  }

  static bool validateInvoiceLine({
    required String invoiceType,
    required String description,
    required String quantityText,
    required String costText,
    required String itemCountText,
    required String productTypeText,
    required String unitCodeText,
    required String rollCountText,
    required bool Function(String) isImportedUnitApproved,
  }) {
    final quantity = parseOptionalDecimal(quantityText);
    final cost = parseOptionalDecimal(costText);
    final itemCount = parseOptionalDecimal(itemCountText);
    final hasName = description.trim().isNotEmpty;
    final isImported = invoiceType == 'imported';
    final productTypeOk = !isImported || productTypeText.trim().isNotEmpty;
    final unitOk = !isImported || isImportedUnitApproved(unitCodeText.trim());

    if (!hasName ||
        quantity == null ||
        quantity <= 0 ||
        cost == null ||
        cost <= 0) {
      return false;
    }

    if (isImported) {
      return productTypeOk && unitOk && itemCount != null && itemCount > 0;
    }

    if (invoiceType == 'fabric') {
      final rollCount = int.tryParse(rollCountText.trim());
      return rollCount != null && rollCount > 0;
    }

    return true;
  }

  @override
  State<SupplierPurchasingOperationsScreen> createState() =>
      _SupplierPurchasingOperationsScreenState();
}

class _SupplierPurchasingOperationsScreenState
    extends State<SupplierPurchasingOperationsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final AuthenticatedApiClient _api;
  late final SupplierPurchasingRepository _repository;
  final _date = DateFormat('dd/MM/yyyy');
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final Set<int> _loadedTabs = <int>{};
  List<SupplierPurchasingSupplier> _suppliers = const [];
  List<SupplierPurchasingOrder> _orders = const [];
  List<SupplierPurchasingInvoice> _invoices = const [];
  List<SupplierPurchasingPayment> _payments = const [];
  List<SupplierPurchasingReceipt> _receipts = const [];
  List<SupplierPurchasingCashAccount> _cashAccounts = const [];
  String _supplierQuery = '';
  int? _selectedSupplierId;

  bool get _isAuthenticated => widget.auth.signedIn;
  bool get _canFinancial => _isAuthenticated;
  bool get _canReverse => _isAuthenticated;
  bool get _canMatch => _isAuthenticated;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _tabs.addListener(_onTabChanged);
    _api = AuthenticatedApiClient(auth: widget.auth);
    _repository = widget.repository ?? SupplierPurchasingRepository(_api);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _loadTab(0, force: true));
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _loadedTabs.clear();
    await _loadTab(_tabs.index, force: true);
  }

  void _onTabChanged() {
    if (!_tabs.indexIsChanging) _loadTab(_tabs.index);
  }

  Future<void> _loadTab(int tab, {bool force = false}) async {
    if (!force && _loadedTabs.contains(tab)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = switch (tab) {
        0 => await _repository.getSuppliers(),
        1 => await _repository.getOrders(),
        2 => await _repository.getInvoices(),
        3 => await _repository.getPayments(),
        _ => await _repository.getReceipts(),
      };
      if (!mounted) return;
      setState(() {
        if (tab == 0) _suppliers = data as List<SupplierPurchasingSupplier>;
        if (tab == 1) _orders = data as List<SupplierPurchasingOrder>;
        if (tab == 2) _invoices = data as List<SupplierPurchasingInvoice>;
        if (tab == 3) _payments = data as List<SupplierPurchasingPayment>;
        if (tab == 4) _receipts = data as List<SupplierPurchasingReceipt>;
        _loadedTabs.add(tab);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _loadOperationalReferences() async {
    final values = await Future.wait([
      _repository.getSuppliers(),
      _repository.getOrders(),
      _repository.getInvoices(),
      _repository.getPayments(),
      _repository.getReceipts(),
      _repository.getCashAccounts(),
    ]);
    if (!mounted) return;
    setState(() {
      _suppliers = values[0] as List<SupplierPurchasingSupplier>;
      _orders = values[1] as List<SupplierPurchasingOrder>;
      _invoices = values[2] as List<SupplierPurchasingInvoice>;
      _payments = values[3] as List<SupplierPurchasingPayment>;
      _receipts = values[4] as List<SupplierPurchasingReceipt>;
      _cashAccounts = (values[5] as List<SupplierPurchasingCashAccount>)
          .where((account) => account.isActive && account.isDisbursementEnabled)
          .toList(growable: false);
      _loadedTabs.addAll([0, 1, 2, 3, 4]);
    });
  }

  Future<void> _run(Future<void> Function() action,
      {String success = 'تم تنفيذ العملية بنجاح.'}) async {
    debugPrint('SUPPLIER_INVOICE_TRACE: _run start busy=$_busy');
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    try {
      debugPrint('SUPPLIER_INVOICE_TRACE: _run invoking action');
      await action();
      debugPrint('SUPPLIER_INVOICE_TRACE: _run action completed');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(success)));
      await _load();
    } catch (error, stackTrace) {
      debugPrint('SUPPLIER_INVOICE_TRACE: _run caught error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmUnsavedDialog(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              FocusScope.of(dialogContext).nextFocus(),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              FocusScope.of(dialogContext).previousFocus(),
        },
        child: AlertDialog(
          title: const Text('تغييرات غير محفوظة'),
          content: const Text('لديك بيانات غير محفوظة. هل تريد إلغاء الإدخال؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('متابعة التحرير'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('إلغاء الإدخال'),
            ),
          ],
        ),
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الموردون والمشتريات'),
        actions: [
          IconButton(
              onPressed: _loading ? null : _load,
              tooltip: 'تحديث البيانات',
              icon: const Icon(Icons.refresh))
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(text: 'الموردون', icon: Icon(Icons.people_outline)),
            Tab(text: 'أوامر الشراء', icon: Icon(Icons.shopping_cart_outlined)),
            Tab(text: 'الفواتير', icon: Icon(Icons.receipt_long_outlined)),
            Tab(text: 'الدفعات', icon: Icon(Icons.payments_outlined)),
            Tab(text: 'الاستلام', icon: Icon(Icons.inventory_2_outlined)),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorState(message: _error!, onRetry: _load)
              : TabBarView(controller: _tabs, children: [
                  _suppliersView(),
                  _ordersView(),
                  _invoicesView(),
                  _paymentsView(),
                  _receiptsView()
                ]),
    );
  }

  Future<void> _openSupplierDetails(SupplierPurchasingSupplier supplier) async {
    setState(() => _selectedSupplierId = supplier.id);
    await AppNavigation.push<void>(
        context, (_) => _SupplierDetailsScreen(supplier: supplier));
  }

  Widget _suppliersView() {
    final query = _supplierQuery.trim().toLowerCase();
    final suppliers = query.isEmpty
        ? _suppliers
        : _suppliers
            .where((supplier) =>
                supplier.name.toLowerCase().contains(query) ||
                supplier.code.toLowerCase().contains(query) ||
                (supplier.phone ?? '').toLowerCase().contains(query))
            .toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(
                  labelText: 'البحث عن مورد', prefixIcon: Icon(Icons.search)),
              onChanged: (value) => setState(() => _supplierQuery = value),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _createSupplier,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('إضافة مورد'),
          ),
        ]),
      ),
      Expanded(
        child: _listOrEmpty(
          suppliers,
          (supplier) => ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text(supplier.name),
            subtitle: Text(
                '${supplier.code}  •  ${supplier.phone ?? 'لا يوجد هاتف'}'),
            onTap: () => _openSupplierDetails(supplier),
            trailing: _selectedSupplierId == supplier.id
                ? const Icon(Icons.check_circle, color: Colors.green)
                : null,
          ),
          empty: query.isEmpty
              ? 'لا يوجد موردون مسجلون.'
              : 'لا توجد نتائج مطابقة.',
        ),
      )
    ]);
  }

  Widget _ordersView() => _listOrEmpty(
        _orders,
        (order) => ListTile(
          leading: const Icon(Icons.shopping_cart_outlined),
          title: Text(order.number),
          subtitle: Text(
              '${_supplierName(order.supplierId)}  •  ${_date.format(order.date)}'),
          trailing: Text(_status(order.status)),
        ),
        empty: 'لا توجد أوامر شراء.',
      );

  Widget _invoicesView() => Column(
        children: [
          _ActionBar(
              label: 'فاتورة مورد جديدة',
              icon: Icons.add,
              onPressed: _busy ? null : _createInvoice),
          Expanded(
            child: _listOrEmpty(
              _invoices,
              (invoice) => ListTile(
                onTap: () => _showInvoiceDetails(invoice),
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(invoice.number),
                subtitle: Text(
                    '${_supplierName(invoice.supplierId)}  •  المتبقي ${invoice.outstanding.toStringAsFixed(2)}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(invoice.total.toStringAsFixed(2)),
                  if (_canReverse)
                    IconButton(
                        onPressed: _busy
                            ? null
                            : () => _reverseFinancial('Invoice', invoice.id),
                        tooltip: 'عكس الفاتورة',
                        icon: const Icon(Icons.undo))
                ]),
              ),
              empty: 'لا توجد فواتير موردين.',
            ),
          ),
        ],
      );

  Widget _paymentsView() => Column(
        children: [
          _ActionBar(
              label: 'دفعة مورد جديدة',
              icon: Icons.add,
              onPressed: _busy ? null : _createPayment),
          Expanded(
            child: _listOrEmpty(
              _payments,
              (payment) => ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: Text(payment.number),
                subtitle: Text(
                    '${_supplierName(payment.supplierId)}  •  ${_date.format(payment.date)}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(payment.amount.toStringAsFixed(2)),
                  if (_canFinancial)
                    IconButton(
                        onPressed:
                            _busy ? null : () => _manageAllocations(payment),
                        tooltip: 'إدارة تخصيصات الدفعة',
                        icon: const Icon(Icons.link)),
                  if (_canReverse)
                    IconButton(
                        onPressed: _busy
                            ? null
                            : () => _reverseFinancial('Payment', payment.id),
                        tooltip: 'عكس الدفعة',
                        icon: const Icon(Icons.undo))
                ]),
              ),
              empty: 'لا توجد دفعات موردين.',
            ),
          ),
        ],
      );

  Widget _receiptsView() => Column(
        children: [
          _ActionBar(
              label: 'استلام بضاعة جديد',
              icon: Icons.add,
              onPressed: _busy ? null : _createReceipt),
          Expanded(
            child: _listOrEmpty(
              _receipts,
              (receipt) => ListTile(
                onTap: () => _showReceiptDetails(receipt),
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(receipt.number),
                subtitle: Text(
                    '${_supplierName(receipt.supplierId)}  •  ${receipt.purchaseOrderId == null ? 'استلام مباشر' : 'مرتبط بأمر شراء'}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (_canMatch)
                    IconButton(
                        onPressed:
                            _busy ? null : () => _showMatching(receipt.id),
                        tooltip: 'عرض المطابقة',
                        icon: const Icon(Icons.compare_arrows)),
                  if (_canReverse)
                    IconButton(
                        onPressed:
                            _busy ? null : () => _reverseReceipt(receipt.id),
                        tooltip: 'عكس الاستلام',
                        icon: const Icon(Icons.undo))
                ]),
              ),
              empty: 'لا توجد عمليات استلام.',
            ),
          ),
        ],
      );

  Widget _listOrEmpty<T>(List<T> items, Widget Function(T item) builder,
      {required String empty}) {
    if (items.isEmpty) return Center(child: Text(empty));
    return RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (_, index) => Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: builder(items[index]))));
  }

  Future<void> _createSupplier() async {
    _SupplierCreateResult? result;
    final save = await showDialog<bool>(
      context: context,
      builder: (_) => _SupplierCreateDialog(
        fieldBuilder: _field,
        onSave: (value) => result = value,
      ),
    );

    if (save != true) return;
    final savedResult = result;
    if (savedResult == null) return;

    await _run(() async {
      await _repository.createSupplier(
          code: savedResult.code,
          name: savedResult.name,
          phone: savedResult.phone,
          email: savedResult.email,
          address: savedResult.address);
      _loadedTabs.remove(0);
    }, success: 'تم إنشاء المورد وتحديث القائمة.');
  }

  Future<void> _createInvoice() async {
    await _loadOperationalReferences();
    if (!mounted || _suppliers.isEmpty) {
      return _showMessage('لا يوجد مورد فعال.');
    }
    final formKey = GlobalKey<FormState>();
    final number = TextEditingController();
    final notes = TextEditingController();
    final lines = <_InvoiceDraftLine>[_InvoiceDraftLine()];
    SupplierPurchasingSupplier? supplier;
    SupplierPurchasingOrder? order;
    var invoiceType = 'fabric';
    final initialInvoiceDate = DateTime.now();
    final initialDueDate = DateTime.now();
    DateTime invoiceDate = initialInvoiceDate;
    DateTime dueDate = initialDueDate;
    String currency = 'YER';
    final currencies =
        <String>{'YER', ..._cashAccounts.map((e) => e.currency)}.toList();
    double invoiceTotal() => double.parse(lines
        .fold<double>(
            0,
            (total, line) =>
                total +
                (parseOptionalDecimal(line.quantity.text) ?? 0) *
                    (parseOptionalDecimal(line.cost.text) ?? 0))
        .toStringAsFixed(6));
    bool validLines() =>
        lines.isNotEmpty &&
        lines.every(
            (line) => SupplierPurchasingOperationsScreen.validateInvoiceLine(
                  invoiceType: invoiceType,
                  description: line.description.text,
                  quantityText: line.quantity.text,
                  costText: line.cost.text,
                  itemCountText: line.itemCount.text,
                  productTypeText: line.productType.text,
                  unitCodeText: line.unitCode.text,
                  rollCountText: line.rollCount.text,
                  isImportedUnitApproved: _isApprovedImportedUnit,
                ));
    final save = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        bool invoiceHasUnsavedData() {
          if (supplier != null ||
              order != null ||
              number.text.trim().isNotEmpty ||
              notes.text.trim().isNotEmpty ||
              currency != 'YER' ||
              !invoiceDate.isAtSameMomentAs(initialInvoiceDate) ||
              !dueDate.isAtSameMomentAs(initialDueDate)) {
            return true;
          }
          for (final line in lines) {
            if (line.description.text.trim().isNotEmpty ||
                line.quantity.text.trim().isNotEmpty ||
                line.cost.text.trim().isNotEmpty ||
                line.productType.text.trim().isNotEmpty ||
                line.unitCode.text.trim().isNotEmpty ||
                line.itemCount.text.trim().isNotEmpty ||
                line.rollCount.text.trim().isNotEmpty ||
                line.supplierItemCode.text.trim().isNotEmpty) {
              return true;
            }
          }
          return false;
        }

        Future<void> closeWithGuard() async {
          if (!invoiceHasUnsavedData()) {
            if (Navigator.of(dialogContext).mounted) {
              Navigator.of(dialogContext).pop(false);
            }
            return;
          }

          final shouldDiscard = await _confirmUnsavedDialog(dialogContext);
          if (shouldDiscard && Navigator.of(dialogContext).mounted) {
            Navigator.of(dialogContext).pop(false);
          }
        }

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            await closeWithGuard();
          },
          child: StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('فاتورة مورد جديدة'),
              content: SizedBox(
                width: 680,
                child: Form(
                  key: formKey,
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<SupplierPurchasingSupplier>(
                        initialValue: supplier,
                        decoration: const InputDecoration(labelText: 'المورد'),
                        items: _suppliers
                            .map((item) => DropdownMenuItem(
                                value: item,
                                child: Text('${item.name} (${item.code})')))
                            .toList(),
                        onChanged: (value) => setDialogState(() {
                          supplier = value;
                          order = null;
                        }),
                        validator: (value) =>
                            value == null ? 'اختر المورد.' : null,
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<SupplierPurchasingOrder?>(
                        key: ValueKey('invoice-order-${supplier?.id}'),
                        initialValue: order,
                        decoration: const InputDecoration(
                            labelText: 'أمر الشراء (اختياري)'),
                        items: [
                          const DropdownMenuItem(
                              value: null,
                              child: Text('فاتورة مباشرة دون أمر شراء')),
                          ..._orders
                              .where((item) => item.supplierId == supplier?.id)
                              .map((item) => DropdownMenuItem(
                                  value: item, child: Text(item.number)))
                        ],
                        onChanged: (value) =>
                            setDialogState(() => order = value),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: invoiceType,
                        decoration:
                            const InputDecoration(labelText: 'نوع الفاتورة'),
                        items: const [
                          DropdownMenuItem(
                              value: 'fabric', child: Text('أقمشة')),
                          DropdownMenuItem(
                              value: 'tools', child: Text('أدوات مستخدمة')),
                          DropdownMenuItem(
                              value: 'imported', child: Text('منتجات مستوردة')),
                          DropdownMenuItem(
                              value: 'assets', child: Text('أصول')),
                        ],
                        onChanged: (value) => setDialogState(() {
                          invoiceType = value ?? 'fabric';
                          for (final line in lines) {
                            if (invoiceType == 'fabric') {
                              line.productType.clear();
                              line.unitCode.clear();
                              line.itemCount.clear();
                            } else if (invoiceType == 'assets') {
                              line.unitCode.text = 'قطعة';
                              line.itemCount.text =
                                  line.quantity.text.trim().isEmpty
                                      ? '1'
                                      : line.quantity.text.trim();
                            } else {
                              if (line.unitCode.text.trim().isEmpty) {
                                line.unitCode.text =
                                    invoiceType == 'tools' ? 'قطعة' : 'حبة';
                              }
                              if (line.itemCount.text.trim().isEmpty) {
                                line.itemCount.text =
                                    line.quantity.text.trim().isEmpty
                                        ? '1'
                                        : line.quantity.text.trim();
                              }
                            }
                          }
                        }),
                      ),
                      _field(number, 'رقم الفاتورة', required: true),
                      _dateRow('تاريخ الفاتورة', invoiceDate, () async {
                        final value = await _pickDate(invoiceDate);
                        if (value != null) {
                          setDialogState(() => invoiceDate = value);
                        }
                      }),
                      _dateRow('تاريخ الاستحقاق', dueDate, () async {
                        final value = await _pickDate(dueDate);
                        if (value != null)
                          setDialogState(() => dueDate = value);
                      }),
                      const Divider(),
                      for (var index = 0; index < lines.length; index++)
                        _invoiceLine(
                            lines[index],
                            index,
                            invoiceType,
                            lines.length == 1
                                ? null
                                : () => setDialogState(() {
                                      lines.removeAt(index);
                                    }),
                            () => setDialogState(() {})),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                            onPressed: () => setDialogState(
                                () => lines.add(_InvoiceDraftLine())),
                            icon: const Icon(Icons.add),
                            label: const Text('إضافة بند')),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('إجمالي الفاتورة'),
                        trailing: Text(invoiceTotal().toStringAsFixed(2)),
                      ),
                      DropdownButtonFormField<String>(
                          initialValue: currency,
                          decoration:
                              const InputDecoration(labelText: 'العملة'),
                          items: currencies
                              .map((item) => DropdownMenuItem(
                                  value: item, child: Text(item)))
                              .toList(),
                          onChanged: (value) =>
                              setDialogState(() => currency = value ?? 'YER')),
                      _field(notes, 'الملاحظات', last: true, onSubmitted: () {
                        if (formKey.currentState!.validate() &&
                            validLines() &&
                            invoiceTotal() > 0 &&
                            !dueDate.isBefore(invoiceDate)) {
                          Navigator.pop(dialogContext, true);
                        }
                      }),
                    ]),
                  ),
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () async {
                      if (!invoiceHasUnsavedData()) {
                        Navigator.of(dialogContext).pop(false);
                        return;
                      }
                      final shouldDiscard =
                          await _confirmUnsavedDialog(dialogContext);
                      if (!dialogContext.mounted) return;
                      if (shouldDiscard) {
                        Navigator.of(dialogContext).pop(false);
                      }
                    },
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () {
                      if (dueDate.isBefore(invoiceDate)) {
                        _showMessage('تاريخ الاستحقاق لا يسبق تاريخ الفاتورة.');
                      } else if (formKey.currentState!.validate() &&
                          validLines() &&
                          invoiceTotal() > 0) {
                        Navigator.pop(dialogContext, true);
                      } else {
                        _showMessage(
                            'راجع بنود الفاتورة والكميات والتكاليف وعدد اللفات.');
                      }
                    },
                    child: const Text('حفظ الفاتورة'))
              ],
            ),
          ),
        );
      },
    );
    if (save == true && supplier != null) {
      if (_busy) return;
      final duplicate = _invoices.any((item) =>
          item.supplierId == supplier!.id &&
          item.number.trim().toLowerCase() == number.text.trim().toLowerCase());
      if (duplicate) {
        _showMessage('توجد فاتورة للمورد بالرقم نفسه.');
      } else {
        debugPrint(
            'SUPPLIER_INVOICE_TRACE: createInvoice request supplierId=${supplier!.id} invoiceNumber=${number.text.trim()} amount=${invoiceTotal()} date=${invoiceDate.toIso8601String()}');
        await _run(
            () => _repository.createInvoice(
                supplierId: supplier!.id,
                invoiceNumber: number.text.trim(),
                invoiceDate: invoiceDate,
                dueDate: dueDate,
                amount: invoiceTotal(),
                lines: lines.map((line) {
                  final quantity = parseOptionalDecimal(line.quantity.text);
                  final cost = parseOptionalDecimal(line.cost.text);
                  final itemCount = parseOptionalDecimal(line.itemCount.text);

                  if (quantity == null || cost == null) {
                    throw const FormatException(
                        'أدخل كمية وتكلفة صحيحة قبل حفظ الفاتورة.');
                  }

                  if (invoiceType == 'fabric') {
                    final rollCount = int.tryParse(line.rollCount.text.trim());
                    if (rollCount == null || rollCount <= 0) {
                      throw const FormatException(
                          'لكل بند قماش يجب إدخال عدد اللفات بشكل صحيح.');
                    }
                  }

                  final isFabric = invoiceType == 'fabric';
                  final itemCountValue = isFabric ? null : itemCount;

                  return {
                    'inventoryItemId': null,
                    'itemDescription': line.description.text.trim(),
                    'itemType': invoiceType == 'fabric'
                        ? 'Fabric'
                        : invoiceType == 'tools'
                            ? 'UsedTool'
                            : invoiceType == 'assets'
                                ? 'FixedAsset'
                                : 'ImportedProduct',
                    'productType': line.productType.text.trim().isNotEmpty
                        ? line.productType.text.trim()
                        : null,
                    'supplierItemCode': _nullable(line.supplierItemCode.text),
                    'unitCode': invoiceType == 'fabric'
                        ? 'ياردة'
                        : invoiceType == 'tools'
                            ? 'قطعة'
                            : (line.unitCode.text.trim().isNotEmpty
                                ? line.unitCode.text.trim()
                                : 'قطعة'),
                    'quantity': quantity,
                    'itemCount': itemCountValue,
                    'receivedItemCount': itemCountValue,
                    'unitCost': cost,
                    'rollCount': line.rollCount.text.trim().isEmpty
                        ? null
                        : int.tryParse(line.rollCount.text.trim())
                  };
                }).toList(),
                purchaseOrderId: order?.id,
                currencyCode: currency,
                notes: _nullable(notes.text)),
            success: invoiceType == 'assets'
                ? 'تم حفظ فاتورة الأصل وتسجيل الأصل الثابت بنجاح.'
                : 'تم إنشاء فاتورة المورد.');
      }
    }
    for (final controller in [number, notes]) {
      controller.dispose();
    }
    for (final line in lines) {
      line.dispose();
    }
  }

  Future<void> _showInvoiceDetails(SupplierPurchasingInvoice invoice) async {
    try {
      final supplier = _supplierRecord(invoice.supplierId);
      final lines = await _repository.getInvoiceLines(invoice.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          contentPadding: const EdgeInsets.all(18),
          title: Row(
            children: [
              const Icon(Icons.receipt_long_outlined),
              const SizedBox(width: 8),
              Expanded(child: Text('فاتورة مورد')),
            ],
          ),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      border: Border.all(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.8),
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _detailRow('رقم الفاتورة', invoice.number),
                        _detailRow('المورد', supplier?.name ?? 'غير متاح'),
                        _detailRow('رقم الهاتف', supplier?.phone ?? 'غير متاح'),
                        _detailRow('رمز المورد', supplier?.code ?? 'غير متاح'),
                        _detailRow(
                            'تاريخ الفاتورة', _date.format(invoice.date)),
                        _detailRow(
                            'تاريخ الاستحقاق', _date.format(invoice.dueDate)),
                        _detailRow('الحالة', _status(invoice.status)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text('بنود الفاتورة',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 8),
                  if (lines.isEmpty)
                    const Center(child: Text('لا توجد بنود لهذه الفاتورة.'))
                  else ...[
                    for (final line in lines)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    line.itemCode == null
                                        ? line.itemName
                                        : '${line.itemName} (${line.itemCode})',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                                Text(line.total.toStringAsFixed(2),
                                    textAlign: TextAlign.left,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'النوع: ${_resolvedProductType(line.productType, line.itemType)} • الوحدة: ${line.unitCode ?? 'غير محدد'} • الكمية: ${line.quantity} • تكلفة الوحدة: ${line.unitCost.toStringAsFixed(2)} • الإجمالي: ${line.total.toStringAsFixed(2)}${line.rollCount == null ? '' : ' • اللفات: ${line.rollCount}'}',
                            ),
                            if (line.supplierItemCode != null &&
                                line.supplierItemCode!.trim().isNotEmpty)
                              Text('كود المورد: ${line.supplierItemCode}'),
                          ],
                        ),
                      ),
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(
                          vertical: 12, horizontal: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('الإجمالي',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Text(invoice.total.toStringAsFixed(2)),
                        ],
                      ),
                    ),
                    if (invoice.notes != null &&
                        invoice.notes!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text('الملاحظات: ${invoice.notes!}'),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<void> _showReceiptDetails(SupplierPurchasingReceipt receipt) async {
    try {
      final supplier = _supplierRecord(receipt.supplierId);
      final linkedInvoice = _linkedInvoiceForReceipt(receipt);
      final invoiceLines = linkedInvoice == null
          ? <SupplierPurchasingInvoiceLine>[]
          : await _repository.getInvoiceLines(linkedInvoice.id);
      final matching = await _repository.getReceiptMatching(receipt.id);
      String normalizedReceiptLine(String value) => value
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^\u0600-\u06FFa-zA-Z0-9\s]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ');

      SupplierPurchasingInvoiceLine? matchLine(String itemName) {
        final normalizedTarget = normalizedReceiptLine(itemName);
        if (normalizedTarget.isEmpty) return null;

        SupplierPurchasingInvoiceLine? bestMatch;
        int bestScore = 0;

        for (final line in invoiceLines) {
          final normalizedLineName = normalizedReceiptLine(line.itemName);
          if (normalizedLineName.isEmpty) continue;

          if (normalizedLineName == normalizedTarget) return line;

          final containsDirectly =
              normalizedLineName.contains(normalizedTarget) ||
                  normalizedTarget.contains(normalizedLineName);
          if (!containsDirectly) continue;

          final score = normalizedLineName.length + normalizedTarget.length;
          if (score > bestScore) {
            bestScore = score;
            bestMatch = line;
          }
        }

        return bestMatch;
      }

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          contentPadding: const EdgeInsets.all(18),
          title: Row(
            children: [
              const Icon(Icons.inventory_2_outlined),
              const SizedBox(width: 8),
              Expanded(child: Text('تفاصيل الاستلام')),
            ],
          ),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      border: Border.all(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.8),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _detailRow('رقم الاستلام', receipt.number),
                        _detailRow('المورد', supplier?.name ?? 'غير متاح'),
                        _detailRow('رقم الهاتف', supplier?.phone ?? 'غير متاح'),
                        _detailRow('رمز المورد', supplier?.code ?? 'غير متاح'),
                        _detailRow('رقم الفاتورة',
                            linkedInvoice?.number ?? 'غير مرتبط'),
                        _detailRow(
                            'تاريخ الفاتورة',
                            linkedInvoice == null
                                ? 'غير متاح'
                                : _date.format(linkedInvoice.date)),
                        _detailRow(
                            'تاريخ الاستلام', _date.format(receipt.date)),
                        if (receipt.purchaseOrderId != null)
                          _detailRow('أمر الشراء',
                              _purchaseOrderNumber(receipt.purchaseOrderId!)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text('البنود المستلمة',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 8),
                  if (matching.items.isEmpty)
                    const Center(child: Text('لا توجد بنود في هذا الاستلام.'))
                  else ...[
                    for (final item in matching.items)
                      () {
                        final matchedLine = matchLine(item.itemName);
                        final productType = _resolvedProductType(
                            matchedLine?.productType,
                            matchedLine?.itemType ?? 'ImportedProduct');
                        final unitCode = matchedLine?.unitCode ?? 'غير محدد';
                        final itemQuantity =
                            matchedLine?.quantity ?? item.quantity;
                        final unitCost = matchedLine?.unitCost ?? item.unitCost;
                        final lineTotal = itemQuantity * unitCost;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  Theme.of(context).colorScheme.outlineVariant,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                      child: Text(item.itemName,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                  Text(lineTotal.toStringAsFixed(2),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                  'النوع: $productType • الوحدة: $unitCode • الكمية: $itemQuantity • تكلفة الوحدة: ${unitCost.toStringAsFixed(2)} • الإجمالي: ${lineTotal.toStringAsFixed(2)}'),
                              if (matchedLine?.supplierItemCode != null &&
                                  matchedLine!.supplierItemCode!
                                      .trim()
                                      .isNotEmpty)
                                Text(
                                    'كود المورد: ${matchedLine.supplierItemCode}'),
                            ],
                          ),
                        );
                      }(),
                    if (matching.differences.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Align(
                        alignment: Alignment.centerRight,
                        child: Text('فروقات المطابقة',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 6),
                      for (final difference in matching.differences)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Theme.of(context)
                                  .colorScheme
                                  .error
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                              '${_differenceType(difference.type)}  •  ${_differenceDetails(difference)}'),
                        ),
                    ],
                    if (receipt.notes != null &&
                        receipt.notes!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text('الملاحظات: ${receipt.notes!}'),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 120,
              child: Text('$label:',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            Expanded(child: Text(value)),
          ],
        ),
      );

  SupplierPurchasingSupplier? _supplierRecord(int supplierId) {
    for (final supplier in _suppliers) {
      if (supplier.id == supplierId) return supplier;
    }
    return null;
  }

  SupplierPurchasingInvoice? _linkedInvoiceForReceipt(
      SupplierPurchasingReceipt receipt) {
    if (receipt.purchaseOrderId == null) {
      return null;
    }
    for (final invoice in _invoices) {
      if (invoice.supplierId == receipt.supplierId &&
          invoice.purchaseOrderId == receipt.purchaseOrderId) {
        return invoice;
      }
    }
    return null;
  }

  String _purchaseOrderNumber(int purchaseOrderId) {
    for (final order in _orders) {
      if (order.id == purchaseOrderId) return order.number;
    }
    return 'غير متاح';
  }

  Future<void> _createPayment() async {
    await _loadOperationalReferences();
    if (!mounted || _suppliers.isEmpty || _cashAccounts.isEmpty) {
      return _showMessage('بيانات الموردين أو الحسابات النقدية غير متاحة.');
    }
    final formKey = GlobalKey<FormState>();
    final amount = TextEditingController();
    final method = TextEditingController();
    final reference = TextEditingController();
    final notes = TextEditingController();
    SupplierPurchasingSupplier? supplier;
    SupplierPurchasingInvoice? invoice;
    SupplierPurchasingCashAccount? account;
    DateTime paymentDate = DateTime.now();
    int kind = 0;
    final save = await showDialog<bool>(
        context: context,
        builder: (dialogContext) =>
            StatefulBuilder(builder: (context, setDialogState) {
              final invoices = _invoices
                  .where((item) =>
                      item.supplierId == supplier?.id &&
                      item.outstanding > 0 &&
                      item.status != 'Reversed')
                  .toList();
              return AlertDialog(
                  title: const Text('دفعة مورد جديدة'),
                  content: SizedBox(
                      width: 520,
                      child: Form(
                          key: formKey,
                          child: SingleChildScrollView(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                DropdownButtonFormField<
                                        SupplierPurchasingSupplier>(
                                    initialValue: supplier,
                                    decoration: const InputDecoration(
                                        labelText: 'المورد'),
                                    items: _suppliers
                                        .map((item) => DropdownMenuItem(
                                            value: item,
                                            child: Text(
                                                '${item.name} (${item.code})')))
                                        .toList(),
                                    onChanged: (value) => setDialogState(() {
                                          supplier = value;
                                          invoice = null;
                                        }),
                                    validator: (value) =>
                                        value == null ? 'اختر المورد.' : null),
                                const SizedBox(height: 10),
                                DropdownButtonFormField<int>(
                                    initialValue: kind,
                                    decoration: const InputDecoration(
                                        labelText: 'نوع الدفعة'),
                                    items: const [
                                      DropdownMenuItem(
                                          value: 0, child: Text('دفعة فورية')),
                                      DropdownMenuItem(
                                          value: 1, child: Text('دفعة لاحقة')),
                                      DropdownMenuItem(
                                          value: 2, child: Text('دفعة مقدمة'))
                                    ],
                                    onChanged: (value) => setDialogState(() {
                                          kind = value ?? 0;
                                          if (kind == 2) invoice = null;
                                        })),
                                const SizedBox(height: 10),
                                if (kind != 2)
                                  DropdownButtonFormField<
                                          SupplierPurchasingInvoice>(
                                      key: ValueKey(
                                          'payment-invoice-${supplier?.id}-$kind'),
                                      initialValue: invoice,
                                      decoration: const InputDecoration(
                                          labelText: 'الفاتورة'),
                                      items: invoices
                                          .map((item) => DropdownMenuItem(
                                              value: item,
                                              child: Text(
                                                  '${item.number} - المتبقي ${item.outstanding.toStringAsFixed(2)}')))
                                          .toList(),
                                      onChanged: (value) =>
                                          setDialogState(() => invoice = value),
                                      validator: (value) => value == null
                                          ? 'اختر الفاتورة.'
                                          : null),
                                _field(amount, 'المبلغ',
                                    required: true, number: true),
                                DropdownButtonFormField<
                                        SupplierPurchasingCashAccount>(
                                    initialValue: account,
                                    decoration: const InputDecoration(
                                        labelText: 'الحساب النقدي'),
                                    items: _cashAccounts
                                        .map((item) => DropdownMenuItem(
                                            value: item,
                                            child: Text(
                                                '${item.name} - الرصيد ${item.balance.toStringAsFixed(2)} ${item.currency}')))
                                        .toList(),
                                    onChanged: (value) =>
                                        setDialogState(() => account = value),
                                    validator: (value) => value == null
                                        ? 'اختر الحساب النقدي.'
                                        : null),
                                _field(method, 'طريقة الدفع', required: true),
                                _field(reference, 'الرقم المرجعي',
                                    required: true),
                                _dateRow('تاريخ الدفعة', paymentDate, () async {
                                  final value = await _pickDate(paymentDate);
                                  if (value != null) {
                                    setDialogState(() => paymentDate = value);
                                  }
                                }),
                                _field(notes, 'الملاحظات', last: true,
                                    onSubmitted: () {
                                  final value =
                                      double.tryParse(amount.text.trim());
                                  if (formKey.currentState!.validate() &&
                                      value != null &&
                                      value > 0 &&
                                      (invoice == null ||
                                          value <= invoice!.outstanding) &&
                                      (account == null ||
                                          value <= account!.balance)) {
                                    Navigator.pop(dialogContext, true);
                                  }
                                }),
                              ])))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () {
                          final value = double.tryParse(amount.text.trim());
                          if (!formKey.currentState!.validate() ||
                              value == null ||
                              value <= 0) {
                            return;
                          }
                          if (invoice != null && value > invoice!.outstanding) {
                            _showMessage('المبلغ يتجاوز المتبقي على الفاتورة.');
                            return;
                          }
                          if (account != null && value > account!.balance) {
                            _showMessage('المبلغ يتجاوز رصيد الحساب النقدي.');
                            return;
                          }
                          Navigator.pop(dialogContext, true);
                        },
                        child: const Text('حفظ الدفعة'))
                  ]);
            }));
    if (save == true && supplier != null && account != null) {
      final duplicate = _payments.any((item) =>
          item.reference?.trim().toLowerCase() ==
          reference.text.trim().toLowerCase());
      if (duplicate) {
        _showMessage('توجد دفعة بالرقم المرجعي نفسه.');
      } else {
        await _run(
            () => _repository.createPayment(
                supplierId: supplier!.id,
                amount: double.parse(amount.text.trim()),
                paymentDate: paymentDate,
                cashAccountId: account!.id,
                paymentKind: kind,
                paymentMethod: method.text.trim(),
                referenceNumber: reference.text.trim(),
                supplierInvoiceId: invoice?.id,
                currencyCode: account!.currency,
                notes: _nullable(notes.text)),
            success: 'تم إنشاء دفعة المورد وتحديث الأرصدة.');
      }
    }
    for (final controller in [amount, method, reference, notes]) {
      controller.dispose();
    }
  }

  Future<void> _manageAllocations(SupplierPurchasingPayment payment) async {
    final allocations =
        await _repository.getSupplierAllocations(payment.supplierId);
    if (!mounted) return;
    final paymentAllocations =
        allocations.where((item) => item.paymentId == payment.id).toList();
    final allocated =
        paymentAllocations.fold<double>(0, (sum, item) => sum + item.amount);
    final unallocated = payment.amount - allocated;
    final action = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: Text('تخصيصات ${payment.number}'),
              content: SizedBox(
                  width: 520,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(
                        title: const Text('الرصيد غير المخصص'),
                        trailing: Text(unallocated.toStringAsFixed(2))),
                    if (paymentAllocations.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لا توجد تخصيصات لهذه الدفعة.')),
                    ...paymentAllocations.map((item) => ListTile(
                        title: Text('فاتورة ${_invoiceNumber(item.invoiceId)}'),
                        subtitle: Text(item.amount.toStringAsFixed(2)),
                        trailing: _canReverse
                            ? IconButton(
                                tooltip: 'عكس التخصيص',
                                icon: const Icon(Icons.undo),
                                onPressed: () => Navigator.pop(
                                    dialogContext, 'reverse:${item.id}'))
                            : null))
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('إغلاق')),
                if (unallocated > 0)
                  FilledButton.icon(
                      onPressed: () => Navigator.pop(dialogContext, 'add'),
                      icon: const Icon(Icons.add_link),
                      label: const Text('تخصيص جديد'))
              ],
            ));
    if (action == 'add') await _createAllocation(payment, unallocated);
    if (action?.startsWith('reverse:') == true) {
      await _reverseFinancial('Allocation', int.parse(action!.split(':').last));
    }
  }

  Future<void> _createAllocation(
      SupplierPurchasingPayment payment, double unallocated) async {
    await _loadOperationalReferences();
    if (!mounted) return;
    final candidates = _invoices
        .where((item) =>
            item.supplierId == payment.supplierId &&
            item.outstanding > 0 &&
            item.status != 'Reversed')
        .toList();
    if (candidates.isEmpty) {
      return _showMessage('لا توجد فواتير مفتوحة لهذا المورد.');
    }
    SupplierPurchasingInvoice? invoice;
    final amount = TextEditingController();
    final reference = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final save = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('تخصيص دفعة'),
              content: SizedBox(
                  width: 460,
                  child: Form(
                      key: formKey,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(
                            'الرصيد غير المخصص: ${unallocated.toStringAsFixed(2)}'),
                        DropdownButtonFormField<SupplierPurchasingInvoice>(
                            initialValue: invoice,
                            decoration:
                                const InputDecoration(labelText: 'الفاتورة'),
                            items: candidates
                                .map((item) => DropdownMenuItem(
                                    value: item,
                                    child: Text(
                                        '${item.number} - ${item.outstanding.toStringAsFixed(2)}')))
                                .toList(),
                            onChanged: (value) => invoice = value,
                            validator: (value) =>
                                value == null ? 'اختر الفاتورة.' : null),
                        _field(amount, 'مبلغ التخصيص',
                            required: true, number: true),
                        _field(reference, 'الرقم المرجعي',
                            required: true, last: true, onSubmitted: () {
                          final value = double.tryParse(amount.text.trim());
                          if (formKey.currentState!.validate() &&
                              value != null &&
                              value > 0 &&
                              value <= unallocated &&
                              invoice != null &&
                              value <= invoice!.outstanding) {
                            Navigator.pop(dialogContext, true);
                          }
                        }),
                      ]))),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('إلغاء')),
                FilledButton(
                    onPressed: () {
                      final value = double.tryParse(amount.text.trim());
                      if (!formKey.currentState!.validate() ||
                          value == null ||
                          value <= 0 ||
                          value > unallocated ||
                          (invoice != null && value > invoice!.outstanding)) {
                        _showMessage('مبلغ التخصيص يتجاوز الرصيد المتاح.');
                        return;
                      }
                      Navigator.pop(dialogContext, true);
                    },
                    child: const Text('حفظ التخصيص'))
              ],
            ));
    if (save == true && invoice != null) {
      await _run(
          () => _repository.createAllocation(
              paymentId: payment.id,
              invoiceId: invoice!.id,
              amount: double.parse(amount.text.trim()),
              referenceNumber: reference.text.trim()),
          success: 'تم تخصيص الدفعة على الفاتورة.');
    }
    amount.dispose();
    reference.dispose();
  }

  Future<void> _createReceipt() async {
    await _loadOperationalReferences();
    if (!mounted) return;
    final formKey = GlobalKey<FormState>();
    final number = TextEditingController();
    final notes = TextEditingController();
    final lines = <_ReceiptDraftLine>[];
    SupplierPurchasingSupplier? supplier;
    SupplierPurchasingOrder? order;
    SupplierPurchasingInvoice? invoice;
    List<SupplierPurchasingInvoiceLine> invoiceLines = const [];
    final initialReceiptDate = DateTime.now();
    DateTime receiptDate = initialReceiptDate;
    ModalRoute<bool>? receiptRoute;
    final save = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        receiptRoute = ModalRoute.of<bool>(dialogContext);
        bool receiptHasUnsavedData() {
          if (supplier != null ||
              order != null ||
              invoice != null ||
              number.text.trim().isNotEmpty ||
              notes.text.trim().isNotEmpty ||
              !receiptDate.isAtSameMomentAs(initialReceiptDate)) {
            return true;
          }
          for (final line in lines) {
            if (line.description.text.trim().isNotEmpty ||
                line.quantity.text.trim().isNotEmpty ||
                line.cost.text.trim().isNotEmpty ||
                line.productType.text.trim().isNotEmpty ||
                line.unitCode.text.trim().isNotEmpty ||
                line.itemCount.text.trim().isNotEmpty ||
                line.rollCount.text.trim().isNotEmpty ||
                line.invoiceLine != null) {
              return true;
            }
          }
          return false;
        }

        Future<void> closeWithGuard() async {
          if (!receiptHasUnsavedData()) {
            if (Navigator.of(dialogContext).mounted) {
              Navigator.of(dialogContext).pop(false);
            }
            return;
          }

          final shouldDiscard = await _confirmUnsavedDialog(dialogContext);
          if (shouldDiscard &&
              dialogContext.mounted &&
              receiptRoute?.isCurrent == true) {
            Navigator.of(dialogContext).pop(false);
          }
        }

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            await closeWithGuard();
          },
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Text('استلام بضاعة جديد'),
                content: SizedBox(
                  width: 680,
                  child: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_suppliers.isEmpty)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(10),
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              child: Text(
                                'تنبيه: لا يمكن حفظ الاستلام قبل توفر ${[
                                  if (_suppliers.isEmpty) 'الموردين',
                                ].join(' و')}.',
                                textAlign: TextAlign.right,
                              ),
                            ),
                          DropdownButtonFormField<SupplierPurchasingSupplier>(
                            initialValue: supplier,
                            decoration: const InputDecoration(
                              labelText: 'المورد',
                            ),
                            items: _suppliers
                                .map((item) => DropdownMenuItem(
                                    value: item,
                                    child: Text('${item.name} (${item.code})')))
                                .toList(),
                            onChanged: (value) => setDialogState(() {
                              supplier = value;
                              order = null;
                              invoice = null;
                              invoiceLines = const [];
                              for (final line in lines) {
                                line.invoiceLine = null;
                              }
                            }),
                            validator: (value) =>
                                value == null ? 'اختر المورد.' : null,
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<SupplierPurchasingOrder?>(
                            key: ValueKey('receipt-order-${supplier?.id}'),
                            initialValue: order,
                            decoration: const InputDecoration(
                              labelText: 'أمر الشراء (اختياري)',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: null,
                                child: Text('استلام مباشر دون أمر شراء'),
                              ),
                              ..._orders
                                  .where(
                                    (item) => item.supplierId == supplier?.id,
                                  )
                                  .map((item) => DropdownMenuItem(
                                        value: item,
                                        child: Text(item.number),
                                      ))
                            ],
                            onChanged: (value) => setDialogState(() {
                              order = value;
                              invoice = null;
                              invoiceLines = const [];
                              for (final line in lines) {
                                line.invoiceLine = null;
                              }
                            }),
                          ),
                          const SizedBox(height: 10),
                          Autocomplete<SupplierPurchasingInvoice>(
                            key: ValueKey(
                              'receipt-invoice-${supplier?.id}-${order?.id}-${invoice?.id ?? 0}',
                            ),
                            initialValue: TextEditingValue(
                              text: invoice?.number ?? '',
                            ),
                            displayStringForOption: (item) =>
                                '${item.number} - ${_supplierName(item.supplierId)}',
                            optionsBuilder: (value) {
                              final query = value.text.trim().toLowerCase();
                              return _invoices.where((item) =>
                                  item.supplierId == supplier?.id &&
                                  item.purchaseOrderId == order?.id &&
                                  item.status != 'Reversed' &&
                                  (query.isEmpty ||
                                      item.number
                                          .toLowerCase()
                                          .contains(query)));
                            },
                            onSelected: (value) async {
                              setDialogState(() {
                                invoice = value;
                                invoiceLines = const [];
                                lines.clear();
                              });
                              final loaded =
                                  await _repository.getInvoiceLines(value.id);
                              if (!dialogContext.mounted ||
                                  receiptRoute?.isCurrent != true) {
                                return;
                              }
                              setDialogState(() {
                                invoiceLines = loaded
                                    .where((line) => line.status == 'Posted')
                                    .toList();
                                lines.clear();
                                for (final invoiceLine in invoiceLines) {
                                  final draft = _ReceiptDraftLine();
                                  draft.invoiceLine = invoiceLine;
                                  draft.description.text = invoiceLine.itemName;
                                  draft.productType.text = invoiceLine
                                              .productType
                                              ?.trim()
                                              .isNotEmpty ==
                                          true
                                      ? invoiceLine.productType!
                                      : invoiceLine.itemType;
                                  draft.unitCode.text = invoiceLine.unitCode ??
                                      _defaultUnitForType(invoiceLine.itemType);
                                  draft.quantity.text =
                                      invoiceLine.quantity.toString();
                                  draft.cost.text =
                                      invoiceLine.unitCost.toString();
                                  draft.itemCount.text =
                                      (invoiceLine.itemCount ??
                                              invoiceLine.quantity)
                                          .toString();
                                  lines.add(draft);
                                }
                              });
                            },
                            fieldViewBuilder:
                                (context, controller, focusNode, onSubmitted) =>
                                    TextFormField(
                              controller: controller,
                              focusNode: focusNode,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'رقم فاتورة المورد (اختياري)',
                                hintText: 'اكتب رقم الفاتورة للبحث',
                              ),
                              onFieldSubmitted: (_) => onSubmitted(),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: invoice == null
                                  ? null
                                  : () => setDialogState(() {
                                        invoice = null;
                                        invoiceLines = const [];
                                        for (final line in lines) {
                                          line.invoiceLine = null;
                                        }
                                      }),
                              icon: const Icon(Icons.link_off),
                              label: const Text('استلام دون ربط بفاتورة'),
                            ),
                          ),
                          _field(number, 'رقم الاستلام', required: true),
                          _dateRow('تاريخ الاستلام', receiptDate, () async {
                            final value = await _pickDate(receiptDate);
                            if (value != null &&
                                dialogContext.mounted &&
                                receiptRoute?.isCurrent == true) {
                              setDialogState(() => receiptDate = value);
                            }
                          }),
                          const Divider(),
                          for (var index = 0; index < lines.length; index++)
                            _receiptLine(
                              lines[index],
                              index,
                              invoiceLines,
                              () => setDialogState(() {}),
                              () => setDialogState(() {
                                lines.removeAt(index);
                              }),
                            ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => setDialogState(
                                  () => lines.add(_ReceiptDraftLine())),
                              icon: const Icon(Icons.add),
                              label: const Text('إضافة صنف'),
                            ),
                          ),
                          _field(notes, 'الملاحظات', last: true,
                              onSubmitted: () {
                            if (formKey.currentState!.validate() &&
                                lines.isNotEmpty &&
                                lines.every((line) =>
                                    line.description.text.trim().isNotEmpty &&
                                    (invoice == null ||
                                        line.invoiceLine != null) &&
                                    (double.tryParse(line.quantity.text) ?? 0) >
                                        0 &&
                                    (double.tryParse(line.cost.text) ?? 0) >
                                        0 &&
                                    ((line.itemType ?? '') != 'Fabric' ||
                                        (int.tryParse(line.rollCount.text
                                                    .trim()) ??
                                                0) >
                                            0))) {
                              Navigator.pop(dialogContext, true);
                            }
                          }),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () async {
                      if (!receiptHasUnsavedData()) {
                        Navigator.of(dialogContext).pop(false);
                        return;
                      }
                      final shouldDiscard =
                          await _confirmUnsavedDialog(dialogContext);
                      if (shouldDiscard &&
                          dialogContext.mounted &&
                          receiptRoute?.isCurrent == true) {
                        Navigator.of(dialogContext).pop(false);
                      }
                    },
                    child: const Text('إلغاء'),
                  ),
                  FilledButton(
                    onPressed: () {
                      if (!formKey.currentState!.validate() ||
                          lines.isEmpty ||
                          lines.any((line) =>
                              line.description.text.trim().isEmpty ||
                              (invoice != null && line.invoiceLine == null) ||
                              (double.tryParse(line.quantity.text) ?? 0) <= 0 ||
                              (double.tryParse(line.cost.text) ?? 0) <= 0 ||
                              ((line.itemType ?? '') == 'Fabric' &&
                                  (int.tryParse(line.rollCount.text.trim()) ??
                                          0) <=
                                      0))) {
                        _showMessage(
                          'راجع البنود والربط بالفاتورة والكميات والتكاليف وعدد اللفات للقماش.',
                        );
                        return;
                      }
                      Navigator.pop(dialogContext, true);
                    },
                    child: const Text('حفظ الاستلام'),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
    try {
      if (mounted && save == true && supplier != null) {
        final duplicate = _receipts.any((item) =>
            item.number.trim().toLowerCase() ==
            number.text.trim().toLowerCase());
        if (duplicate) {
          _showMessage('يوجد استلام بالرقم نفسه.');
        } else {
          final draftLines = lines
              .where((line) => line.description.text.trim().isNotEmpty)
              .toList();
          if (draftLines.isEmpty) {
            _showMessage('لا توجد بنود صالحة لإرسالها في الاستلام.');
            return;
          }
          await _run(
              () => _repository.createReceipt(
                  supplierId: supplier!.id,
                  purchaseOrderId: order?.id,
                  warehouseId: null,
                  receiptNumber: number.text.trim(),
                  receiptDate: receiptDate,
                  notes: _nullable(notes.text),
                  items: draftLines
                      .map((line) => {
                            'inventoryItemId': null,
                            'itemDescription': line.description.text.trim(),
                            'itemType': line.itemType ??
                                (line.invoiceLine?.itemType ??
                                    'ImportedProduct'),
                            'productType':
                                line.productType.text.trim().isNotEmpty
                                    ? line.productType.text.trim()
                                    : line.invoiceLine?.productType,
                            'unitCode': line.unitCode.text.trim().isNotEmpty
                                ? line.unitCode.text.trim()
                                : (line.invoiceLine?.unitCode ??
                                    _defaultUnitForType(line.itemType ??
                                        line.invoiceLine?.itemType ??
                                        'ImportedProduct')),
                            'quantity': double.parse(line.quantity.text),
                            'itemCount': double.parse(
                                line.itemCount.text.trim().isNotEmpty
                                    ? line.itemCount.text.trim()
                                    : (line.invoiceLine?.itemCount ??
                                            line.quantity.text)
                                        .toString()),
                            'receivedItemCount': double.parse(
                                line.itemCount.text.trim().isNotEmpty
                                    ? line.itemCount.text.trim()
                                    : (line.invoiceLine?.receivedItemCount ??
                                            line.invoiceLine?.itemCount ??
                                            line.quantity.text)
                                        .toString()),
                            'unitCost': double.parse(line.cost.text),
                            'supplierInvoiceLineId': line.invoiceLine?.id,
                            'rollCount': line.rollCount.text.trim().isEmpty
                                ? line.invoiceLine?.rollCount
                                : int.parse(line.rollCount.text.trim()),
                            'rollCode': _nullable(line.rollCode.text)
                          })
                      .toList()),
              success: 'تم تأكيد الاستلام وتسجيل فروقات المقارنة.');
        }
      }
    } finally {
      await receiptRoute?.completed;
      number.dispose();
      notes.dispose();
      for (final line in lines) {
        line.dispose();
      }
    }
  }

  Future<void> _reverseFinancial(String type, int id) async {
    final reason = await _reasonDialog('سبب عكس العملية');
    if (reason == null) return;
    await _run(
        () => _repository.reverseFinancial(
            documentType: type, documentId: id, reason: reason),
        success: 'تم إرسال طلب العكس بنجاح.');
  }

  Future<void> _reverseReceipt(int id) async {
    final reason = await _reasonDialog('سبب عكس الاستلام');
    if (reason == null) return;
    await _run(() => _repository.reverseReceipt(receiptId: id, reason: reason),
        success: 'تم عكس الاستلام بنجاح.');
  }

  Future<void> _showMatching(int id) async {
    try {
      final matching = await _repository.getReceiptMatching(id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text('مطابقة ${matching.receipt.number}'),
          content: SizedBox(
            width: 420,
            child: ListView(
              shrinkWrap: true,
              children: matching.items
                  .map((item) => ListTile(
                        title: Text(item.itemName),
                        subtitle: Text(
                            'الكمية ${item.quantity}  •  تكلفة الوحدة ${item.unitCost}'),
                      ))
                  .toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (matching.differences.isNotEmpty && mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('فروقات المطابقة'),
            content: SizedBox(
              width: 520,
              child: ListView(
                shrinkWrap: true,
                children: matching.differences
                    .map((difference) => ListTile(
                          leading: const Icon(Icons.warning_amber),
                          title: Text(_differenceType(difference.type)),
                          subtitle: Text(_differenceDetails(difference)),
                        ))
                    .toList(),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('إغلاق'))
            ],
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Widget _field(TextEditingController controller, String label,
      {bool required = false,
      bool number = false,
      bool email = false,
      bool autofocus = false,
      bool last = false,
      int? maxLength,
      VoidCallback? onSubmitted}) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextFormField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : email
                ? TextInputType.emailAddress
                : TextInputType.text,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        maxLength: maxLength,
        decoration: InputDecoration(labelText: label),
        onFieldSubmitted:
            last && onSubmitted != null ? (_) => onSubmitted() : null,
        validator: (value) {
          final text = value?.trim() ?? '';
          if (required && text.isEmpty) return 'هذا الحقل مطلوب.';
          if (number &&
              text.isNotEmpty &&
              (double.tryParse(text) == null || double.parse(text) <= 0)) {
            return 'أدخل رقمًا أكبر من صفر.';
          }
          if (email &&
              text.isNotEmpty &&
              !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text)) {
            return 'أدخل بريدًا إلكترونيًا صحيحًا.';
          }
          return null;
        },
      ),
    );
  }

  Widget _dateRow(String label, DateTime value, VoidCallback onPressed) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(_date.format(value)),
        trailing: IconButton(
            onPressed: onPressed,
            tooltip: 'اختيار التاريخ',
            icon: const Icon(Icons.calendar_month)),
      );

  Widget _receiptLine(
          _ReceiptDraftLine line,
          int index,
          List<SupplierPurchasingInvoiceLine> invoiceLines,
          VoidCallback onChanged,
          VoidCallback onRemove) =>
      Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(children: [
            Row(children: [
              Expanded(child: Text('البند ${index + 1}')),
              IconButton(
                  onPressed: onRemove,
                  tooltip: 'حذف البند',
                  icon: const Icon(Icons.delete_outline))
            ]),
            if (invoiceLines.isNotEmpty)
              DropdownButtonFormField<SupplierPurchasingInvoiceLine>(
                initialValue: line.invoiceLine,
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'بند فاتورة المورد'),
                items: invoiceLines
                    .map((invoiceLine) => DropdownMenuItem(
                        value: invoiceLine,
                        child: Text(
                            '${invoiceLine.itemName} - ${invoiceLine.quantity} × ${invoiceLine.unitCost}')))
                    .toList(),
                onChanged: (value) {
                  line.invoiceLine = value;
                  if (value != null) {
                    line.description.text = value.itemName;
                    line.productType.text = value.productType ?? value.itemType;
                    line.unitCode.text =
                        value.unitCode ?? _defaultUnitForType(value.itemType);
                    line.quantity.text = value.quantity.toString();
                    line.cost.text = value.unitCost.toString();
                    line.itemCount.text =
                        (value.itemCount ?? value.quantity).toString();
                    line.rollCount.text = value.rollCount?.toString() ?? '';
                  }
                  onChanged();
                },
                validator: (value) => value == null
                    ? 'اختر بند الفاتورة المرتبط بالاستلام.'
                    : null,
              ),
            TextFormField(
              controller: line.description,
              textInputAction: TextInputAction.next,
              decoration:
                  const InputDecoration(labelText: 'وصف البضاعة المستلمة'),
              onChanged: (_) => onChanged(),
              validator: (value) =>
                  value?.trim().isEmpty ?? true ? 'أدخل وصف البضاعة.' : null,
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: TextFormField(
                controller: line.productType,
                decoration: const InputDecoration(labelText: 'نوع المنتج'),
                onChanged: (_) => onChanged(),
              )),
              const SizedBox(width: 10),
              Expanded(
                  child: TextFormField(
                controller: line.unitCode,
                decoration: const InputDecoration(labelText: 'الوحدة'),
                onChanged: (_) => onChanged(),
              )),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: _field(line.quantity, 'الكمية المستلمة',
                      required: true, number: true)),
              const SizedBox(width: 10),
              Expanded(
                  child: _field(line.cost, 'تكلفة الوحدة المستلمة',
                      required: true, number: true)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: TextFormField(
                controller: line.itemCount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'العدد المستلم'),
                onChanged: (_) => onChanged(),
                validator: (value) =>
                    (double.tryParse(value?.trim() ?? '') ?? 0) <= 0
                        ? 'أدخل عددًا صحيحًا.'
                        : null,
              )),
              const SizedBox(width: 10),
              Expanded(
                  child: TextFormField(
                controller: line.rollCount,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'عدد اللفات (للقماش)'),
                validator: (value) {
                  if ((line.itemType ?? '') != 'Fabric') return null;
                  final parsed = int.tryParse(value?.trim() ?? '') ?? 0;
                  return parsed > 0 ? null : 'أدخل عدد لفات صحيحًا.';
                },
              )),
            ]),
            _field(line.rollCode, 'رمز اللفة (عند استلام القماش)'),
          ]),
        ),
      );

  Widget _invoiceLine(_InvoiceDraftLine line, int index, String invoiceType,
      VoidCallback? onRemove, VoidCallback onChanged) {
    final isFabric = invoiceType == 'fabric';
    final isTools = invoiceType == 'tools';
    final isAssets = invoiceType == 'assets';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text('البند ${index + 1}')),
                IconButton(
                  onPressed: onRemove,
                  tooltip: 'حذف البند',
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            if (isFabric) ...[
              TextFormField(
                controller: line.description,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'نوع القماش'),
                onChanged: (_) => onChanged(),
                validator: (value) =>
                    value?.trim().isEmpty ?? true ? 'أدخل نوع القماش.' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: line.supplierItemCode,
                textInputAction: TextInputAction.next,
                decoration:
                    const InputDecoration(labelText: 'كود المورد (اختياري)'),
                onChanged: (_) => onChanged(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: line.quantity,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'الكمية'),
                      onChanged: (_) => onChanged(),
                      validator: (value) =>
                          (double.tryParse(value?.trim() ?? '') ?? 0) <= 0
                              ? 'أدخل كمية صحيحة.'
                              : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: line.cost,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.next,
                      decoration:
                          const InputDecoration(labelText: 'تكلفة الوحدة'),
                      onChanged: (_) => onChanged(),
                      validator: (value) =>
                          (double.tryParse(value?.trim() ?? '') ?? 0) <= 0
                              ? 'أدخل تكلفة صحيحة.'
                              : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: line.rollCount,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                decoration:
                    const InputDecoration(labelText: 'عدد اللفات (اختياري)'),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return null;
                  return (int.tryParse(text) ?? 0) <= 0
                      ? 'أدخل عدد لفات صحيحًا.'
                      : null;
                },
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: line.description,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: isAssets ? 'اسم الأصل' : 'اسم المنتج',
                      ),
                      onChanged: (_) => onChanged(),
                      validator: (value) =>
                          value?.trim().isEmpty ?? true ? 'أدخل الاسم.' : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: line.productType,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: isAssets
                            ? 'تصنيف الأصل'
                            : isTools
                                ? 'نوع الأداة'
                                : 'نوع المنتج',
                      ),
                      onChanged: (_) => onChanged(),
                      validator: (value) => (value?.trim().isEmpty ?? true)
                          ? 'الحقل مطلوب.'
                          : null,
                    ),
                  ),
                ],
              ),
              if (!isAssets) ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: line.unitCode,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'الوحدة'),
                  onChanged: (_) => onChanged(),
                  validator: (value) =>
                      (value?.trim().isEmpty ?? true) ? 'أدخل الوحدة.' : null,
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: line.quantity,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'الكمية'),
                      onChanged: (_) => onChanged(),
                      validator: (value) =>
                          (double.tryParse(value?.trim() ?? '') ?? 0) <= 0
                              ? 'أدخل كمية صحيحة.'
                              : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: line.cost,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.next,
                      decoration:
                          const InputDecoration(labelText: 'تكلفة الوحدة'),
                      onChanged: (_) => onChanged(),
                      validator: (value) =>
                          (double.tryParse(value?.trim() ?? '') ?? 0) <= 0
                              ? 'أدخل تكلفة صحيحة.'
                              : null,
                    ),
                  ),
                ],
              ),
              if (!isAssets) ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: line.itemCount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'العدد'),
                  onChanged: (_) => onChanged(),
                  validator: (value) =>
                      (double.tryParse(value?.trim() ?? '') ?? 0) <= 0
                          ? 'أدخل عددًا صحيحًا.'
                          : null,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  bool _isApprovedImportedUnit(String value) =>
      const {'حبة', 'قطعة', 'متر', 'ياردة'}.contains(value.trim());

  String _defaultUnitForType(String? itemType) =>
      switch ((itemType ?? '').trim()) {
        'Fabric' => 'ياردة',
        'UsedTool' => 'قطعة',
        _ => 'حبة',
      };

  String _resolvedProductType(String? productType, String fallbackType) {
    final raw = productType?.trim();
    if (raw != null &&
        raw.isNotEmpty &&
        raw != 'Fabric' &&
        raw != 'UsedTool' &&
        raw != 'ImportedProduct') {
      return raw;
    }

    final fallback = fallbackType.trim();
    if (fallback.isNotEmpty &&
        fallback != 'Fabric' &&
        fallback != 'UsedTool' &&
        fallback != 'ImportedProduct') {
      return fallback;
    }

    return 'غير محدد';
  }

  Future<DateTime?> _pickDate(DateTime initial) => showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3650)));

  String _supplierName(int supplierId) {
    for (final supplier in _suppliers) {
      if (supplier.id == supplierId) return supplier.name;
    }
    return 'مورد غير متاح';
  }

  String _invoiceNumber(int invoiceId) {
    for (final invoice in _invoices) {
      if (invoice.id == invoiceId) return invoice.number;
    }
    return 'غير متاحة';
  }

  String _differenceType(String value) => switch (value) {
        'PurchaseOrderItemMissing' => 'الصنف غير موجود في أمر الشراء',
        'PurchaseOrderQuantityVariance' => 'فرق في الكمية',
        'PurchaseOrderCostVariance' => 'فرق في تكلفة الوحدة',
        'SupplierInvoiceLineMissing' => 'بند الفاتورة غير موجود',
        'SupplierInvoiceVariance' => 'فرق كمية أو تكلفة مع فاتورة المورد',
        'SupplierInvoiceQuantityVariance' => 'فرق كمية مع الفاتورة',
        'SupplierInvoiceCostVariance' => 'فرق تكلفة مع الفاتورة',
        _ => 'فرق في المطابقة'
      };

  String _differenceDetails(SupplierPurchasingDifference difference) {
    final parts = <String>[];
    if (difference.expectedQuantity != null) {
      parts.add('الكمية المتوقعة ${difference.expectedQuantity}');
    }
    if (difference.actualQuantity != null) {
      parts.add('الكمية الفعلية ${difference.actualQuantity}');
    }
    if (difference.expectedUnitCost != null) {
      parts.add('التكلفة المتوقعة ${difference.expectedUnitCost}');
    }
    if (difference.actualUnitCost != null) {
      parts.add('التكلفة الفعلية ${difference.actualUnitCost}');
    }
    return parts.isEmpty ? 'راجع بيانات البند.' : parts.join('  •  ');
  }

  static double? parseOptionalDecimal(String value) {
    return SupplierPurchasingOperationsScreen.parseOptionalDecimal(value);
  }

  String? _nullable(String value) => value.trim().isEmpty ? null : value.trim();

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _reasonDialog(String title) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
                title: Text(title),
                content: TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'السبب')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('إلغاء')),
                  FilledButton(
                      onPressed: () => Navigator.pop(
                          dialogContext,
                          controller.text.trim().isEmpty
                              ? null
                              : controller.text.trim()),
                      child: const Text('تأكيد'))
                ]));
    controller.dispose();
    return result;
  }

  String _status(String value) => switch (value) {
        'New' => 'جديد',
        'Open' => 'مفتوح',
        'Posted' => 'مرحل',
        'Reversed' => 'معكوس',
        'Completed' => 'مكتمل',
        _ => value.isEmpty ? 'غير محدد' : value
      };
}

class _ActionBar extends StatelessWidget {
  const _ActionBar(
      {required this.label, required this.icon, required this.onPressed});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.all(12),
      child: Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
              onPressed: onPressed, icon: Icon(icon), label: Text(label))));
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.redAccent),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة المحاولة'))
          ])));
}

class _ReceiptDraftLine {
  SupplierPurchasingInvoiceLine? invoiceLine;
  final description = TextEditingController();
  final productType = TextEditingController();
  final unitCode = TextEditingController();
  final quantity = TextEditingController();
  final cost = TextEditingController();
  final itemCount = TextEditingController();
  final rollCount = TextEditingController();
  final rollCode = TextEditingController();

  String? get itemType => invoiceLine?.itemType;

  void dispose() {
    description.dispose();
    productType.dispose();
    unitCode.dispose();
    quantity.dispose();
    cost.dispose();
    itemCount.dispose();
    rollCount.dispose();
    rollCode.dispose();
  }
}

class _InvoiceDraftLine {
  final description = TextEditingController();
  final productType = TextEditingController();
  final unitCode = TextEditingController();
  final supplierItemCode = TextEditingController();
  final quantity = TextEditingController();
  final cost = TextEditingController();
  final itemCount = TextEditingController();
  final rollCount = TextEditingController();

  void dispose() {
    description.dispose();
    productType.dispose();
    unitCode.dispose();
    supplierItemCode.dispose();
    quantity.dispose();
    cost.dispose();
    itemCount.dispose();
    rollCount.dispose();
  }
}
