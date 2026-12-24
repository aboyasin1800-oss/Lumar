import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' as intl;

import '../core/app_navigation.dart';
import '../core/authenticated_api_client.dart';
import '../core/customer_phone_privacy.dart';
import '../core/environment_config.dart';
import '../core/tailoring_order_documents_printing.dart';
import '../core/ui_palette.dart';
import '../models/customer_creation_models.dart';
import '../models/sales_reference_models.dart';
import '../repositories/loyalty_repository.dart';
import '../services/auth_state.dart';
import '../services/general_cash_account_state.dart';
import '../services/screen_chrome_state.dart';
import '../services/sales_reference_cache.dart';
import '../widgets/cash_account_picker.dart';
import 'customers/customer_create_screen.dart';
import 'measurements_screen.dart';
import 'ready_made_production_screen.dart';
import 'ready_sales_screen.dart';

enum SalesViewMode {
  tabs,
  sessions,
  all,
  fullscreen,
}

enum SalesSaveState {
  draft,
  saving,
  pendingVerification,
  verifying,
  createRejected,
  savedLocked,
  savedEdit,
  updating,
}

DateTime calculateDeliveryDateFromDays(int days, {DateTime? base}) {
  final anchor = (base ?? DateTime.now()).toLocal();
  final normalized = DateTime(anchor.year, anchor.month, anchor.day);
  return normalized.add(Duration(days: days));
}

({int total, int today}) calculateSalesOrderStatistics(
  List<dynamic> orders,
  DateTime operatingDay,
) {
  var today = 0;
  for (final order in orders) {
    if (order is! Map) continue;
    final date = DateTime.tryParse(order['orderDate']?.toString() ?? '');
    if (date == null) continue;
    final localDate = date.toLocal();
    if (localDate.year == operatingDay.year &&
        localDate.month == operatingDay.month &&
        localDate.day == operatingDay.day) {
      today++;
    }
  }
  return (total: orders.length, today: today);
}

final ValueNotifier<SalesViewMode> salesViewModeNotifier =
    ValueNotifier<SalesViewMode>(SalesViewMode.all);

class _PieceFocusNodes {
  _PieceFocusNodes(int pieceIndex)
      : pieceType = FocusNode(debugLabel: 'sales-piece-type-$pieceIndex'),
        fabricCode =
            FocusNode(debugLabel: 'sales-piece-fabricCode-$pieceIndex'),
        quantity = FocusNode(debugLabel: 'sales-piece-quantity-$pieceIndex'),
        measurements =
            FocusNode(debugLabel: 'sales-edit-measurements-$pieceIndex'),
        request1 = FocusNode(debugLabel: 'sales-piece-notes1-$pieceIndex'),
        request2 = FocusNode(debugLabel: 'sales-piece-notes2-$pieceIndex'),
        request3 =
            FocusNode(debugLabel: 'sales-piece-specialRequests-$pieceIndex') {
    pieceType.addListener(_openPieceTypeMenuWhenFocused);
  }

  final FocusNode pieceType;
  final FocusNode fabricCode;
  final FocusNode quantity;
  final FocusNode measurements;
  final FocusNode request1;
  final FocusNode request2;
  final FocusNode request3;
  final MenuController pieceTypeMenu = MenuController();

  void _openPieceTypeMenuWhenFocused() {
    if (pieceType.hasFocus && !pieceTypeMenu.isOpen) {
      pieceTypeMenu.open();
    }
  }

  void dispose() {
    pieceType.removeListener(_openPieceTypeMenuWhenFocused);
    pieceType.dispose();
    fabricCode.dispose();
    quantity.dispose();
    measurements.dispose();
    request1.dispose();
    request2.dispose();
    request3.dispose();
  }
}

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key, this.editOrderId, this.connectivityChanges});

  final int? editOrderId;
  final Stream<List<ConnectivityResult>>? connectivityChanges;

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> with WidgetsBindingObserver {
  static final _activeSessionStorageKey =
      EnvironmentConfig.storageKey('sales_active_session_v1');
  static const _createTimeout = Duration(seconds: 20);
  static const _createStatusTimeout = Duration(seconds: 4);
  static const _createStatusRetryDelays = [
    Duration(milliseconds: 600),
    Duration(seconds: 2),
  ];
  static final _baseUrl = EnvironmentConfig.apiBaseUrl;
  final _sessionStorage = const FlutterSecureStorage();
  static const _defaultPieceType = '';
  static const _fallbackPieceTypeOptions = [
    'ثوب',
    'قميص',
    'يلق',
    'بنطلون',
    'كوت',
    'جاكيت',
    'بالطو',
    'مريلة',
    'فنيلة',
    'طاقية',
    'سروال',
    'مقطب',
  ];
  final List<String> _officialPieceTypeOptions = [];
  static const _dashboardCardHeight = 52.0;
  static const _headerTitleFontSize = 12.0;
  static const _sectionTitleFontSize = 16.0;
  static const _tabFontSize = 14.0;
  static const _kpiValueFontSize = 18.0;
  static const _fieldFontSize = 20.0;
  static const _fieldLabelFontSize = 16.0;
  static const _supportingFontSize = 16.0;
  static const _buttonFontSize = 16.0;

  static const Color _primaryBlue = Color.fromARGB(255, 2, 225, 180);
  static const Color _textMain = Color(0xFFEAF2FF);
  static const Color _textSoft = Color(0xFFB7C7DA);
  static const Color _borderSoft = Color.fromARGB(255, 43, 104, 101);

  static _SalesColorPalette _colors(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light
          ? const _SalesColorPalette.light()
          : const _SalesColorPalette.dark();

  int piecesCount = 1;
  int currentCustomerId = 0;
  String currentCustomerName = '';
  String currentCustomerCode = '';
  String currentCustomerPhone = '';
  bool customerFound = false;
  String currentPoints = '0';
  String accumulatedPoints = '0';
  String treeCustomerCount = '0';
  String totalAmount = '0.00';
  String paidAmount = '0.00';
  String discountAmount = '0.00';
  String remainingAmount = '0.00';
  String deliveryDate = '';
  String profitPercentage = '0';
  String profitAmount = '0.00';
  double _officialGlobalProfitPercentage = 0;
  bool _savingGlobalProfitPercentage = false;
  String activeOrdersCount = '3';
  String totalOrdersCount = '0';
  String todayOrdersCount = '0';
  SalesSaveState saveState = SalesSaveState.draft;
  int? savedOrderId;
  String? savedOrderNumber;
  int? savedCustomerId;
  String? savedRequestReference;
  int? _receiptPromptShownForOrderId;
  bool _receiptPrintSucceededForSession = false;
  bool get _savingOrder =>
      saveState == SalesSaveState.saving ||
      saveState == SalesSaveState.updating;
  bool get _verifyingCreate => saveState == SalesSaveState.verifying;
  bool get _saveBlocked =>
      _isInitialLoading ||
      _customerMeasurementsLoading ||
      _savingOrder ||
      _verifyingCreate ||
      (saveState == SalesSaveState.pendingVerification &&
          !_createRetryAvailable);
  int? _firstUnpricedActivePieceIndex() {
    for (var index = 0; index < piecesCount; index++) {
      if (_pieceIdsByIndex[index] != null) continue;
      final isActive = _activePieceIndices.contains(index) ||
          pieceTypes[index].trim().isNotEmpty ||
          fabricCodeControllers[index].text.trim().isNotEmpty;
      if (isActive && _pricingQuotes[index]?.isReady != true) {
        return index;
      }
    }
    return null;
  }

  bool get _hasUnpricedActivePiece => _firstUnpricedActivePieceIndex() != null;
  bool get _saveOrderButtonBlocked =>
      _saveBlocked ||
      (!_isTailoringEdit &&
          _pendingCreatePayload == null &&
          saveState == SalesSaveState.draft &&
          _hasUnpricedActivePiece);
  bool get _draftEditable =>
      (!_isInitialLoading &&
          _pendingCreatePayload == null &&
          (saveState == SalesSaveState.draft ||
              saveState == SalesSaveState.createRejected)) ||
      (saveState == SalesSaveState.savedEdit && _pendingEditPayload == null);
  Map<String, dynamic>? _pendingCreatePayload;
  bool _createRetryAvailable = false;
  bool _verifyCreateAgain = false;
  bool _writingSavedMarker = false;
  Timer? _createStatusTimer;
  StreamSubscription<List<ConnectivityResult>>? _createConnectivitySubscription;
  String? _editVersion;
  String? _initialEditDeliveryDate;
  bool _editCanAddPiece = false;
  Map<String, dynamic>? _pendingEditPayload;
  final List<int?> _pieceIdsByIndex = [null];
  final List<String?> _addOperationIdsByIndex = [null];
  final Map<int, Map<String, dynamic>> _editOriginalPiecesById = {};
  final Map<int, Map<String, dynamic>> _editCapabilitiesByPieceId = {};
  final Map<int, String> _cancelledEditPieces = {};
  static Future<void>? _sessionStorageQueue;
  String? _orderRequestReference;
  int _draftEpoch = 0;
  int _customerSearchVersion = 0;
  int _measurementRequestVersion = 0;
  final Map<int, int> _measurementRequests = {};
  final Map<int, int> _consumptionRequests = {};
  final GeneralCashAccountState _generalCashAccountState =
      GeneralCashAccountState.instance;
  int? _cashAccountId;
  CashAccountAvailability _cashAccountAvailability =
      CashAccountAvailability.loading;
  bool _isInitialLoading = true;
  bool _isRefreshingOfficialCatalog = false;
  int _selectedTab = 0;
  int? _selectedPieceIndex;
  SalesViewMode _salesViewMode = SalesViewMode.all;

  int _nextSessionNumber = 1;
  final List<_SalesDraft> _drafts = [];
  final Map<int, bool> _hiddenMeasurementRows = {};

  final customerNameController = TextEditingController();
  final customerCodeController = TextEditingController();
  final customerIdController = TextEditingController();
  final phoneController = TextEditingController();
  final referrerController = TextEditingController();
  final relationshipController = TextEditingController();
  final currentPointsController = TextEditingController();
  final accumulatedPointsController = TextEditingController();
  final treeCustomerCountController = TextEditingController();
  final totalAmountController = TextEditingController();
  final paidAmountController = TextEditingController();
  final discountAmountController = TextEditingController();
  final remainingAmountController = TextEditingController();
  final deliveryDateController = TextEditingController();
  final deliveryDaysController = TextEditingController();
  final profitPercentageController = TextEditingController();
  final profitAmountController = TextEditingController();
  final FocusNode phoneFocusNode =
      FocusNode(debugLabel: 'sales-field-رقم الهاتف');
  final FocusNode deliveryDaysFocusNode =
      FocusNode(debugLabel: 'sales-field-عدد أيام الاستلام');
  final FocusNode deliveryDateFocusNode =
      FocusNode(debugLabel: 'sales-field-تاريخ الاستلام YYYY-MM-DD');
  final FocusNode saveOrderFocusNode =
      FocusNode(debugLabel: 'sales-save-order');
  final FocusNode newOrderFocusNode = FocusNode(debugLabel: 'sales-new-order');
  final List<_PieceFocusNodes> _pieceFocusNodes = [_PieceFocusNodes(0)];
  final Set<int> _activePieceIndices = {0};
  bool _phoneSearchInFlight = false;
  bool _saveConfirmationOpen = false;
  bool _customerMeasurementsLoading = false;
  int _loadedMeasurementCustomerId = 0;
  final List<String> pieceTypes = [_defaultPieceType];
  final Map<String, Map<String, String>> measurementValuesByType = {};
  final Map<String, List<String>> _officialMeasurementFieldsByType = {};
  final Map<String, Map<String, String>> _measurementCodesByType = {};
  final Map<String, int> _productTypeIdsByType = {};
  final List<double?> _calculatedConsumptions = [null];
  final List<String> _consumptionUnits = [''];
  final List<String> _consumptionMessages = [''];
  final List<_SalesPricingQuote?> _pricingQuotes = [null];
  final List<int> _pricingVersions = [0];
  final List<double?> _expectedLoyaltyPoints = [0];
  final List<int> _expectedLoyaltyPointVersions = [0];
  final Map<String, _FabricStockSnapshot> _fabricStockByCode = {};
  final List<ValueNotifier<int>> _pieceRevisions = [ValueNotifier<int>(0)];
  final LoyaltyRepository _loyaltyRepository = LoyaltyRepository();
  final SalesReferenceCache _referenceCache = SalesReferenceCache();
  final AuthenticatedApiClient _api =
      AuthenticatedApiClient(auth: AuthState.instance, baseUrl: _baseUrl);
  Future<void>? _initializationCoordinatorFuture;
  Future<bool>? _persistedSessionRestoreFuture;
  Future<void>? _initialSessionRefreshFuture;
  final Map<int, Future<void>> _customerSummaryLoads = {};
  final Map<int, Future<void>> _initialPieceEvaluations = {};
  final Map<int, Timer> _quantityDebounceTimers = {};
  final Map<int, String> _successfulConsumptionInputs = {};
  final Map<int, Future<double>> _loyaltyPointRequests = {};
  final List<TextEditingController> quantityControllers = [
    TextEditingController(text: '1')
  ];
  final List<TextEditingController> fabricCodeControllers = [
    TextEditingController()
  ];
  final List<TextEditingController> fabricTypeControllers = [
    TextEditingController()
  ];
  final List<TextEditingController> fabricColorControllers = [
    TextEditingController()
  ];
  final List<TextEditingController> catalogNumberControllers = [
    TextEditingController()
  ];
  final List<TextEditingController> availableInchesControllers = [
    TextEditingController()
  ];
  final List<TextEditingController> notes1Controllers = [
    TextEditingController()
  ];
  final List<TextEditingController> notes2Controllers = [
    TextEditingController()
  ];
  final List<TextEditingController> specialRequestsControllers = [
    TextEditingController()
  ];

  @override
  void initState() {
    super.initState();
    _generalCashAccountState.addListener(_handleGeneralCashAccountChanged);
    unawaited(_generalCashAccountState.ensureLoaded());
    WidgetsBinding.instance.addObserver(this);
    salesViewModeNotifier.addListener(_handleSalesViewModeChanged);
    _salesViewMode = salesViewModeNotifier.value;
    profitPercentageController.text = profitPercentage;
    profitAmountController.text = profitAmount;
    _fillCustomerControllers();
    unawaited(_loadOrderStatistics());
    unawaited(_loadOfficialGlobalProfitPercentage());
    unawaited(_initializeScreenData());
  }

  Future<double> _readOfficialGlobalProfitPercentage() async {
    final response =
        await http.get(Uri.parse('$_baseUrl/pricing-engine/profit-settings'));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw http.ClientException('تعذر تحميل نسبة الربح العامة.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('تعذر قراءة نسبة الربح العامة.');
    }
    return (decoded['globalProfitPercentage'] as num?)?.toDouble() ?? 0;
  }

  Future<void> _loadOfficialGlobalProfitPercentage() async {
    try {
      final value = await _readOfficialGlobalProfitPercentage();
      if (!mounted) return;
      setState(() {
        _officialGlobalProfitPercentage = value;
        profitPercentage = value.toStringAsFixed(2);
        profitPercentageController.text = profitPercentage;
      });
    } catch (error) {
      debugPrint('Failed to load global profit percentage: $error');
    }
  }

  Future<void> _saveGlobalProfitPercentage() async {
    if (_savingGlobalProfitPercentage) return;
    final value = double.tryParse(
        profitPercentageController.text.trim().replaceAll(',', '.'));
    if (value == null || value < 0) {
      profitPercentageController.text =
          _officialGlobalProfitPercentage.toStringAsFixed(2);
      _showMessage('نسبة الربح العامة يجب أن تكون رقمًا غير سالب.');
      return;
    }
    setState(() => _savingGlobalProfitPercentage = true);
    try {
      final response = await http.put(
        Uri.parse('$_baseUrl/pricing-engine/profit-settings/global'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'profitPercentage': value}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String? message;
        if (response.body.isNotEmpty) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) message = decoded['message']?.toString();
        }
        throw http.ClientException(message ?? 'تعذر حفظ نسبة الربح العامة.');
      }
      final officialValue = await _readOfficialGlobalProfitPercentage();
      if (!mounted) return;
      setState(() {
        _officialGlobalProfitPercentage = officialValue;
        profitPercentage = officialValue.toStringAsFixed(2);
        profitPercentageController.text = profitPercentage;
      });
      final activeIndices = _activePieceIndices
          .where((index) =>
              index < piecesCount && pieceTypes[index].trim().isNotEmpty)
          .toList()
        ..sort();
      await Future.wait(activeIndices.map(_schedulePricing));
    } catch (error) {
      if (mounted) {
        profitPercentageController.text =
            _officialGlobalProfitPercentage.toStringAsFixed(2);
        _showMessage(error is http.ClientException && error.message.isNotEmpty
            ? error.message
            : 'تعذر حفظ نسبة الربح العامة.');
      }
    } finally {
      if (mounted) {
        setState(() => _savingGlobalProfitPercentage = false);
      }
    }
  }

  Future<void> _loadOrderStatistics() async {
    try {
      final orders = await _api.getList('/orders');
      final statistics = calculateSalesOrderStatistics(orders, DateTime.now());
      if (!mounted) return;
      setState(() {
        totalOrdersCount = statistics.total.toString();
        todayOrdersCount = statistics.today.toString();
      });
    } catch (error) {
      debugPrint('Failed to load sales order statistics: $error');
    }
  }

  Future<void> _initializeScreenData() =>
      _initializationCoordinatorFuture ??= _runInitializationCoordinator();

  Future<void> _runInitializationCoordinator() async {
    final bool restored;
    try {
      restored = !_isTailoringEdit && await _restorePersistedSession();
    } catch (error) {
      debugPrint('Failed to restore sales session: $error');
      _showMessage('تعذر استعادة جلسة الحفظ. أعد فتح شاشة المبيعات.');
      return;
    }
    if (!mounted) return;
    if (_pendingCreatePayload != null) {
      setState(() => _isInitialLoading = false);
      _verifyPendingCreate();
    }
    final snapshot = await _referenceCache.load();
    if (!mounted) return;
    _applyReferenceSnapshot(snapshot);
    setState(() => _isInitialLoading = false);
    if (widget.editOrderId case final orderId?) {
      await _loadTailoringEditSnapshot(orderId);
    } else if (restored && _draftEditable) {
      await _runInitialSessionRefresh();
    }
    if (!mounted) return;
    unawaited(_refreshReferenceInBackground());
  }

  bool get _isTailoringEdit => widget.editOrderId != null;

  Future<void> _loadTailoringEditSnapshot(int orderId) async {
    try {
      final snapshot = await _api.getObject('/orders/$orderId/tailoring-edit');
      if (!mounted) return;
      _installTailoringEditSnapshot(snapshot, saved: false);
    } on ApiClientException catch (error) {
      _showMessage(error.message);
    } catch (error) {
      debugPrint('Failed to load tailoring edit snapshot: $error');
      _showMessage('تعذر تحميل لقطة التعديل الرسمية للطلب.');
    }
  }

  void _installTailoringEditSnapshot(Map<String, dynamic> snapshot,
      {required bool saved}) {
    final order = Map<String, dynamic>.from(snapshot['order'] as Map);
    final allPieces = (snapshot['pieces'] as List? ?? const [])
        .whereType<Map>()
        .map((piece) => Map<String, dynamic>.from(piece))
        .toList();
    final activePieces = allPieces.where((piece) {
      final status = (piece['pieceStatus'] ?? '').toString().toLowerCase();
      return status != 'cancelled' && status != 'canceled';
    }).toList();
    if (snapshot['canEdit'] != true || activePieces.isEmpty) {
      saveState = SalesSaveState.savedLocked;
      _showMessage(
          (snapshot['lockReason'] ?? 'الطلب غير متاح للتعديل.').toString());
      return;
    }

    _clearCurrentSession();
    _activePieceIndices
        .addAll(List<int>.generate(piecesCount, (index) => index));
    _editVersion = snapshot['version']?.toString();
    _editCanAddPiece = snapshot['canAddPiece'] == true;
    _initialEditDeliveryDate = _dateOnly(order['deliveryDate']?.toString());
    _editOriginalPiecesById.clear();
    _editCapabilitiesByPieceId.clear();
    _cancelledEditPieces.clear();
    _pendingEditPayload = null;
    savedOrderId = (order['orderId'] as num).toInt();
    savedOrderNumber = order['orderNumber']?.toString();
    savedCustomerId = (order['customerId'] as num).toInt();
    savedRequestReference = null;
    currentCustomerId = savedCustomerId!;
    currentCustomerName = order['customerName']?.toString() ?? '';
    currentCustomerCode = '';
    currentCustomerPhone = order['phoneNumber']?.toString() ?? '';
    customerFound = true;
    piecesCount = activePieces.length;
    _resizePieceControllers(piecesCount);
    _pieceIdsByIndex
      ..clear()
      ..addAll(List<int?>.filled(piecesCount, null));
    _addOperationIdsByIndex
      ..clear()
      ..addAll(List<String?>.filled(piecesCount, null));

    for (var index = 0; index < activePieces.length; index++) {
      final piece = activePieces[index];
      final pieceId = (piece['pieceId'] as num).toInt();
      final pieceType = piece['pieceType']?.toString() ?? '';
      _pieceIdsByIndex[index] = pieceId;
      _editOriginalPiecesById[pieceId] = piece;
      _editCapabilitiesByPieceId[pieceId] = {
        'canEditDetails': piece['canEditDetails'] == true,
        'canEditMeasurements': piece['canEditMeasurements'] == true,
        'canCancel': piece['canCancel'] == true,
      };
      pieceTypes[index] = pieceType;
      quantityControllers[index].text = '1';
      fabricCodeControllers[index].text = piece['fabricCode']?.toString() ?? '';
      fabricTypeControllers[index].text = piece['fabricType']?.toString() ?? '';
      fabricColorControllers[index].text =
          piece['fabricColor']?.toString() ?? '';
      catalogNumberControllers[index].text =
          piece['catalogNumber']?.toString() ?? '';
      notes1Controllers[index].text = piece['request1']?.toString() ?? '';
      notes2Controllers[index].text = piece['request2']?.toString() ?? '';
      specialRequestsControllers[index].text =
          piece['specialRequest']?.toString() ?? '';
      final measurements = piece['measurements'] as Map? ?? const {};
      measurementValuesByType[_pieceMeasurementKey(index)] = {
        for (final entry in measurements.entries)
          entry.key.toString(): entry.value.toString(),
      };
    }

    totalAmount = (order['totalAmount'] ?? 0).toString();
    paidAmount = (order['paidAmount'] ?? 0).toString();
    discountAmount = (order['discountAmount'] ?? 0).toString();
    remainingAmount = (order['remainingAmount'] ?? 0).toString();
    deliveryDate = _initialEditDeliveryDate ?? '';
    totalAmountController.text = totalAmount;
    paidAmountController.text = paidAmount;
    discountAmountController.text = discountAmount;
    remainingAmountController.text = remainingAmount;
    deliveryDateController.text = deliveryDate;
    _syncDeliveryDaysFromDate(deliveryDate);
    _fillCustomerControllers();
    saveState = saved ? SalesSaveState.savedLocked : SalesSaveState.savedEdit;
    setState(() {});
  }

  String? _dateOnly(String? value) {
    if (value == null || value.isEmpty) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    return '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
  }

  bool _pieceCanEditDetails(int index) {
    if (!_isTailoringEdit || _pieceIdsByIndex[index] == null) return true;
    return _editCapabilitiesByPieceId[_pieceIdsByIndex[index]]
            ?['canEditDetails'] ==
        true;
  }

  bool _pieceCanEditMeasurements(int index) {
    if (!_isTailoringEdit || _pieceIdsByIndex[index] == null) return true;
    return _editCapabilitiesByPieceId[_pieceIdsByIndex[index]]
            ?['canEditMeasurements'] ==
        true;
  }

  bool _pieceCanCancel(int index) {
    if (!_isTailoringEdit || _pieceIdsByIndex[index] == null) return true;
    return _editCapabilitiesByPieceId[_pieceIdsByIndex[index]]?['canCancel'] ==
        true;
  }

  Future<void> searchCustomerByPhone() => searchCustomerByTerm(
        _fullCustomerPhoneSearchTerm(phoneController.text.trim()),
      );

  Future<void> _openCustomerCreation() async {
    if (!_draftEditable) return;
    final epoch = _draftEpoch;
    final created = await AppNavigation.push<CustomerCreationResult>(
      context,
      (_) => CustomerCreateScreen(
        initialPhone: _fullCustomerPhoneSearchTerm(phoneController.text.trim()),
      ),
    );
    if (!mounted || created == null || epoch != _draftEpoch) return;
    if (await _applySelectedCustomer({
      'customerId': created.customerId,
      'customerName': created.customerName,
      'customerCode': created.customerCode,
      'phoneNumber': created.phoneNumber,
    }, ++_customerSearchVersion)) {
      unawaited(_loadCustomerSummary(created.customerId));
      unawaited(loadMeasurementPreview(preserveExisting: false));
    }
  }

  String _formatCustomerNumber(num value) =>
      value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(2);

  Future<void> searchCustomerByTerm(String term) async {
    if (_isTailoringEdit || !_draftEditable || !mounted) return;
    final version = ++_customerSearchVersion;
    final epoch = _draftEpoch;
    bool isCurrent() =>
        mounted &&
        _draftEditable &&
        version == _customerSearchVersion &&
        epoch == _draftEpoch;
    if (term.isEmpty) return;
    try {
      final uri = Uri.parse('$_baseUrl/customers/search')
          .replace(queryParameters: {'term': term});
      final response = await http.get(uri);
      if (!isCurrent()) return;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _showMessage('تعذر التحقق من العميل. أعد البحث قبل الحفظ.');
        return;
      }
      final decoded = jsonDecode(response.body);
      final customers = decoded is List
          ? decoded.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      if (customers.isEmpty) {
        _showMessage('لم يتم العثور على العميل.');
        return;
      }
      final selected = customers.length == 1
          ? customers.first
          : await _pickCustomerFromPhoneMatches(customers);
      if (!isCurrent()) return;
      if (selected == null) {
        _fillCustomerControllers();
        return;
      }
      final previousId = currentCustomerId;
      if (!await _applySelectedCustomer(selected, version)) return;
      unawaited(_loadCustomerSummary(currentCustomerId));
      if (previousId != currentCustomerId ||
          _loadedMeasurementCustomerId != currentCustomerId) {
        unawaited(loadMeasurementPreview(
            preserveExisting: previousId == currentCustomerId));
      }
    } catch (error) {
      debugPrint('Customer search failed: $error');
      if (isCurrent()) {
        _showMessage('تعذر التحقق من العميل. أعد البحث قبل الحفظ.');
      }
    }
  }

  Future<bool> _applySelectedCustomer(
      Map<String, dynamic> customer, int searchVersion) async {
    final id = int.tryParse(customer['customerId']?.toString() ?? '') ?? 0;
    if (id <= 0 || !mounted || !_draftEditable) return false;
    final epoch = _draftEpoch;
    if (id != currentCustomerId && _hasCustomerDependentData()) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تغيير العميل'),
          content: const Text(
              'تغيير العميل سيؤدي إلى مسح القطع والمقاسات والبيانات المدخلة للعميل الحالي. هل تريد المتابعة؟'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('متابعة')),
          ],
        ),
      );
      if (!mounted ||
          !_draftEditable ||
          epoch != _draftEpoch ||
          searchVersion != _customerSearchVersion) {
        return false;
      }
      if (confirmed != true) {
        _fillCustomerControllers();
        return false;
      }
    }
    setState(() {
      if (id != currentCustomerId) _clearCurrentSession();
      customerFound = id > 0;
      currentCustomerId = id;
      currentCustomerCode = customer['customerCode']?.toString() ?? '';
      currentCustomerName = customer['customerName']?.toString() ?? '';
      currentCustomerPhone = customer['phoneNumber']?.toString() ?? '';
      referrerController.clear();
      relationshipController.clear();
      accumulatedPoints = '0';
      treeCustomerCount = '0';
      currentPoints = '0';
    });
    _fillCustomerControllers();
    _updateCurrentOrderPoints();
    return true;
  }

  Future<void> _loadCustomerSummary(int customerId) {
    if (customerId <= 0) return Future.value();
    final epoch = _draftEpoch;
    return _customerSummaryLoads.putIfAbsent(
      customerId,
      () async {
        try {
          await _loadCustomerSummaryOnce(customerId);
        } finally {
          if (epoch == _draftEpoch) _customerSummaryLoads.remove(customerId);
        }
      },
    );
  }

  Future<void> _loadCustomerSummaryOnce(int customerId) async {
    if (customerId <= 0) return;
    final epoch = _draftEpoch;
    var loyaltyLoaded = false;
    var detailsLifetimeFallback = 0.0;
    bool isCurrent() =>
        mounted &&
        _draftEditable &&
        epoch == _draftEpoch &&
        currentCustomerId == customerId;
    try {
      final detailsFuture =
          http.get(Uri.parse('$_baseUrl/customers/$customerId'));
      final loyaltyFuture =
          http.get(Uri.parse('$_baseUrl/customers/$customerId/loyalty'));
      final treeFuture = http.get(
        Uri.parse('$_baseUrl/api/referrals/customers/$customerId/tree'),
      );
      await Future.wait([
        detailsFuture.then((detailsResponse) {
          if (detailsResponse.statusCode < 200 ||
              detailsResponse.statusCode >= 300 ||
              detailsResponse.body.trim().isEmpty) {
            return;
          }
          final details =
              Map<String, dynamic>.from(jsonDecode(detailsResponse.body));
          detailsLifetimeFallback =
              (details['totalPoints'] as num?)?.toDouble() ?? 0;
          if (!isCurrent()) return;
          setState(() {
            referrerController.text =
                details['parentCustomerName']?.toString() ?? '';
            relationshipController.text =
                details['relationshipType']?.toString() ?? '';
            if (!loyaltyLoaded) {
              accumulatedPoints =
                  _formatCustomerNumber(detailsLifetimeFallback);
              accumulatedPointsController.text = accumulatedPoints;
            }
          });
        }),
        loyaltyFuture.then((loyaltyResponse) {
          if (loyaltyResponse.statusCode < 200 ||
              loyaltyResponse.statusCode >= 300 ||
              loyaltyResponse.body.trim().isEmpty) {
            if (!isCurrent()) return;
            setState(() {
              accumulatedPoints =
                  _formatCustomerNumber(detailsLifetimeFallback);
              accumulatedPointsController.text = accumulatedPoints;
            });
            return;
          }
          final loyalty =
              Map<String, dynamic>.from(jsonDecode(loyaltyResponse.body));
          loyaltyLoaded = true;
          final lifetimePoints =
              (loyalty['lifetimeEarnedPoints'] as num?)?.toDouble() ??
                  detailsLifetimeFallback;
          if (!isCurrent()) return;
          setState(() {
            accumulatedPoints = _formatCustomerNumber(lifetimePoints);
            accumulatedPointsController.text = accumulatedPoints;
          });
          _updateCurrentOrderPoints();
        }),
        treeFuture.then((treeResponse) {
          if (treeResponse.statusCode < 200 ||
              treeResponse.statusCode >= 300 ||
              treeResponse.body.trim().isEmpty) {
            return;
          }
          final tree = Map<String, dynamic>.from(jsonDecode(treeResponse.body));
          final descendantsCount =
              (tree['totalDescendantsCount'] as num?)?.toInt() ?? 0;
          if (!isCurrent()) return;
          setState(() {
            treeCustomerCount = '$descendantsCount';
            treeCustomerCountController.text = treeCustomerCount;
          });
        }),
      ]);
    } catch (error) {
      debugPrint('Failed to load customer sales summary: $error');
    }
  }

  Future<Map<String, dynamic>?> _pickCustomerFromPhoneMatches(
    List<Map<String, dynamic>> customers,
  ) {
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اختر العميل'),
        content: SizedBox(
          width: 420,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: customers.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, index) {
              final customer = customers[index];
              return ListTile(
                title: Text(
                    customer['customerName']?.toString() ?? 'عميل بدون اسم'),
                subtitle: Text(
                  'الكود: ${customer['customerCode'] ?? '-'} | الجوال: ${CustomerPhonePrivacy.maskForDisplay(customer['phoneNumber']?.toString())}',
                ),
                onTap: () => Navigator.of(dialogContext).pop(customer),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    );
  }

  Future<void> _searchCustomerAndNextFocus(String term) async {
    if (_phoneSearchInFlight) return;
    _phoneSearchInFlight = true;
    try {
      await searchCustomerByTerm(term);
      if (!mounted ||
          !customerFound ||
          currentCustomerPhone.trim() !=
              _fullCustomerPhoneSearchTerm(phoneController.text.trim())) {
        return;
      }
      _requestFocusAfterFrame(_pieceFocusNodes.first.pieceType);
    } finally {
      _phoneSearchInFlight = false;
    }
  }

  void _requestFocusAfterFrame(FocusNode focusNode) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && focusNode.context != null) focusNode.requestFocus();
    });
  }

  Future<void> saveOrder() async {
    if (customerFound &&
        currentCustomerId > 0 &&
        ((phoneController.text.trim() != currentCustomerPhone &&
                phoneController.text.trim() !=
                    CustomerPhonePrivacy.maskForDisplay(currentCustomerPhone)) ||
            customerNameController.text.trim() != currentCustomerName ||
            customerCodeController.text.trim() != currentCustomerCode)) {
      _showMessage('تحقق من اختيار العميل وبياناته قبل حفظ الطلب.');
      return;
    }
    if (_saveBlocked) return;
    if (saveState == SalesSaveState.savedLocked) {
      _showMessage(_isTailoringEdit
          ? 'تم حفظ الطلب $savedOrderNumber بالفعل.'
          : 'هذا الطلب محفوظ بالفعل برقم $savedOrderNumber. لإنشاء طلب آخر استخدم زر طلب جديد.');
      return;
    }
    if (_isTailoringEdit) {
      await _saveTailoringEdit();
      return;
    }
    if (saveState == SalesSaveState.savedEdit ||
        saveState == SalesSaveState.updating) {
      _showMessage('تعذر تحديد الطلب المراد تعديله. أعد فتح الطلب من تفاصيله.');
      return;
    }
    final retryingPending = saveState == SalesSaveState.pendingVerification;
    var verify = retryingPending;
    setState(() => saveState = SalesSaveState.saving);
    FocusScope.of(context).unfocus();
    _invalidateDraftWork();
    try {
      if (_pendingCreatePayload == null) {
        await _prepareOrder();
      }
      final payload = _pendingCreatePayload;
      if (payload == null || !mounted) return;
      await _saveCurrentSessionToStorage(includeSaving: true);
      if (!mounted) return;
      verify = true;
      final decoded =
          await _api.postObject('/orders', payload).timeout(_createTimeout);
      if (!mounted) return;
      await _acceptCreatedOrder(decoded, payload, fromStatus: false);
    } on ApiClientException catch (error) {
      if (!mounted) return;
      final advancePayment =
          (_pendingCreatePayload?['advancePayment'] as num?)?.toDouble() ?? 0;
      if (advancePayment > 0) {
        unawaited(_generalCashAccountState.refreshOnceAfterFailure());
      }
      final stale = _isStaleMeasurementCostQuote(error);
      if (!retryingPending &&
          (stale || error.payload?['code'] == 'OrderCreateRejected')) {
        final payload = _pendingCreatePayload;
        _pendingCreatePayload = null;
        try {
          await _saveCurrentSessionToStorage(
              includeSaving: true, createRejected: true);
          verify = false;
          if (mounted && stale) _invalidateMeasurementCostQuotes();
        } catch (storageError) {
          _pendingCreatePayload = payload;
          debugPrint('Failed to persist create rejection: $storageError');
        }
      }
      if (!verify) _showMessage(error.message);
    } catch (error) {
      final advancePayment =
          (_pendingCreatePayload?['advancePayment'] as num?)?.toDouble() ?? 0;
      if (advancePayment > 0) {
        unawaited(_generalCashAccountState.refreshOnceAfterFailure());
      }
      debugPrint('Order creation failed: $error');
      if (!verify) _showMessage('تعذر تجهيز حفظ الطلب. أعد المحاولة.');
    } finally {
      if (mounted && saveState == SalesSaveState.saving) {
        setState(() {
          saveState = verify
              ? SalesSaveState.pendingVerification
              : SalesSaveState.createRejected;
          _createRetryAvailable = false;
        });
        if (verify) {
          _showMessage('بانتظار التحقق من حفظ الطلب');
          _verifyPendingCreate();
        }
      }
    }
  }

  Future<void> _acceptCreatedOrder(
      Map<String, dynamic> response, Map<String, dynamic> payload,
      {required bool fromStatus}) async {
    final orderId = int.tryParse(response['orderId']?.toString() ?? '');
    final orderNumber = response['orderNumber']?.toString().trim();
    final customerId = int.tryParse(response['customerId']?.toString() ?? '');
    final reference = payload['requestReference'] as String;
    if (orderId == null ||
        orderId <= 0 ||
        orderNumber == null ||
        orderNumber.isEmpty ||
        customerId != payload['customerId'] ||
        response['saleCategory'] != payload['saleCategory'] ||
        (fromStatus &&
            (response['status'] != 'Found' ||
                response['requestReference'] != reference))) {
      throw const FormatException(
          'Missing or mismatched order creation identity');
    }
    setState(() {
      savedOrderId = orderId;
      savedOrderNumber = orderNumber;
      savedCustomerId = customerId;
      savedRequestReference = reference;
      saveState = SalesSaveState.savedLocked;
    });
    _createStatusTimer?.cancel();
    unawaited(_createConnectivitySubscription?.cancel());
    _createConnectivitySubscription = null;
    final persisted = await _persistCreatedOrder();
    if (!mounted) return;
    if (persisted) _showMessage('تم حفظ الطلب $savedOrderNumber بنجاح.');
    unawaited(_loadOrderStatistics());
    if (!fromStatus && persisted) await _showSavedReceiptPrompt(orderId);
    if (mounted) _requestFocusAfterFrame(newOrderFocusNode);
  }

  Future<bool> _persistCreatedOrder() async {
    if (_writingSavedMarker) return false;
    setState(() => _writingSavedMarker = true);
    try {
      await _writeSavedMarker();
      if (mounted) _pendingCreatePayload = null;
      return true;
    } catch (error) {
      debugPrint('Failed to persist saved order marker: $error');
      _showMessage('تم حفظ الطلب، لكن تعذر تثبيت النتيجة على الجهاز.');
      return false;
    } finally {
      if (mounted) setState(() => _writingSavedMarker = false);
    }
  }

  void _verifyPendingCreate({bool connectionChanged = false}) {
    final payload = _pendingCreatePayload;
    if (!mounted || payload == null) return;
    if (_verifyingCreate) {
      _verifyCreateAgain |= connectionChanged;
      return;
    }
    if (saveState != SalesSaveState.pendingVerification) return;
    _createConnectivitySubscription ??= (widget.connectivityChanges ??
            Connectivity().onConnectivityChanged)
        .listen((results) {
      if (results.any((result) => result != ConnectivityResult.none)) {
        _verifyPendingCreate(connectionChanged: true);
      }
    },
            onError: (Object error) =>
                debugPrint('Order connectivity monitor: $error'));
    setState(() {
      saveState = SalesSaveState.verifying;
      _createRetryAvailable = false;
    });
    unawaited(_readCreateStatus(payload, 0));
  }

  Future<void> _readCreateStatus(
      Map<String, dynamic> payload, int attempt) async {
    final query = Uri(queryParameters: {
      'requestReference': payload['requestReference'] as String
    }).query;
    try {
      final status = await _api
          .getObject('/orders/create-status?$query')
          .timeout(_createStatusTimeout);
      if (!mounted ||
          !_verifyingCreate ||
          !identical(payload, _pendingCreatePayload)) return;
      await _acceptCreatedOrder(status, payload, fromStatus: true);
      return;
    } catch (error) {
      if (error is! ApiClientException || error.statusCode != 404) {
        debugPrint('Order create status remains unknown: $error');
      }
    }
    if (!mounted ||
        !_verifyingCreate ||
        !identical(payload, _pendingCreatePayload)) return;
    if (attempt < _createStatusRetryDelays.length) {
      _createStatusTimer = Timer(_createStatusRetryDelays[attempt],
          () => unawaited(_readCreateStatus(payload, attempt + 1)));
    } else {
      final verifyAgain = _verifyCreateAgain;
      _verifyCreateAgain = false;
      setState(() {
        saveState = SalesSaveState.pendingVerification;
        _createRetryAvailable = true;
      });
      if (verifyAgain) _verifyPendingCreate();
    }
  }

  Future<bool> _confirmAndSaveOrder() async {
    if (_saveOrderButtonBlocked || _saveConfirmationOpen) return false;
    _saveConfirmationOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => Shortcuts(
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              DismissIntent: CallbackAction<DismissIntent>(
                onInvoke: (_) {
                  Navigator.of(dialogContext).pop(false);
                  return null;
                },
              ),
            },
            child: AlertDialog(
              title: const Text('تأكيد حفظ الطلب'),
              content: const Text('هل تريد حفظ الطلب؟'),
              actions: [
                TextButton(
                  key: const ValueKey('sales-confirm-no'),
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('لا'),
                ),
                FilledButton(
                  key: const ValueKey('sales-confirm-yes'),
                  autofocus: true,
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('نعم'),
                ),
              ],
            ),
          ),
        ),
      );
      if (confirmed != true || !mounted) return false;
      await saveOrder();
      return true;
    } finally {
      _saveConfirmationOpen = false;
    }
  }

  Future<void> _saveTailoringEdit() async {
    final orderId = savedOrderId;
    final version = _editVersion;
    if (orderId == null || version == null || version.isEmpty) {
      _showMessage(
          'تعذر التعديل لعدم تحميل إصدار الطلب الرسمي. أعد فتح الطلب.');
      return;
    }
    if (_pendingEditPayload == null) {
      final changedPieces = <Map<String, dynamic>>[];
      for (var index = 0; index < piecesCount; index++) {
        final pieceId = _pieceIdsByIndex[index];
        if (pieceId == null) continue;
        final original = _editOriginalPiecesById[pieceId];
        if (original == null) continue;
        final patch = <String, dynamic>{};
        if (_pieceCanEditDetails(index)) {
          final productTypeId = _productTypeIdForPiece(index);
          if (productTypeId != null &&
              productTypeId != (original['productTypeId'] as num?)?.toInt()) {
            patch['productTypeId'] = productTypeId;
          }
          final fabricCode = fabricCodeControllers[index].text.trim();
          if (fabricCode.isNotEmpty &&
              fabricCode != (original['fabricCode'] ?? '').toString()) {
            patch['fabricCode'] = fabricCode;
          }
          final catalogNumber = catalogNumberControllers[index].text.trim();
          if (catalogNumber.isNotEmpty &&
              catalogNumber != (original['catalogNumber'] ?? '').toString()) {
            patch['catalogNumber'] = catalogNumber;
          }
          for (final field in [
            ('request1', notes1Controllers[index].text),
            ('request2', notes2Controllers[index].text),
            ('specialRequest', specialRequestsControllers[index].text),
          ]) {
            final value = field.$2.trim();
            if (value.isNotEmpty &&
                value != (original[field.$1] ?? '').toString()) {
              patch[field.$1] = value;
            }
          }
        }
        if (_pieceCanEditMeasurements(index)) {
          final measurements = Map<String, String>.from(
              measurementValuesByType[_pieceMeasurementKey(index)] ?? const {});
          final originalMeasurements = (original['measurements'] as Map? ??
                  const {})
              .map((key, value) => MapEntry(key.toString(), value.toString()));
          if (!_sameStringMap(measurements, originalMeasurements) &&
              measurements.isNotEmpty) {
            patch['measurements'] = measurements;
          }
        }
        if (patch.isNotEmpty) {
          changedPieces.add({'pieceId': pieceId, 'patch': patch});
        }
      }

      final addedPieces = <Map<String, dynamic>>[];
      for (var index = 0; index < piecesCount; index++) {
        if (_pieceIdsByIndex[index] != null ||
            pieceTypes[index].trim().isEmpty) {
          continue;
        }
        final productTypeId = _productTypeIdForPiece(index);
        final fabricCode = fabricCodeControllers[index].text.trim();
        if (productTypeId == null || productTypeId <= 0 || fabricCode.isEmpty) {
          _showMessage('أكمل نوع القطعة وكود القماش للقطعة الجديدة.');
          return;
        }
        _addOperationIdsByIndex[index] ??= _newOperationId();
        final quote = _pricingQuotes[index];
        addedPieces.add({
          'addOperationId': _addOperationIdsByIndex[index],
          'productTypeId': productTypeId,
          'officialMeasurements': quote?.officialMeasurements ??
              _officialPricingMeasurements(index),
          'measurementCostQuoteVersion': quote?.measurementCostQuoteVersion,
          'fabricCode': fabricCode,
          'fabricType': _nullableText(fabricTypeControllers[index]),
          'fabricColor': _nullableText(fabricColorControllers[index]),
          'measurements': _legacyPricingMeasurements(index),
          'catalogNumber': _nullableText(catalogNumberControllers[index]),
          'request1': _nullableText(notes1Controllers[index]),
          'request2': _nullableText(notes2Controllers[index]),
          'specialRequest': _nullableText(specialRequestsControllers[index]),
        });
      }

      final delivery = deliveryDateController.text.trim();
      final detailsChanged = delivery != (_initialEditDeliveryDate ?? '');
      if (detailsChanged &&
          delivery.isNotEmpty &&
          DateTime.tryParse(delivery) == null) {
        _showMessage('أدخل تاريخ استلام صحيحاً قبل الحفظ.');
        return;
      }
      if (changedPieces.isEmpty &&
          addedPieces.isEmpty &&
          _cancelledEditPieces.isEmpty &&
          !detailsChanged) {
        saveState = SalesSaveState.savedLocked;
        _showMessage('لا توجد تغييرات لحفظها.');
        if (mounted) setState(() {});
        return;
      }

      _pendingEditPayload = {
        'editOperationId': _newOperationId(),
        'expectedVersion': version,
        if (detailsChanged)
          'details': {
            'setDeliveryDate': true,
            'deliveryDate': delivery.isEmpty
                ? null
                : DateTime.tryParse(delivery)?.toUtc().toIso8601String(),
          },
        'changedPieces': changedPieces,
        'addedPieces': addedPieces,
        'cancelledPieces': [
          for (final entry in _cancelledEditPieces.entries)
            {'pieceId': entry.key, 'reason': entry.value},
        ],
      };
    }

    setState(() => saveState = SalesSaveState.updating);
    FocusScope.of(context).unfocus();
    try {
      final updated = await _api.postObject(
          '/orders/$orderId/tailoring-edit', _pendingEditPayload!);
      if (!mounted) return;
      _pendingEditPayload = null;
      _installTailoringEditSnapshot(updated, saved: true);
      _showMessage('تم تحديث الطلب $savedOrderNumber بنجاح.');
    } on ApiClientException catch (error) {
      if (_isStaleMeasurementCostQuote(error)) {
        _pendingEditPayload = null;
        _invalidateMeasurementCostQuotes();
        _showMessage(error.message);
      } else if (error.statusCode == 409) {
        _pendingEditPayload = null;
        saveState = SalesSaveState.savedEdit;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content:
                const Text('تعارض إصدار الطلب. أعد تحميل اللقطة قبل التعديل.'),
            action: SnackBarAction(
              label: 'إعادة تحميل',
              onPressed: () => unawaited(_loadTailoringEditSnapshot(orderId)),
            ),
          ));
      } else {
        _showMessage(error.message);
      }
    } catch (error) {
      debugPrint('Tailoring order edit failed: $error');
      _showMessage('تعذر تأكيد التعديل. أعد المحاولة بالعملية نفسها.');
    } finally {
      if (saveState == SalesSaveState.updating) {
        saveState = SalesSaveState.savedEdit;
      }
      if (mounted) setState(() {});
    }
  }

  bool _isStaleMeasurementCostQuote(ApiClientException error) =>
      error.statusCode == 400 &&
      error.payload?['code'] == 'MeasurementCostQuoteStale';

  void _invalidateMeasurementCostQuotes() {
    for (var index = 0; index < piecesCount; index++) {
      if (_pieceIdsByIndex[index] == null) _invalidatePricing(index);
    }
  }

  bool _sameStringMap(Map<String, String> left, Map<String, String> right) {
    if (left.length != right.length) return false;
    return left.entries.every((entry) => right[entry.key] == entry.value);
  }

  String _newOperationId() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _prepareOrder() async {
    if (!customerFound ||
        currentCustomerId <= 0 ||
        (phoneController.text.trim() != currentCustomerPhone &&
            phoneController.text.trim() !=
                CustomerPhonePrivacy.maskForDisplay(currentCustomerPhone)) ||
        customerNameController.text.trim() != currentCustomerName ||
        customerCodeController.text.trim() != currentCustomerCode) {
      _showMessage('تحقق من اختيار العميل وبياناته قبل حفظ الطلب.');
      return;
    }
    if (currentCustomerPhone.isEmpty) {
      _showMessage('الرجاء إدخال رقم الهاتف');
      return;
    }
    if (!customerFound || currentCustomerId <= 0) {
      _showMessage('أنشئ العميل أولاً من زر إنشاء عميل ثم احفظ الطلب.');
      return;
    }
    final total =
        double.tryParse(totalAmountController.text.trim().replaceAll(',', '.'));
    final discount = double.tryParse(
            discountAmountController.text.trim().replaceAll(',', '.')) ??
        0;
    final advance = double.tryParse(
            paidAmountController.text.trim().replaceAll(',', '.')) ??
        0;
    if (total == null ||
        total < 0 ||
        discount < 0 ||
        advance < 0 ||
        discount + advance > total) {
      _showMessage('تحقق من الإجمالي والخصم والدفعة المقدمة.');
      return;
    }
    if (advance > 0 && _cashAccountId == null) {
      final defaultCashAccount = await _resolveOfficialAdvanceCashAccount();
      if (!mounted) return;
      if (defaultCashAccount == null) {
        _showMessage(switch (_cashAccountAvailability) {
          CashAccountAvailability.failed =>
            'تعذر تحميل الحسابات النقدية، ولا يمكن تسجيل الدفعة المقدمة الآن.',
          CashAccountAvailability.unavailable =>
            'لا يوجد حساب نقدي عام مفعّل لاستلام العربون. يرجى مراجعة إعدادات الحسابات النقدية.',
          _ =>
            'لا يوجد حساب نقدي عام مفعّل لاستلام العربون. يرجى مراجعة إعدادات الحسابات النقدية.',
        });
        return;
      }
      _cashAccountId = defaultCashAccount;
    }
    final items = <Map<String, dynamic>>[];
    for (var index = 0; index < pieceTypes.length; index++) {
      final productTypeId = _productTypeIdForPiece(index);
      if (productTypeId == null || productTypeId <= 0) {
        _showMessage('تعذر إنشاء الطلب: نوع القطعة غير مرتبط بمعرف رسمي.');
        return;
      }
      final quantity = int.tryParse(quantityControllers[index].text.trim());
      if (quantity == null || quantity <= 0) {
        _showMessage('أدخل عددًا صحيحًا للقطعة رقم ${index + 1}.');
        return;
      }
      final calculatedConsumption = _calculatedConsumptions[index];
      if (pieceTypes[index].isNotEmpty && calculatedConsumption == null) {
        _showMessage(_consumptionMessages[index].isEmpty
            ? 'تعذر حساب استهلاك القطعة رقم ${index + 1} من القواعد الرسمية.'
            : _consumptionMessages[index]);
        return;
      }
      final fabricCode = fabricCodeControllers[index].text.trim();
      final quote = _pricingQuotes[index];
      if (pieceTypes[index].isEmpty ||
          fabricCode.isEmpty ||
          quote == null ||
          !quote.isReady) {
        _showMessage(quote?.reason ??
            'تعذر احتساب سعر القطعة رقم ${index + 1}. أكمل بيانات القطعة والقماش.');
        return;
      }
      final fabricType = fabricTypeControllers[index].text.trim();
      final fabricColor = fabricColorControllers[index].text.trim();
      final catalogNumber = catalogNumberControllers[index].text.trim();
      final hasFabric = fabricCode.isNotEmpty ||
          fabricType.isNotEmpty ||
          fabricColor.isNotEmpty;
      final request1 = _nullableText(notes1Controllers[index]);
      final request2 = _nullableText(notes2Controllers[index]);
      final specialRequest = _nullableText(specialRequestsControllers[index]);
      final measurementMap =
          Map<String, dynamic>.from(_legacyPricingMeasurements(index));
      if (catalogNumber.isNotEmpty) {
        measurementMap['_catalogNumber'] = catalogNumber;
      }
      if (calculatedConsumption != null) {
        measurementMap['_consumption'] =
            calculatedConsumption.toStringAsFixed(2);
      }
      if (_consumptionUnits[index].isNotEmpty) {
        measurementMap['_consumptionUnit'] = _consumptionUnits[index];
      }
      if (fabricCode.isNotEmpty) {
        measurementMap['fabricCode'] = fabricCode;
      }
      if (fabricType.isNotEmpty) {
        measurementMap['fabricType'] = fabricType;
      }
      if (fabricColor.isNotEmpty) {
        measurementMap['fabricColor'] = fabricColor;
      }
      if (request1 != null) {
        measurementMap['request1'] = request1;
      }
      if (request2 != null) {
        measurementMap['request2'] = request2;
      }
      if (specialRequest != null) {
        measurementMap['specialRequest'] = specialRequest;
      }
      items.add({
        'pieceType': pieceTypes[index],
        'productTypeId': productTypeId,
        'quantity': quantity,
        'fabricCode': fabricCode.isEmpty ? null : fabricCode,
        'fabricType': fabricType.isEmpty ? null : fabricType,
        'fabricColor': fabricColor.isEmpty ? null : fabricColor,
        'catalogNumber': catalogNumber.isEmpty ? null : catalogNumber,
        'consumption': calculatedConsumption,
        'consumptionUnit':
            _consumptionUnits[index].isEmpty ? null : _consumptionUnits[index],
        'request1': request1,
        'request2': request2,
        'specialRequest': specialRequest,
        'notes1': null,
        'notes2': null,
        'measurementSnapshot': jsonEncode(measurementMap),
        'officialMeasurements': quote.officialMeasurements,
        'measurementCostQuoteVersion': quote.measurementCostQuoteVersion,
        if (hasFabric)
          'fabric': {
            'fabricCode': fabricCode.isEmpty ? null : fabricCode,
            'fabricType': fabricType.isEmpty ? null : fabricType,
            'fabricColor': fabricColor.isEmpty ? null : fabricColor,
            'quantity': calculatedConsumption == null
                ? quantity
                : calculatedConsumption * quantity,
            'unit': _consumptionUnits[index].isEmpty
                ? 'Piece'
                : _consumptionUnits[index],
            'unitCost': quote.inchPrice,
          },
      });
    }
    _ensureRequestReference();
    final delivery = deliveryDateController.text.trim();
    final payload = {
      'customerId': currentCustomerId,
      'orderDate': DateTime.now().toUtc().toIso8601String(),
      'deliveryDate': delivery.isEmpty
          ? null
          : DateTime.tryParse(delivery)?.toUtc().toIso8601String(),
      'totalAmount': total,
      'discountAmount': discount,
      'advancePayment': advance,
      'urgencyStatus': 'Normal',
      'saleCategory': 'TailoringOrder',
      'paymentMethod': advance > 0 ? 'Cash' : null,
      if (advance > 0) 'cashAccountId': _cashAccountId,
      'requestReference': _orderRequestReference,
      'items': items,
    };

    _pendingCreatePayload = payload;
  }

  void _handleGeneralCashAccountChanged() {
    if (!mounted) return;
    setState(() {
      _cashAccountId = _generalCashAccountState.accountId;
      _cashAccountAvailability = switch (_generalCashAccountState.status) {
        GeneralCashAccountStatus.loading => CashAccountAvailability.loading,
        GeneralCashAccountStatus.ready => CashAccountAvailability.ready,
        GeneralCashAccountStatus.unavailable =>
          CashAccountAvailability.unavailable,
        GeneralCashAccountStatus.failed => CashAccountAvailability.failed,
        GeneralCashAccountStatus.notLoaded => CashAccountAvailability.loading,
      };
    });
  }

  Future<int?> _resolveOfficialAdvanceCashAccount() async {
    try {
      final generalCashAccount = await _generalCashAccountState.ensureLoaded();
      if (generalCashAccount == null) {
        if (mounted) {
          setState(() =>
              _cashAccountAvailability = CashAccountAvailability.unavailable);
        }
        return null;
      }

      if (mounted) {
        setState(() {
          _cashAccountId = generalCashAccount.id;
          _cashAccountAvailability = CashAccountAvailability.ready;
        });
      }
      return generalCashAccount.id;
    } catch (_) {
      if (mounted) {
        setState(
            () => _cashAccountAvailability = CashAccountAvailability.failed);
      }
      return null;
    }
  }

  String? _nullableText(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  void _updateRemainingAmount(String _) {
    final total = double.tryParse(
            totalAmountController.text.trim().replaceAll(',', '.')) ??
        0;
    final discount = double.tryParse(
            discountAmountController.text.trim().replaceAll(',', '.')) ??
        0;
    final paid = double.tryParse(
            paidAmountController.text.trim().replaceAll(',', '.')) ??
        0;
    remainingAmountController.text =
        (total - discount - paid).toStringAsFixed(2);
  }

  void _syncDeliveryDaysFromDate(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      if (deliveryDaysController.text.trim().isNotEmpty) {
        deliveryDaysController.clear();
      }
      return;
    }

    final parsedDate = DateTime.tryParse(trimmed);
    if (parsedDate == null) {
      return;
    }

    final baseDate = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    final deltaDays = parsedDate.difference(baseDate).inDays;
    final nextDaysValue = deltaDays >= 0 ? deltaDays.toString() : '';
    if (deliveryDaysController.text.trim() != nextDaysValue) {
      deliveryDaysController.text = nextDaysValue;
    }
  }

  void _applyDeliveryDaysShortcut(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return;
    }

    final days = int.tryParse(trimmed);
    if (days == null || days < 0) {
      return;
    }

    final nextDate = calculateDeliveryDateFromDays(days);
    final nextDateText = intl.DateFormat('yyyy-MM-dd').format(nextDate);
    if (deliveryDateController.text.trim() != nextDateText) {
      deliveryDateController.text = nextDateText;
    }
  }

  void _recalculateOrderTotal() {
    var hasUnpricedActive = false;
    var total = 0.0;
    var profit = 0.0;
    for (var index = 0; index < _pricingQuotes.length; index++) {
      final quote = _pricingQuotes[index];
      final isActive = _pieceIdsByIndex[index] == null &&
          (_activePieceIndices.contains(index) ||
              pieceTypes[index].trim().isNotEmpty ||
              fabricCodeControllers[index].text.trim().isNotEmpty);
      if (quote?.isReady == true) {
        total += quote!.finalPriceTotal;
        final quantity =
            int.tryParse(quantityControllers[index].text.trim()) ?? 0;
        if (quantity > 0) {
          profit += (quote.pieceProfitValuePerPiece +
                  quote.globalProfitValuePerPiece) *
              quantity;
        }
      } else if (isActive) {
        hasUnpricedActive = true;
      }
    }
    totalAmountController.text =
        hasUnpricedActive ? '0.00' : total.toStringAsFixed(2);
    totalAmount = totalAmountController.text;
    profitAmountController.text =
        hasUnpricedActive ? '0.00' : profit.toStringAsFixed(2);
    profitAmount = profitAmountController.text;
    _updateRemainingAmount('');
    if (mounted) setState(() {});
  }

  void _invalidatePricing(int pieceIndex) {
    if (pieceIndex >= _pricingVersions.length) return;
    _pricingVersions[pieceIndex]++;
    _pricingQuotes[pieceIndex] = null;
    _recalculateOrderTotal();
    _notifyPieceChanged(pieceIndex);
  }

  Future<void> _schedulePricing(int pieceIndex) async {
    final epoch = _draftEpoch;
    if (!_isCurrentDraft(epoch, pieceIndex)) return;
    final version = ++_pricingVersions[pieceIndex];
    _pricingQuotes[pieceIndex] = null;
    _recalculateOrderTotal();
    _notifyPieceChanged(pieceIndex);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!_isCurrentDraft(epoch, pieceIndex) ||
        version != _pricingVersions[pieceIndex]) {
      return;
    }
    await _requestPricing(pieceIndex, version, epoch);
  }

  Future<void> _requestPricing(int pieceIndex, int version, int epoch) async {
    final productTypeId = _productTypeIdForPiece(pieceIndex);
    final fabricCode = fabricCodeControllers[pieceIndex].text.trim();
    final quantity =
        int.tryParse(quantityControllers[pieceIndex].text.trim()) ?? 0;
    final totalConsumption = _calculatedConsumptions[pieceIndex];
    final unit = _consumptionUnits[pieceIndex];
    if (productTypeId == null ||
        fabricCode.isEmpty ||
        quantity <= 0 ||
        totalConsumption == null) {
      return;
    }
    bool isCurrent() =>
        _isCurrentDraft(epoch, pieceIndex) &&
        version == _pricingVersions[pieceIndex];
    const unavailable = 'تعذر الاتصال بمحرك التسعير المركزي.';
    _SalesPricingQuote quote;
    try {
      final resolved =
          await _resolveMeasurementsForPricingQuote(pieceIndex, productTypeId);
      if (!isCurrent()) return;
      if (resolved.blockingReason != null) {
        quote = _SalesPricingQuote.notReady(resolved.blockingReason!);
      } else {
        final officialMeasurements = resolved.officialMeasurements;
        final response = await http.post(
          Uri.parse('$_baseUrl/pricing-engine/calculate?tailoring=true'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'productTypeId': productTypeId,
            'fabricCode': fabricCode,
            'consumption': totalConsumption,
            'consumptionUnit': unit,
            'quantity': quantity,
            'officialMeasurements': officialMeasurements,
            'pieceProfitPercentage': 0,
            'globalProfitPercentage': 0,
          }),
        );
        if (!isCurrent()) return;
        final decoded =
            response.body.isEmpty ? null : jsonDecode(response.body);
        if (response.statusCode >= 200 &&
            response.statusCode < 300 &&
            decoded is Map<String, dynamic>) {
          quote = _SalesPricingQuote.fromJson(decoded, officialMeasurements);
        } else {
          final message = decoded is Map ? decoded['message'] : null;
          quote = _SalesPricingQuote.notReady(
            message is String && message.trim().isNotEmpty
                ? message
                : unavailable,
          );
        }
      }
    } catch (_) {
      quote = _SalesPricingQuote.notReady(unavailable);
    }
    if (!isCurrent()) return;
    _updatePieceViewState(pieceIndex, () {
      _pricingQuotes[pieceIndex] = quote;
      _recalculateOrderTotal();
    });
  }

  static const _pricingFieldPrefix = '_officialPricingField:';

  Map<String, String> _legacyPricingMeasurements(int index) => {
        for (final entry
            in (measurementValuesByType[_pieceMeasurementKey(index)] ??
                    const <String, String>{})
                .entries)
          if (!entry.key.startsWith(_pricingFieldPrefix))
            entry.key: entry.value,
      };

  List<Map<String, num>> _officialPricingMeasurements(int index) {
    final values =
        measurementValuesByType[_pieceMeasurementKey(index)] ?? const {};
    final results = <Map<String, num>>[];
    for (final entry in values.entries) {
      if (!entry.key.startsWith(_pricingFieldPrefix)) continue;
      final id = int.tryParse(entry.key.substring(_pricingFieldPrefix.length));
      final value = num.tryParse(entry.value.replaceAll(',', '.'));
      if (id != null &&
          id > 0 &&
          value != null &&
          value.isFinite &&
          value >= 0) {
        results.add({'measurementFieldId': id, 'value': value});
      }
    }
    return results;
  }

  Future<List<Map<String, dynamic>>?> _requiredPricingFields(
      int productTypeId) async {
    try {
      final response = await http.get(Uri.parse(
          '$_baseUrl/pricing-engine/tailoring-measurements/$productTypeId'));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is List)
          return body.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<
          ({
            List<Map<String, num>> officialMeasurements,
            String? blockingReason
          })>
      _resolveMeasurementsForPricingQuote(int index, int productTypeId) async {
    if (_pieceIdsByIndex[index] != null) {
      return (
        officialMeasurements: _officialPricingMeasurements(index),
        blockingReason: null,
      );
    }
    final values =
        measurementValuesByType[_pieceMeasurementKey(index)] ?? const {};
    final required = await _requiredPricingFields(productTypeId);
    if (required == null) {
      return (
        officialMeasurements: const <Map<String, num>>[],
        blockingReason: 'تعذر تحميل حقول القياسات الرسمية للتسعير.',
      );
    }
    if (required.isEmpty) {
      return (
        officialMeasurements: const <Map<String, num>>[],
        blockingReason: null,
      );
    }
    final requiredIds = {
      for (final field in required)
        if ((field['measurementFieldId'] as num?)?.toInt() case final id?
            when id > 0)
          id,
    };
    final catalog = (await _referenceCache.load())
        .measurementFields
        .where((field) => field.productTypeId == productTypeId)
        .toList();
    final activeCatalog = catalog.where((field) => field.isRequired).toList();
    final results = <Map<String, num>>[];
    final boundIds = <int>{};
    for (final entry in values.entries) {
      if (!entry.key.startsWith(_pricingFieldPrefix)) continue;
      final id = int.tryParse(entry.key.substring(_pricingFieldPrefix.length));
      final value = num.tryParse(entry.value.replaceAll(',', '.'));
      if (id != null &&
          requiredIds.contains(id) &&
          value != null &&
          value.isFinite &&
          value >= 0) {
        results.add({'measurementFieldId': id, 'value': value});
        boundIds.add(id);
      }
    }
    for (final field in required) {
      final id = (field['measurementFieldId'] as num?)?.toInt();
      if (id == null || id <= 0 || boundIds.contains(id)) {
        continue;
      }
      final profileId = (field['measurementProfileId'] as num?)?.toInt();
      final directName = field['nameAr']?.toString().trim() ?? '';
      final matches = catalog.where((candidate) =>
          candidate.measurementFieldId == id &&
          (profileId == null || candidate.measurementProfileId == profileId));
      final label =
          matches.length == 1 ? matches.single.nameAr.trim() : directName;
      if (label.isEmpty) continue;
      final rawValue = values[label] ??
          values.entries
              .where((entry) =>
                  !entry.key.startsWith(_pricingFieldPrefix) &&
                  entry.key.trim() == label)
              .map((entry) => entry.value)
              .firstOrNull;
      final parsed = num.tryParse(rawValue?.replaceAll(',', '.') ?? '');
      final candidates = activeCatalog.isNotEmpty ? activeCatalog : catalog;
      final isUnambiguous = candidates.isEmpty ||
          candidates
                  .where((candidate) => candidate.nameAr.trim() == label)
                  .length <=
              1;
      if (parsed != null && parsed.isFinite && parsed >= 0) {
        if (isUnambiguous) {
          values['$_pricingFieldPrefix$id'] =
              rawValue!.trim().replaceAll(',', '.');
          results.add({'measurementFieldId': id, 'value': parsed});
          boundIds.add(id);
        } else {
          return (
            officialMeasurements: results,
            blockingReason:
                'القياس الظاهر «$label» غير مربوط بمعرفه الرسمي للتسعير. افتح المقاسات لحفظ القياس الرسمي.',
          );
        }
      }
    }
    return (officialMeasurements: results, blockingReason: null);
  }

  Future<void> _showSavedReceiptPrompt(int orderId) async {
    if (!mounted || _receiptPromptShownForOrderId == orderId) return;
    _receiptPromptShownForOrderId = orderId;
    final approved = await TailoringOrderDocumentsPrinting.confirm(
      context,
      'تم حفظ الطلب بنجاح. هل تريد طباعة إيصال الطلب الآن؟',
      approveText: 'نعم، طباعة الإيصال',
    );
    if (!approved || !mounted) return;
    try {
      final printed = await TailoringOrderDocumentsPrinting.printInitialReceipt(
          context, orderId);
      if (printed && mounted) {
        setState(() => _receiptPrintSucceededForSession = true);
      }
    } catch (_) {
      if (mounted) _showMessage('تعذر تحميل بيانات الطلب المحفوظ.');
    }
  }

  void _showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _fullCustomerPhoneSearchTerm(String term) {
    final normalized = term.trim();
    if (normalized.isEmpty) return '';
    final masked = CustomerPhonePrivacy.maskForDisplay(currentCustomerPhone);
    return normalized == masked ? currentCustomerPhone.trim() : normalized;
  }

  void _fillCustomerControllers() {
    customerNameController.text = currentCustomerName;
    customerCodeController.text = currentCustomerCode;
    customerIdController.text =
        currentCustomerId > 0 ? '$currentCustomerId' : '';
    phoneController.text =
        CustomerPhonePrivacy.maskForDisplay(currentCustomerPhone);
    currentPointsController.text = currentPoints;
    accumulatedPointsController.text = accumulatedPoints;
    treeCustomerCountController.text = treeCustomerCount;
  }

  void _updateCurrentOrderPoints() {
    var total = 0.0;
    for (var index = 0; index < _expectedLoyaltyPoints.length; index++) {
      final points = _expectedLoyaltyPoints[index];
      final quantity = index < quantityControllers.length
          ? int.tryParse(quantityControllers[index].text.trim()) ?? 0
          : 0;
      if (points != null && quantity > 0) {
        total += points * quantity;
      }
    }
    currentPoints = _formatCustomerNumber(total);
    currentPointsController.text = currentPoints;
  }

  Future<void> loadSelectedCustomer() async {
    _fillCustomerControllers();
    await loadMeasurementPreview();
  }

  Future<bool> _restorePersistedSession() =>
      _persistedSessionRestoreFuture ??= _restorePersistedSessionOnce();

  Future<bool> _restorePersistedSessionOnce() async {
    final epoch = _draftEpoch;
    final raw = await _queueSessionStorage(
        () => _sessionStorage.read(key: _activeSessionStorageKey));
    if (!mounted || epoch != _draftEpoch || raw == null || raw.trim().isEmpty)
      return false;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>)
      throw const FormatException('Invalid sales session');
    if (decoded['saveState'] == SalesSaveState.savedLocked.name) {
      await _clearPersistedSession();
      return false;
    }
    if (decoded['schemaVersion'] != 2)
      throw const FormatException('Unsupported sales session');
    final draft = _SalesDraft.fromJson(decoded);
    final payload = draft.createPayload;
    if (payload != null &&
        (draft.requestReference == null ||
            draft.requestReference!.trim().isEmpty ||
            draft.requestReference != payload['requestReference'] ||
            draft.customerId <= 0 ||
            draft.customerId != payload['customerId'] ||
            payload['saleCategory'] != 'TailoringOrder')) {
      throw const FormatException('Inconsistent pending order identity');
    }
    setState(() {
      _applyDraftToCurrentState(draft);
      if (payload != null) {
        saveState = SalesSaveState.pendingVerification;
      } else if (decoded['saveState'] == SalesSaveState.createRejected.name) {
        saveState = SalesSaveState.createRejected;
      }
    });
    return true;
  }

  Future<void> _saveCurrentSessionToStorage(
      {bool includeSaving = false, bool createRejected = false}) async {
    if (saveState == SalesSaveState.savedLocked) {
      await _writeSavedMarker();
      return;
    }
    if (_savingOrder && !includeSaving) return;
    if (!_hasMeaningfulSessionData()) {
      await _clearPersistedSession();
      return;
    }

    final draft = _captureDraft(_nextSessionNumber);
    final record = draft.toJson();
    if (_pendingCreatePayload != null) {
      record['saveState'] = SalesSaveState.pendingVerification.name;
      record['createMayHaveBeenSent'] = true;
      record['createResultReceived'] = false;
    } else if (createRejected || saveState == SalesSaveState.createRejected) {
      record['saveState'] = SalesSaveState.createRejected.name;
    }
    final payload = jsonEncode(record);
    await _queueSessionStorage(() =>
        _sessionStorage.write(key: _activeSessionStorageKey, value: payload));
  }

  Future<void> _clearPersistedSession() => _queueSessionStorage(
      () => _sessionStorage.delete(key: _activeSessionStorageKey));

  Future<void> _persistEditableSessionQuietly() async {
    if (_isTailoringEdit ||
        _isInitialLoading ||
        _savingOrder ||
        _pendingCreatePayload != null ||
        saveState == SalesSaveState.savedLocked) {
      return;
    }
    try {
      await _saveCurrentSessionToStorage();
    } catch (error) {
      debugPrint('Failed to persist sales session: $error');
    }
  }

  bool _isCurrentDraft(int epoch, [int? pieceIndex]) =>
      mounted &&
      _draftEditable &&
      epoch == _draftEpoch &&
      (pieceIndex == null ||
          (pieceIndex >= 0 && pieceIndex < pieceTypes.length));

  Future<T> _queueSessionStorage<T>(Future<T> Function() operation) {
    final previous = _sessionStorageQueue;
    final result = previous == null
        ? Future<T>.sync(operation)
        : previous.then((_) => operation());
    late final Future<void> tail;
    tail = result
        .then<void>((_) {}, onError: (Object error, StackTrace stack) {})
        .whenComplete(() {
      if (identical(_sessionStorageQueue, tail)) _sessionStorageQueue = null;
    });
    _sessionStorageQueue = tail;
    return result;
  }

  Future<void> _writeSavedMarker() {
    final payload = jsonEncode({
      'saveState': SalesSaveState.savedLocked.name,
      'orderId': savedOrderId,
      'orderNumber': savedOrderNumber,
      'customerId': savedCustomerId,
      'requestReference': savedRequestReference,
    });
    return _queueSessionStorage(() =>
        _sessionStorage.write(key: _activeSessionStorageKey, value: payload));
  }

  void _ensureRequestReference() {
    _orderRequestReference ??=
        'ORD-UI-${base64Url.encode(List<int>.generate(24, (_) => Random.secure().nextInt(256)))}';
  }

  void _applyDraftToCurrentState(_SalesDraft draft) {
    _clearCurrentSession();
    _orderRequestReference = draft.requestReference;
    _pendingCreatePayload = draft.createPayload;
    currentCustomerId = draft.customerId;
    customerFound = draft.customerFound;
    currentCustomerName = draft.customerName;
    currentCustomerCode = draft.customerCode;
    currentCustomerPhone = draft.phone;
    piecesCount = draft.pieceTypes.length;
    _selectedPieceIndex = null;
    _resizePieceControllers(piecesCount);
    pieceTypes.setAll(0, draft.pieceTypes);
    _setControllerValues(quantityControllers, draft.quantities);
    _setControllerValues(fabricCodeControllers, draft.fabricCodes);
    _setControllerValues(fabricTypeControllers, draft.fabricTypes);
    _setControllerValues(fabricColorControllers, draft.fabricColors);
    _setControllerValues(catalogNumberControllers, draft.catalogNumbers);
    _setControllerValues(availableInchesControllers, draft.availableInches);
    _setControllerValues(notes1Controllers, draft.notes1);
    _setControllerValues(notes2Controllers, draft.notes2);
    _setControllerValues(specialRequestsControllers, draft.specialRequests);
    customerNameController.text = draft.customerName;
    customerCodeController.text = draft.customerCode;
    customerIdController.text =
        draft.customerId == 0 ? '' : '${draft.customerId}';
    phoneController.text = CustomerPhonePrivacy.maskForDisplay(draft.phone);
    referrerController.text = draft.referrer;
    relationshipController.text = draft.relationship;
    currentPoints = '0';
    accumulatedPoints = '0';
    treeCustomerCount = '0';
    currentPointsController.text = currentPoints;
    accumulatedPointsController.text = accumulatedPoints;
    treeCustomerCountController.text = treeCustomerCount;
    totalAmountController.text = draft.total;
    totalAmount = draft.total;
    paidAmount = draft.paid;
    discountAmount = draft.discount;
    remainingAmount = draft.remaining;
    deliveryDate = draft.deliveryDate;
    paidAmountController.text = draft.paid;
    discountAmountController.text = draft.discount;
    remainingAmountController.text = draft.remaining;
    deliveryDateController.text = draft.deliveryDate;
    _syncDeliveryDaysFromDate(deliveryDateController.text);
    measurementValuesByType
      ..clear()
      ..addAll({
        for (final entry in draft.measurements.entries)
          entry.key: Map<String, String>.from(entry.value),
      });
  }

  void _syncPieceTypesWithCount() {
    while (pieceTypes.length < piecesCount) {
      pieceTypes.add(_defaultPieceType);
      _pieceIdsByIndex.add(null);
      _addOperationIdsByIndex.add(null);
      _pieceRevisions.add(ValueNotifier<int>(0));
      _pieceFocusNodes.add(_PieceFocusNodes(pieceTypes.length - 1));
      _activePieceIndices.add(pieceTypes.length - 1);
      quantityControllers.add(TextEditingController(text: '1'));
      fabricCodeControllers.add(TextEditingController());
      fabricTypeControllers.add(TextEditingController());
      fabricColorControllers.add(TextEditingController());
      catalogNumberControllers.add(TextEditingController());
      availableInchesControllers.add(TextEditingController());
      notes1Controllers.add(TextEditingController());
      notes2Controllers.add(TextEditingController());
      specialRequestsControllers.add(TextEditingController());
      _calculatedConsumptions.add(null);
      _consumptionUnits.add('');
      _consumptionMessages.add('');
      _pricingQuotes.add(null);
      _pricingVersions.add(0);
      _expectedLoyaltyPoints.add(0);
      _expectedLoyaltyPointVersions.add(0);
    }
    if (pieceTypes.length > piecesCount) {
      _pieceIdsByIndex.removeRange(piecesCount, _pieceIdsByIndex.length);
      _addOperationIdsByIndex.removeRange(
          piecesCount, _addOperationIdsByIndex.length);
      for (final controllers in [
        quantityControllers,
        fabricCodeControllers,
        fabricTypeControllers,
        fabricColorControllers,
        catalogNumberControllers,
        availableInchesControllers,
        notes1Controllers,
        notes2Controllers,
        specialRequestsControllers,
      ]) {
        for (final controller in controllers.sublist(piecesCount)) {
          controller.dispose();
        }
        controllers.removeRange(piecesCount, controllers.length);
      }
      pieceTypes.removeRange(piecesCount, pieceTypes.length);
      _calculatedConsumptions.removeRange(
          piecesCount, _calculatedConsumptions.length);
      _consumptionUnits.removeRange(piecesCount, _consumptionUnits.length);
      _consumptionMessages.removeRange(
          piecesCount, _consumptionMessages.length);
      _pricingQuotes.removeRange(piecesCount, _pricingQuotes.length);
      _pricingVersions.removeRange(piecesCount, _pricingVersions.length);
      _expectedLoyaltyPoints.removeRange(
          piecesCount, _expectedLoyaltyPoints.length);
      _expectedLoyaltyPointVersions.removeRange(
          piecesCount, _expectedLoyaltyPointVersions.length);
      for (final revision in _pieceRevisions.sublist(piecesCount)) {
        revision.dispose();
      }
      _pieceRevisions.removeRange(piecesCount, _pieceRevisions.length);
      for (final focusNodes in _pieceFocusNodes.sublist(piecesCount)) {
        focusNodes.dispose();
      }
      _pieceFocusNodes.removeRange(piecesCount, _pieceFocusNodes.length);
      _activePieceIndices.removeWhere((index) => index >= piecesCount);
    }
  }

  void _notifyPieceChanged(int pieceIndex) {
    if (!mounted || pieceIndex < 0 || pieceIndex >= _pieceRevisions.length) {
      return;
    }
    _pieceRevisions[pieceIndex].value++;
  }

  void _updatePieceViewState(int pieceIndex, VoidCallback update) {
    update();
    _notifyPieceChanged(pieceIndex);
  }

  void _selectPiece(int pieceIndex) {
    if (_selectedPieceIndex == pieceIndex) return;
    final previousPieceIndex = _selectedPieceIndex;
    _selectedPieceIndex = pieceIndex;
    if (previousPieceIndex != null) {
      _notifyPieceChanged(previousPieceIndex);
    }
    _notifyPieceChanged(pieceIndex);
  }

  Future<void> _loadExpectedLoyaltyPoints(int pieceIndex) async {
    final epoch = _draftEpoch;
    if (!_isCurrentDraft(epoch, pieceIndex)) return;
    if (pieceIndex >= pieceTypes.length ||
        pieceIndex >= _expectedLoyaltyPoints.length) {
      return;
    }
    final version = ++_expectedLoyaltyPointVersions[pieceIndex];
    final productTypeId = _productTypeIdForPiece(pieceIndex);
    if (productTypeId == null) {
      if (mounted) {
        _updatePieceViewState(pieceIndex, () {
          _expectedLoyaltyPoints[pieceIndex] = 0;
          _updateCurrentOrderPoints();
        });
      }
      return;
    }
    if (mounted) {
      _updatePieceViewState(pieceIndex, () {
        _expectedLoyaltyPoints[pieceIndex] = null;
        _updateCurrentOrderPoints();
      });
    }
    try {
      final points = await _loyaltyPointRequests.putIfAbsent(
        productTypeId,
        () => _loyaltyRepository.evaluateOfficialProductPoints(
          productTypeId: productTypeId,
        ),
      );
      if (!_isCurrentDraft(epoch, pieceIndex) ||
          pieceIndex >= pieceTypes.length ||
          version != _expectedLoyaltyPointVersions[pieceIndex] ||
          _productTypeIdForPiece(pieceIndex) != productTypeId) {
        return;
      }
      _updatePieceViewState(pieceIndex, () {
        _expectedLoyaltyPoints[pieceIndex] = points;
        _updateCurrentOrderPoints();
      });
    } catch (error) {
      _loyaltyPointRequests.remove(productTypeId);
      debugPrint('Failed to load expected loyalty points: $error');
      if (_isCurrentDraft(epoch, pieceIndex) &&
          pieceIndex < _expectedLoyaltyPoints.length &&
          version == _expectedLoyaltyPointVersions[pieceIndex]) {
        _updatePieceViewState(pieceIndex, () {
          _expectedLoyaltyPoints[pieceIndex] = 0;
          _updateCurrentOrderPoints();
        });
      }
    }
  }

  String _formatExpectedLoyaltyPoints(double? points) {
    if (points == null) return '...';
    return points == points.roundToDouble()
        ? points.toStringAsFixed(0)
        : points.toStringAsFixed(2);
  }

  Future<bool> _loadFabricStockData() async {
    final epoch = _draftEpoch;
    try {
      final response = await http.get(Uri.parse('$_baseUrl/inventory/fabrics'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        return false;
      }
      final entries = decoded.whereType<Map<String, dynamic>>();
      final nextStock = <String, _FabricStockSnapshot>{};
      for (final entry in entries) {
        final code = (entry['fabricCode'] ??
                entry['FabricCode'] ??
                entry['itemCode'] ??
                entry['ItemCode'])
            ?.toString();
        if (code == null || code.trim().isEmpty) {
          continue;
        }
        final normalizedCode = code.trim().toUpperCase();
        final quantityInchRaw = entry['availableInches'] ??
            entry['AvailableInches'] ??
            entry['quantityInch'] ??
            entry['QuantityInch'] ??
            entry['availableQuantity'] ??
            entry['AvailableQuantity'];
        final quantityInch =
            double.tryParse(quantityInchRaw?.toString() ?? '') ?? 0;
        nextStock[normalizedCode] = _FabricStockSnapshot(
          fabricType: (entry['fabricType'] ??
                      entry['FabricType'] ??
                      entry['fabricName'] ??
                      entry['FabricName'])
                  ?.toString() ??
              '',
          fabricColor: (entry['fabricColor'] ??
                      entry['FabricColor'] ??
                      entry['color'] ??
                      entry['Color'])
                  ?.toString() ??
              '',
          catalogNumber: (entry['catalogNumber'] ??
                      entry['CatalogNumber'] ??
                      entry['barcode'] ??
                      entry['Barcode'])
                  ?.toString() ??
              '',
          availableInches: quantityInch,
        );
      }
      if (!_isCurrentDraft(epoch)) return false;
      _fabricStockByCode
        ..clear()
        ..addAll(nextStock);
      for (var index = 0; index < piecesCount; index++) {
        _notifyPieceChanged(index);
      }
      return true;
    } catch (error) {
      debugPrint('Failed to load fabric stock: $error');
      return false;
    }
  }

  Future<void> _syncFabricDataForPiece(int pieceIndex) async {
    final epoch = _draftEpoch;
    if (!_isCurrentDraft(epoch, pieceIndex)) return;
    final code = fabricCodeControllers[pieceIndex].text.trim();
    final fabricTypeController = fabricTypeControllers[pieceIndex];
    final fabricColorController = fabricColorControllers[pieceIndex];
    final catalogController = catalogNumberControllers[pieceIndex];
    final availableController = availableInchesControllers[pieceIndex];

    if (code.isEmpty) {
      fabricTypeController.clear();
      fabricColorController.clear();
      catalogController.clear();
      availableController.clear();
      return;
    }

    final normalizedCode = code.toUpperCase();
    final snapshot = _fabricStockByCode[normalizedCode];
    if (snapshot == null) {
      if (_fabricStockByCode.isEmpty) {
        await _loadFabricStockData();
      }
      if (!_isCurrentDraft(epoch, pieceIndex) ||
          code != fabricCodeControllers[pieceIndex].text.trim()) {
        return;
      }
      final refreshed = _fabricStockByCode[normalizedCode];
      if (refreshed == null) {
        availableController.clear();
        return;
      }
      fabricTypeController.text = refreshed.fabricType;
      fabricColorController.text = refreshed.fabricColor;
      catalogController.text = refreshed.catalogNumber;
      availableController.text =
          _formatFabricAvailable(refreshed.availableInches);
      return;
    }

    fabricTypeController.text = snapshot.fabricType;
    fabricColorController.text = snapshot.fabricColor;
    catalogController.text = snapshot.catalogNumber;
    availableController.text = _formatFabricAvailable(snapshot.availableInches);
  }

  double? _calculatedConsumptionForPiece(int pieceIndex) =>
      _calculatedConsumptions[pieceIndex];

  String _pieceMeasurementKey(int pieceIndex) => 'piece_$pieceIndex';

  void _scheduleQuantityConsumption(int pieceIndex) {
    _quantityDebounceTimers.remove(pieceIndex)?.cancel();
    _quantityDebounceTimers[pieceIndex] = Timer(
      const Duration(milliseconds: 250),
      () => _calculateConsumption(pieceIndex),
    );
  }

  void _cancelQuantityDebounces() {
    for (final timer in _quantityDebounceTimers.values) {
      timer.cancel();
    }
    _quantityDebounceTimers.clear();
  }

  Future<void> _calculateConsumption(int pieceIndex) async {
    final epoch = _draftEpoch;
    if (!_isCurrentDraft(epoch, pieceIndex)) return;
    final version = ++_measurementRequestVersion;
    _consumptionRequests[pieceIndex] = version;
    bool isCurrent() =>
        _isCurrentDraft(epoch, pieceIndex) &&
        _consumptionRequests[pieceIndex] == version;
    final pieceType = pieceTypes[pieceIndex];
    final productTypeId = _productTypeIdForPiece(pieceIndex);
    if (pieceType.isEmpty || productTypeId == null) {
      if (mounted) {
        _updatePieceViewState(pieceIndex, () {
          _calculatedConsumptions[pieceIndex] = null;
          _consumptionMessages[pieceIndex] = 'نوع القطعة غير مرتبط بمصدر رسمي.';
        });
      }
      return;
    }
    final values = <String, double>{};
    final names =
        measurementValuesByType[_pieceMeasurementKey(pieceIndex)] ?? const {};
    final codes = _measurementCodesByType[pieceType.trim()] ?? const {};
    for (final entry in names.entries) {
      if (entry.key.startsWith(_pricingFieldPrefix)) continue;
      final value = double.tryParse(entry.value.replaceAll(',', '.'));
      final code = codes[entry.key] ?? entry.key;
      if (value != null && value >= 0) values[code] = value;
    }
    final sortedValues = values.entries.toList()
      ..sort((left, right) => left.key.compareTo(right.key));
    final requestKey = [
      '$productTypeId',
      ...sortedValues.map((entry) => '${entry.key}:${entry.value}'),
    ].join('|');
    if (_successfulConsumptionInputs[pieceIndex] == requestKey) {
      if (_pricingQuotes[pieceIndex]?.isReady != true &&
          fabricCodeControllers[pieceIndex].text.trim().isNotEmpty) {
        await _schedulePricing(pieceIndex);
      }
      return;
    }
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/consumption-rules/evaluate'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(
            {'productTypeId': productTypeId, 'measurements': values}),
      );
      if (!isCurrent()) return;
      final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded is Map<String, dynamic>) {
        final unit = decoded['unit']?.toString() ?? '';
        final result = double.tryParse(decoded['value']?.toString() ?? '');
        _updatePieceViewState(pieceIndex, () {
          _calculatedConsumptions[pieceIndex] = result;
          _consumptionUnits[pieceIndex] = unit;
          _consumptionMessages[pieceIndex] = '';
        });
        _successfulConsumptionInputs[pieceIndex] = requestKey;
        await _schedulePricing(pieceIndex);
      } else {
        final message = decoded is Map<String, dynamic>
            ? decoded['message']?.toString()
            : null;
        _updatePieceViewState(pieceIndex, () {
          _calculatedConsumptions[pieceIndex] = null;
          _consumptionMessages[pieceIndex] = message ?? 'تعذر حساب الاستهلاك.';
        });
        _invalidatePricing(pieceIndex);
      }
    } catch (_) {
      if (isCurrent()) {
        _updatePieceViewState(pieceIndex, () {
          _calculatedConsumptions[pieceIndex] = null;
          _consumptionMessages[pieceIndex] =
              'تعذر الاتصال بخدمة قواعد الاستهلاك.';
        });
      }
      if (isCurrent()) _invalidatePricing(pieceIndex);
    }
  }

  String _formatFabricAvailable(double value) =>
      value <= 0 ? '0' : value.toStringAsFixed(1);

  List<String> get _pieceTypeOptions => _officialPieceTypeOptions.isNotEmpty
      ? _officialPieceTypeOptions
      : _fallbackPieceTypeOptions;

  Future<void> _loadOfficialMeasurementFields(
      {bool forceRefresh = false}) async {
    final snapshot = forceRefresh
        ? await _referenceCache.forceRefresh()
        : await _referenceCache.load();
    _applyReferenceSnapshot(snapshot);
    for (var index = 0; index < pieceTypes.length; index++) {
      await _loadExpectedLoyaltyPoints(index);
      await _calculateConsumption(index);
    }
  }

  void _applyReferenceSnapshot(SalesReferenceSnapshot snapshot) {
    _loyaltyPointRequests.clear();
    for (var index = 0; index < _expectedLoyaltyPointVersions.length; index++) {
      _expectedLoyaltyPointVersions[index]++;
    }
    final nextFields = <String, List<String>>{};
    final nextCodes = <String, Map<String, String>>{};
    final nextProductTypeIds = <String, int>{};
    final ambiguousNames = <String>{};
    final productTypes = snapshot.productTypes.where((item) => item.isActive);
    final namesById = <int, String>{
      for (final item in productTypes) item.productTypeId: item.nameAr.trim(),
    };
    for (final item in productTypes) {
      final name = item.nameAr.trim();
      if (name.isEmpty || item.productTypeId <= 0) continue;
      final previous = nextProductTypeIds[name];
      if (previous != null && previous != item.productTypeId) {
        ambiguousNames.add(name);
      }
      nextProductTypeIds[name] = item.productTypeId;
    }
    nextProductTypeIds.removeWhere((name, _) => ambiguousNames.contains(name));
    for (final field in snapshot.measurementFields) {
      final pieceType = namesById[field.productTypeId] ?? '';
      if (nextProductTypeIds[pieceType] != field.productTypeId ||
          field.nameAr.trim().isEmpty) {
        continue;
      }
      nextFields.putIfAbsent(pieceType, () => <String>[]).add(field.nameAr);
      final byType = nextCodes.putIfAbsent(pieceType, () => <String, String>{});
      if (field.isRequired || !byType.containsKey(field.nameAr)) {
        byType[field.nameAr] = field.code;
      }
    }
    _officialMeasurementFieldsByType
      ..clear()
      ..addAll(nextFields
          .map((key, value) => MapEntry(key, value.toSet().toList())));
    _measurementCodesByType
      ..clear()
      ..addAll(nextCodes);
    _officialPieceTypeOptions
      ..clear()
      ..addAll(nextProductTypeIds.isNotEmpty
          ? nextProductTypeIds.keys
          : _fallbackPieceTypeOptions);
    _productTypeIdsByType
      ..clear()
      ..addAll(nextProductTypeIds);
  }

  Future<void> _refreshOfficialCatalog() async {
    if (!_draftEditable || _isRefreshingOfficialCatalog) return;
    setState(() => _isRefreshingOfficialCatalog = true);
    try {
      await _loadOfficialMeasurementFields(forceRefresh: true);
      await _loadOfficialGlobalProfitPercentage();
      if (mounted) {
        _showMessage(
            'تم تحديث أنواع القطع والقياسات والقواعد من المصدر الرسمي.');
      }
    } catch (error) {
      debugPrint('Failed to refresh official catalog: $error');
      if (mounted) {
        _showMessage('تعذر تحديث أنواع القطع من المصدر الرسمي.');
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshingOfficialCatalog = false);
      }
    }
  }

  Future<void> _refreshReferenceInBackground() async {
    final epoch = _draftEpoch;
    try {
      final snapshot = await _referenceCache.refreshIfChanged();
      if (snapshot == null || !_isCurrentDraft(epoch)) return;
      setState(() => _applyReferenceSnapshot(snapshot));
      for (var index = 0; index < pieceTypes.length; index++) {
        if (!_isCurrentDraft(epoch)) return;
        await _loadExpectedLoyaltyPoints(index);
        await _calculateConsumption(index);
      }
    } catch (error) {
      debugPrint('Failed to check sales reference version: $error');
    }
  }

  int? _productTypeIdForPiece(int index) {
    final type = pieceTypes[index].trim();
    final original = _editOriginalPiecesById[_pieceIdsByIndex[index]];
    if (original?['pieceType']?.toString().trim() == type) {
      final savedId = (original?['productTypeId'] as num?)?.toInt();
      if (savedId != null && savedId > 0) return savedId;
    }
    return _productTypeIdsByType[type];
  }

  String _normalizePieceTypeKey(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty) return '';
    final aliasMap = <String, String>{
      'ثوب قطري': 'ثوب',
      'ثوب حجازي': 'ثوب',
      'فانيلة': 'فنيلة',
      'فنيلة': 'فنيلة',
      'مقطب': 'مقطب',
      'مكتب': 'مقطب',
      'سروال': 'سروال',
      'بالطو': 'بالطو',
      'جاكيت': 'جاكيت',
      'ميكرو': 'ميكرو',
    };
    final direct = aliasMap[normalized];
    if (direct != null) return direct;
    if (normalized.contains('ثوب')) return 'ثوب';
    if (normalized.contains('قميص')) return 'قميص';
    if (normalized.contains('يلق')) return 'يلق';
    if (normalized.contains('بنطلون')) return 'بنطلون';
    if (normalized.contains('كوت')) return 'كوت';
    if (normalized.contains('مريلة')) return 'مريلة';
    if (normalized.contains('طاقية')) return 'طاقية';
    if (normalized.contains('سروال')) return 'سروال';
    if (normalized.contains('مقطب')) return 'مقطب';
    if (normalized.contains('مكتب')) return 'مقطب';
    return normalized;
  }

  Future<void> loadMeasurementPreview({
    int? pieceIndex,
    bool recalculatePieces = true,
    bool preserveExisting = true,
  }) async {
    final epoch = _draftEpoch;
    final customerId = currentCustomerId;
    if (!_isCurrentDraft(epoch)) return;
    if (mounted && customerId > 0 && !_customerMeasurementsLoading) {
      setState(() => _customerMeasurementsLoading = true);
    } else if (mounted && customerId <= 0 && _customerMeasurementsLoading) {
      setState(() => _customerMeasurementsLoading = false);
    }
    final requestVersion = ++_measurementRequestVersion;
    final indexes = pieceIndex == null
        ? List<int>.generate(pieceTypes.length, (index) => index)
        : <int>[pieceIndex];
    final types = {
      for (final index in indexes)
        if (index >= 0 && index < pieceTypes.length) index: pieceTypes[index]
    };
    bool isCurrent(int index) =>
        _isCurrentDraft(epoch, index) &&
        customerId == currentCustomerId &&
        _measurementRequests[index] == requestVersion &&
        types[index] == pieceTypes[index];
    for (final index in indexes) {
      if (index < 0 || index >= pieceTypes.length) continue;
      _measurementRequests[index] = requestVersion;
      final fields = {
        for (final field in _measurementFieldsForPiece(pieceTypes[index]))
          field: '---',
      };
      final existing = measurementValuesByType[_pieceMeasurementKey(index)];
      if (preserveExisting && existing != null) {
        for (final entry in existing.entries) {
          if (fields.containsKey(entry.key) ||
              entry.key.startsWith(_pricingFieldPrefix)) {
            fields[entry.key] = entry.value;
          }
        }
      }
      measurementValuesByType[_pieceMeasurementKey(index)] = fields;
    }
    if (customerId > 0) {
      try {
        final response = await http.get(
          Uri.parse('$_baseUrl/customers/$customerId/measurements'),
        );
        if (response.statusCode >= 200 && response.statusCode < 300) {
          if (_isCurrentDraft(epoch) && customerId == currentCustomerId) {
            _loadedMeasurementCustomerId = customerId;
          }
          final decoded = jsonDecode(response.body);
          if (decoded is List) {
            for (final item in decoded.whereType<Map<String, dynamic>>()) {
              final type = item['pieceType']?.toString();
              final name = item['measurementName']?.toString();
              final value = item['measurementValue']?.toString() ?? '';
              if (type != null && name != null) {
                for (final index in indexes) {
                  if (isCurrent(index) &&
                      pieceTypes[index] == type &&
                      measurementValuesByType[_pieceMeasurementKey(index)]
                              ?[name] ==
                          '---') {
                    measurementValuesByType[_pieceMeasurementKey(index)]![
                        name] = value.isEmpty ? '---' : value;
                  }
                }
              }
            }
          }
        }
      } catch (error) {
        debugPrint('Failed to load measurements: $error');
      }
    }
    for (final index in indexes) {
      if (isCurrent(index)) _notifyPieceChanged(index);
    }
    if (recalculatePieces) {
      for (final index in indexes) {
        if (isCurrent(index)) await _calculateConsumption(index);
      }
    }
    if (mounted && _isCurrentDraft(epoch) && customerId == currentCustomerId) {
      setState(() => _customerMeasurementsLoading = false);
    }
  }

  List<String> _measurementFieldsForPiece(String pieceType) {
    final normalizedKey = _normalizePieceTypeKey(pieceType);
    final officialFields = _officialMeasurementFieldsByType[pieceType.trim()];
    if (officialFields != null && officialFields.isNotEmpty) {
      return officialFields;
    }

    const fieldsByPieceType = <String, List<String>>{
      'كوت': [
        'الطول',
        'الكتف',
        'اليد',
        'وسع الصدر',
        'وسع البطن',
        'فتحة اليد',
        'وسع المرفق',
      ],
      'ثوب': [
        'الطول',
        'الكتف',
        'اليد',
        'وسع الصدر',
        'وسع البطن',
        'الرقبة',
        'طول الكبك',
        'عرض الكبك',
        'وسع المرفق',
        'فتحة أسفل الثوب',
      ],
      'قميص': [
        'الطول',
        'الكتف',
        'اليد',
        'وسع الصدر',
        'وسع البطن',
        'الرقبة',
        'طول الكبك',
        'عرض الكبك',
        'وسع المرفق',
      ],
      'يلق': ['الطول', 'الكتف', 'وسع الصدر', 'وسع البطن'],
      'بنطلون': [
        'الطول',
        'الحزام',
        'الأرداف',
        'الفخذ',
        'الركبة',
        'الفتحة',
        'عرض الحزام',
      ],
      'مريلة': ['الطول', 'الكتف', 'وسع الصدر', 'وسع البطن'],
      'بالطو': ['الطول', 'الكتف', 'اليد', 'وسع الصدر', 'وسع البطن'],
      'جاكيت': ['الطول', 'الكتف', 'اليد', 'وسع الصدر', 'وسع البطن'],
      'سروال': ['الطول', 'الحزام', 'الأرداف'],
      'فنيلة': ['الطول', 'الكتف', 'وسع الصدر', 'وسع البطن', 'الرقبة'],
      'مقطب': ['الطول', 'العرض'],
      'طاقية': ['دوران الرأس', 'ارتفاع الحزام'],
    };
    return fieldsByPieceType[normalizedKey] ??
        fieldsByPieceType[pieceType] ??
        const [];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _createStatusTimer?.cancel();
    unawaited(_createConnectivitySubscription?.cancel());
    unawaited(_persistEditableSessionQuietly());
    ScreenChromeState.instance.setHideTopChrome(false);
    _cancelQuantityDebounces();
    for (final revision in _pieceRevisions) {
      revision.dispose();
    }
    for (final controller in [
      customerNameController,
      customerCodeController,
      customerIdController,
      phoneController,
      referrerController,
      relationshipController,
      currentPointsController,
      accumulatedPointsController,
      treeCustomerCountController,
      totalAmountController,
      paidAmountController,
      discountAmountController,
      remainingAmountController,
      deliveryDateController,
      deliveryDaysController,
      profitPercentageController,
      profitAmountController,
    ]) {
      controller.dispose();
    }
    phoneFocusNode.dispose();
    deliveryDaysFocusNode.dispose();
    deliveryDateFocusNode.dispose();
    saveOrderFocusNode.dispose();
    newOrderFocusNode.dispose();
    for (final focusNodes in _pieceFocusNodes) {
      focusNodes.dispose();
    }
    salesViewModeNotifier.removeListener(_handleSalesViewModeChanged);
    _generalCashAccountState.removeListener(_handleGeneralCashAccountChanged);
    for (final controllers in [
      quantityControllers,
      fabricCodeControllers,
      fabricTypeControllers,
      fabricColorControllers,
      catalogNumberControllers,
      availableInchesControllers,
      notes1Controllers,
      notes2Controllers,
      specialRequestsControllers,
    ]) {
      for (final controller in controllers) {
        controller.dispose();
      }
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_persistEditableSessionQuietly());
    } else if (state == AppLifecycleState.resumed) {
      _verifyPendingCreate(connectionChanged: true);
    }
  }

  void _handleSalesViewModeChanged() {
    final nextMode = salesViewModeNotifier.value;
    if (!mounted || _salesViewMode == nextMode) return;
    setState(() {
      _salesViewMode = nextMode;
      ScreenChromeState.instance
          .setHideTopChrome(nextMode == SalesViewMode.fullscreen);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colors(context);
    final screenBackground = colors.screenBackground;
    final currentMode = salesViewModeNotifier.value;
    if (_salesViewMode != currentMode) {
      _salesViewMode = currentMode;
    }

    final showTabs = _salesViewMode != SalesViewMode.fullscreen &&
        (_salesViewMode == SalesViewMode.tabs ||
            _salesViewMode == SalesViewMode.all);
    final showHeader = _salesViewMode != SalesViewMode.fullscreen &&
        _selectedTab != 2 &&
        (_salesViewMode == SalesViewMode.sessions ||
            _salesViewMode == SalesViewMode.all);

    return Scaffold(
      backgroundColor: screenBackground,
      body: Stack(
        children: [
          Column(
            children: [
              if (showTabs) _buildSalesTabs(context),
              if (showTabs && showHeader) const SizedBox(height: 2),
              if (showHeader) _buildSalesHeader(context),
              Expanded(child: _buildSelectedTab(context)),
            ],
          ),
          if (_isInitialLoading)
            Positioned.fill(
              child: ColoredBox(
                color: colors.loadingOverlay,
                child: Center(
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      color: colors.cardSurface,
                      borderRadius: BorderRadius.circular(18),
                      border:
                          Border.all(color: colors.focusedBorder, width: 1.2),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 20,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Center(
                      child: SizedBox(
                        width: 46,
                        height: 46,
                        child: CircularProgressIndicator(
                          strokeWidth: 4,
                          color: colors.primaryAction,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSalesHeader(BuildContext context) {
    final theme = Theme.of(context);
    final isLightTheme = theme.brightness == Brightness.light;
    final headerColors = isLightTheme
        ? <Color>[
            const Color(0xFFFFFFFF),
            const Color(0xFFF7FAFC),
            const Color(0xFFF1F5F9)
          ]
        : const <Color>[
            Color.fromARGB(255, 10, 16, 22),
            Color.fromARGB(255, 10, 16, 22),
            Color.fromARGB(255, 10, 16, 22)
          ];
    final textColor = isLightTheme ? const Color(0xFF0F172A) : _textMain;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: headerColors,
        ),
        border: Border.all(
          color: isLightTheme ? const Color(0xFFD8E1F0) : _primaryBlue,
          width: 1,
        ),
        borderRadius: BorderRadius.circular(5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F1D4ED8),
            offset: Offset(0, 2),
            blurRadius: 8,
          ),
        ],
      ),
      child: Row(children: [
        IconButton(
          tooltip: 'تحديث أنواع القطع والقياسات من المصدر الرسمي',
          onPressed:
              _isRefreshingOfficialCatalog ? null : _refreshOfficialCatalog,
          splashRadius: 18,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          style: IconButton.styleFrom(
            backgroundColor: isLightTheme
                ? const Color(0xFFE8F5F2)
                : const Color.fromARGB(255, 13, 36, 34),
            side: BorderSide(
              color: isLightTheme
                  ? const Color(0xFF168F86)
                  : const Color.fromARGB(255, 2, 225, 180),
              width: 1,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          icon: _isRefreshingOfficialCatalog
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color.fromARGB(255, 2, 225, 180),
                  ),
                )
              : const Icon(
                  Icons.refresh,
                  size: 18,
                  color: Color.fromARGB(255, 2, 225, 180),
                ),
        ),
        const SizedBox(width: 8),
        if (saveState == SalesSaveState.savedLocked &&
            !_receiptPrintSucceededForSession &&
            savedOrderId != null &&
            savedOrderNumber != null)
          FilledButton.icon(
            onPressed: () async {
              try {
                final printed =
                    await TailoringOrderDocumentsPrinting.printInitialReceipt(
                        context, savedOrderId!);
                if (printed && mounted) {
                  setState(() => _receiptPrintSucceededForSession = true);
                }
              } catch (_) {
                if (!mounted) return;
                _showMessage('تعذر تحميل بيانات الطلب المحفوظ.');
              }
            },
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('طباعة الإيصال'),
          ),
        const SizedBox(width: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color.fromARGB(255, 2, 225, 180),
            foregroundColor: const Color.fromARGB(255, 0, 0, 0),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          onPressed: !_isTailoringEdit &&
                  !_writingSavedMarker &&
                  (_draftEditable || saveState == SalesSaveState.savedLocked)
              ? _startNewSession
              : null,
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.add,
              size: 20, color: Color.fromARGB(255, 23, 22, 37)),
          label: Text(saveState == SalesSaveState.savedLocked
              ? 'طلب جديد'
              : 'جلسة جديدة'),
        ),
        const SizedBox(width: 8),
        Text(
          '',
          style: UiPalette.adaptiveTextStyle(
            context,
            backgroundColor: const Color(0xFF1D4ED8),
            fontSize: _headerTitleFontSize,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _drafts.length,
            separatorBuilder: (_, __) => const SizedBox(width: 4),
            itemBuilder: (context, index) {
              final draft = _drafts[index];
              final label = draft.customerName.trim().isNotEmpty
                  ? draft.customerName
                  : 'جلسة ${draft.number}';

              final colors = _colors(context);
              return InkWell(
                onTap: () => _restoreDraft(index),
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.cardSurface,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: colors.normalBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 18, minHeight: 18),
                        splashRadius: 12,
                        tooltip: 'حذف الجلسة',
                        onPressed: () => _cancelDraft(index),
                        icon:
                            const Icon(Icons.close, size: 12, color: _textSoft),
                      ),
                      const SizedBox(width: 1),
                      Text(
                        label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: _supportingFontSize,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildSalesTabs(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Row(children: [
        _salesTab(context, 0, 'مبيعات التفصيل'),
        _salesTab(context, 1, 'المبيعات الجاهزة'),
        _salesTab(context, 2, 'أوامر الإنتاج الجاهز'),
      ]),
    );
  }

  Widget _salesTab(BuildContext context, int index, String label) {
    final selected = _selectedTab == index;
    final colorScheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        onTap: _savingOrder ? null : () => setState(() => _selectedTab = index),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color:
                    selected ? UiPalette.primary : colorScheme.outlineVariant,
                width: selected ? 4 : 1,
              ),
            ),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: selected
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                  fontSize: _tabFontSize,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedTab(BuildContext context) {
    if (_selectedTab == 1) {
      return const Padding(
          padding: EdgeInsets.all(8), child: ReadySalesScreen());
    }
    if (_selectedTab == 2) {
      return const Padding(
          padding: EdgeInsets.all(8),
          child: ReadyMadeOrderCreateScreen(embedded: true));
    }
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(8),
      child: Column(children: [
        _buildDashboardCards(context),
        const SizedBox(height: 8),
        if (!_isTailoringEdit &&
            (saveState == SalesSaveState.savedLocked ||
                saveState == SalesSaveState.savedEdit))
          ListTile(
            leading: Icon(
              saveState == SalesSaveState.savedLocked
                  ? Icons.lock_outline
                  : Icons.edit_document,
            ),
            title: Text(
              saveState == SalesSaveState.savedLocked
                  ? 'الطلب $savedOrderNumber محفوظ ومقفل'
                  : 'الطلب $savedOrderNumber قيد التعديل الآمن',
            ),
            trailing: FilledButton.icon(
              key: const ValueKey('sales-new-order'),
              focusNode: newOrderFocusNode,
              onPressed: _writingSavedMarker ? null : _startNewSession,
              icon: const Icon(Icons.add),
              label: const Text('طلب جديد'),
            ),
          ),
        if (saveState == SalesSaveState.pendingVerification)
          const ListTile(
            leading: Icon(Icons.pending_outlined),
            title: Text('بانتظار التحقق من حفظ الطلب'),
          ),
        AbsorbPointer(
          key: const ValueKey('sales-draft-fields'),
          absorbing: !(_draftEditable || saveState == SalesSaveState.savedEdit),
          child: ExcludeFocus(
            excluding:
                !(_draftEditable || saveState == SalesSaveState.savedEdit),
            child: _buildMainTopSection(context),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: FilledButton(
            key: const ValueKey('sales-save-order'),
            focusNode: saveOrderFocusNode,
            style: FilledButton.styleFrom(
              backgroundColor: const Color.fromARGB(255, 2, 225, 180),
              foregroundColor: const Color.fromARGB(255, 0, 0, 0),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
            ),
            onPressed: _saveOrderButtonBlocked ? null : _confirmAndSaveOrder,
            child: _savingOrder
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary)),
                      const SizedBox(width: 8),
                      Text(saveState == SalesSaveState.updating
                          ? 'جارٍ تحديث الطلب'
                          : 'جارٍ حفظ الطلب'),
                    ],
                  )
                : Text(switch (saveState) {
                    SalesSaveState.verifying => 'جارٍ التحقق من حفظ الطلب',
                    SalesSaveState.pendingVerification => 'إعادة محاولة الحفظ',
                    SalesSaveState.createRejected =>
                      'تعذر حفظ الطلب — إعادة المحاولة',
                    SalesSaveState.savedLocked => 'تم حفظ الطلب',
                    SalesSaveState.savedEdit => 'تحديث الطلب',
                    _ => 'حفظ الطلب',
                  }),
          ),
        ),
      ]),
    );
  }

  Future<void> _startNewSession() async {
    if (_isTailoringEdit ||
        _isInitialLoading ||
        _savingOrder ||
        (_pendingCreatePayload != null &&
            saveState != SalesSaveState.savedLocked)) {
      return;
    }
    if (saveState == SalesSaveState.savedLocked &&
        _pendingCreatePayload != null &&
        !await _persistCreatedOrder()) {
      return;
    }
    if (!mounted) return;
    if (saveState == SalesSaveState.savedEdit) {
      saveState = SalesSaveState.savedLocked;
    }
    FocusScope.of(context).unfocus();
    final archived = _draftEditable && _hasMeaningfulSessionData();
    if (archived) _drafts.add(_captureDraft(_nextSessionNumber));
    _nextSessionNumber++;
    unawaited(_clearPersistedSession());
    setState(() {
      _clearCurrentSession();
      _receiptPromptShownForOrderId = null;
      _receiptPrintSucceededForSession = false;
    });
    loadMeasurementPreview();
    _requestFocusAfterFrame(phoneFocusNode);
    _showMessage(archived ? 'حُفظت الجلسة الحالية كمسودة محلية.' : 'طلب جديد.');
  }

  _SalesDraft _captureDraft(int number) {
    _ensureRequestReference();
    return _SalesDraft(
      requestReference: _orderRequestReference,
      createPayload: _pendingCreatePayload,
      number: number,
      customerId: currentCustomerId,
      customerFound: customerFound &&
          currentCustomerPhone.isNotEmpty &&
          (phoneController.text.trim() == currentCustomerPhone ||
              phoneController.text.trim() ==
                  CustomerPhonePrivacy.maskForDisplay(currentCustomerPhone)) &&
          customerNameController.text.trim() == currentCustomerName &&
          customerCodeController.text.trim() == currentCustomerCode,
      customerName: customerNameController.text,
      customerCode: customerCodeController.text,
      phone: currentCustomerPhone,
      referrer: referrerController.text,
      relationship: relationshipController.text,
      total: totalAmountController.text,
      paid: paidAmountController.text,
      discount: discountAmountController.text,
      remaining: remainingAmountController.text,
      deliveryDate: deliveryDateController.text,
      pieceTypes: List.of(pieceTypes),
      quantities: quantityControllers.map((item) => item.text).toList(),
      fabricCodes: fabricCodeControllers.map((item) => item.text).toList(),
      fabricTypes: fabricTypeControllers.map((item) => item.text).toList(),
      fabricColors: fabricColorControllers.map((item) => item.text).toList(),
      catalogNumbers:
          catalogNumberControllers.map((item) => item.text).toList(),
      availableInches:
          availableInchesControllers.map((item) => item.text).toList(),
      notes1: notes1Controllers.map((item) => item.text).toList(),
      notes2: notes2Controllers.map((item) => item.text).toList(),
      specialRequests:
          specialRequestsControllers.map((item) => item.text).toList(),
      measurements: {
        for (final entry in measurementValuesByType.entries)
          entry.key: Map<String, String>.from(entry.value)
      },
    );
  }

  void _invalidateDraftWork() {
    _draftEpoch++;
    _customerSearchVersion++;
    _measurementRequests.clear();
    _consumptionRequests.clear();
    _cancelQuantityDebounces();
    _customerSummaryLoads.clear();
    _initialPieceEvaluations.clear();
    _successfulConsumptionInputs.clear();
    _hiddenMeasurementRows.clear();
  }

  void _clearCurrentSession() {
    _invalidateDraftWork();
    _loadedMeasurementCustomerId = 0;
    _customerMeasurementsLoading = false;
    saveState = SalesSaveState.draft;
    savedOrderId = null;
    savedOrderNumber = null;
    savedCustomerId = null;
    savedRequestReference = null;
    _pendingCreatePayload = null;
    _orderRequestReference = null;
    totalAmount = paidAmount = discountAmount = remainingAmount = '0.00';
    deliveryDate = '';
    currentCustomerId = 0;
    customerFound = false;
    currentCustomerName = '';
    currentCustomerCode = '';
    currentCustomerPhone = '';
    piecesCount = 1;
    _activePieceIndices
      ..clear()
      ..add(0);
    _pieceIdsByIndex
      ..clear()
      ..add(null);
    _addOperationIdsByIndex
      ..clear()
      ..add(null);
    _editVersion = null;
    _initialEditDeliveryDate = null;
    _editCanAddPiece = false;
    _pendingEditPayload = null;
    _editOriginalPiecesById.clear();
    _editCapabilitiesByPieceId.clear();
    _cancelledEditPieces.clear();
    _selectedPieceIndex = null;
    _resizePieceControllers(1);
    pieceTypes[0] = _defaultPieceType;
    for (final controller in [
      customerNameController,
      customerCodeController,
      customerIdController,
      phoneController,
      referrerController,
      relationshipController,
      currentPointsController,
      accumulatedPointsController,
      treeCustomerCountController,
      totalAmountController,
      paidAmountController,
      discountAmountController,
      remainingAmountController,
      deliveryDateController,
      deliveryDaysController,
    ]) {
      controller.clear();
    }
    quantityControllers[0].text = '1';
    totalAmountController.text = totalAmount;
    paidAmountController.text = paidAmount;
    discountAmountController.text = discountAmount;
    remainingAmountController.text = remainingAmount;
    currentPoints = '0';
    accumulatedPoints = '0';
    treeCustomerCount = '0';
    _expectedLoyaltyPoints[0] = 0;
    _updateCurrentOrderPoints();
    for (final controller in [
      fabricCodeControllers[0],
      fabricTypeControllers[0],
      fabricColorControllers[0],
      catalogNumberControllers[0],
      availableInchesControllers[0],
      notes1Controllers[0],
      notes2Controllers[0],
      specialRequestsControllers[0]
    ]) {
      controller.clear();
    }
    measurementValuesByType.clear();
    for (var index = 0; index < _pricingQuotes.length; index++) {
      _pricingVersions[index]++;
      _pricingQuotes[index] = null;
      _calculatedConsumptions[index] = null;
      _consumptionUnits[index] = '';
      _consumptionMessages[index] = '';
    }
    _recalculateOrderTotal();
  }

  Future<void> _restoreDraft(int index) async {
    if (!_draftEditable) return;
    final draft = _drafts.removeAt(index);
    setState(() {
      _applyDraftToCurrentState(draft);
    });
    if (_pendingCreatePayload == null) await _refreshRestoredSessionData();
  }

  Future<void> _runInitialSessionRefresh() =>
      _initialSessionRefreshFuture ??= _refreshRestoredSessionData(
        loadMeasurements: true,
        useInitialPieceEvaluationGuard: true,
      );

  Future<void> _refreshRestoredSessionData({
    bool loadMeasurements = false,
    bool useInitialPieceEvaluationGuard = false,
  }) async {
    final epoch = _draftEpoch;
    if (currentCustomerId > 0) {
      await _loadCustomerSummary(currentCustomerId);
    } else {
      _updateCurrentOrderPoints();
      _fillCustomerControllers();
    }
    if (!_isCurrentDraft(epoch)) return;
    if (loadMeasurements) {
      await loadMeasurementPreview(recalculatePieces: false);
    }
    for (var pieceIndex = 0; pieceIndex < piecesCount; pieceIndex++) {
      if (!_isCurrentDraft(epoch)) return;
      if (useInitialPieceEvaluationGuard) {
        await _initialPieceEvaluations.putIfAbsent(
          pieceIndex,
          () async {
            await _loadExpectedLoyaltyPoints(pieceIndex);
            await _calculateConsumption(pieceIndex);
          },
        );
      } else {
        await _loadExpectedLoyaltyPoints(pieceIndex);
        await _calculateConsumption(pieceIndex);
      }
    }
  }

  bool _hasMeaningfulSessionData() =>
      currentCustomerId > 0 ||
      phoneController.text.trim().isNotEmpty ||
      _hasCustomerDependentData();

  bool _hasCustomerDependentData() {
    if (deliveryDateController.text.trim().isNotEmpty ||
        [
          totalAmountController,
          paidAmountController,
          discountAmountController,
          remainingAmountController
        ].any((controller) =>
            (double.tryParse(controller.text.replaceAll(',', '.')) ?? 0) !=
            0) ||
        quantityControllers
            .any((controller) => controller.text.trim() != '1')) {
      return true;
    }

    if (pieceTypes.any((pieceType) => pieceType.trim().isNotEmpty)) {
      return true;
    }

    for (final controller in [
      ...fabricCodeControllers,
      ...fabricTypeControllers,
      ...fabricColorControllers,
      ...catalogNumberControllers,
      ...availableInchesControllers,
      ...notes1Controllers,
      ...notes2Controllers,
      ...specialRequestsControllers,
    ]) {
      if (controller.text.trim().isNotEmpty) {
        return true;
      }
    }

    for (final values in measurementValuesByType.values) {
      if (values.values
          .any((value) => value.trim().isNotEmpty && value != '---')) {
        return true;
      }
    }

    return false;
  }

  void _cancelDraft(int index) {
    if (!_draftEditable) return;
    if (index < 0 || index >= _drafts.length) return;
    _drafts.removeAt(index);
    setState(() {});
  }

  void _setControllerValues(
      List<TextEditingController> controllers, List<String> values) {
    for (var index = 0; index < values.length; index++) {
      controllers[index].text = values[index];
    }
  }

  void _resizePieceControllers(int count) {
    piecesCount = count;
    _syncPieceTypesWithCount();
  }

  Widget _buildDashboardCards(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final now = DateTime.now();
          final cards = <Widget>[
            _statValue(context, 'تاريخ اليوم',
                intl.DateFormat('yyyy/MM/dd').format(now)),
            _statValue(context, 'اسم اليوم', _arabicDayName(now.weekday)),
            _statValue(context, 'إجمالي الطلبات', totalOrdersCount),
            _statValue(context, 'طلبات اليوم', todayOrdersCount),
            _statInput(context, 'LUMAR ERP ', profitAmountController,
                readOnly: true),
            _statInput(context, 'LUMAR ', profitPercentageController,
                suffix: '%',
                readOnly: _savingGlobalProfitPercentage,
                onEditingComplete: () =>
                    unawaited(_saveGlobalProfitPercentage())),
          ];
          final columns = constraints.maxWidth < 900 ? 2 : 6;
          const spacing = 6.0;
          final width =
              (constraints.maxWidth - spacing * (columns - 1)) / columns;
          return Wrap(
            spacing: spacing,
            runSpacing: 6,
            children: cards
                .map((card) => SizedBox(width: width, child: card))
                .toList(),
          );
        },
      );

  Widget _statInput(
      BuildContext context, String label, TextEditingController controller,
      {bool readOnly = false,
      String? suffix,
      ValueChanged<String>? onChanged,
      VoidCallback? onEditingComplete}) {
    final theme = Theme.of(context);
    final colors = _colors(context);
    final isLightTheme = theme.brightness == Brightness.light;
    return SizedBox(
      height: _dashboardCardHeight,
      child: Card(
        elevation: 0,
        color: colors.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
          side: BorderSide(
              color: isLightTheme
                  ? colors.normalBorder
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: TextFormField(
            controller: controller,
            readOnly: readOnly,
            onChanged: onChanged,
            onEditingComplete: onEditingComplete,
            textInputAction: TextInputAction.done,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            style: UiPalette.adaptiveTextStyle(
              context,
              backgroundColor: colors.cardSurface,
              fontSize: _kpiValueFontSize,
              fontWeight: FontWeight.w600,
            ),
            decoration: _statDecoration(context, label, suffix),
          ),
        ),
      ),
    );
  }

  Widget _statValue(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    final colors = _colors(context);
    final isLightTheme = theme.brightness == Brightness.light;
    return SizedBox(
      height: _dashboardCardHeight,
      child: Card(
        elevation: 0,
        color: colors.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
          side: BorderSide(
              color: isLightTheme
                  ? colors.normalBorder
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: InputDecorator(
            decoration: _statDecoration(context, label, null),
            child: Center(
                child: Text(value,
                    style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: _kpiValueFontSize,
                        color: colors.primaryText,
                        fontWeight: FontWeight.w600))),
          ),
        ),
      ),
    );
  }

  InputDecoration _statDecoration(
      BuildContext context, String label, String? suffix) {
    final theme = Theme.of(context);
    final colors = _colors(context);
    final isLightTheme = theme.brightness == Brightness.light;
    return InputDecoration(
      labelText: label,
      suffixText: suffix,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: isLightTheme
          ? colors.cardSurface
          : const Color.fromARGB(255, 18, 28, 40),
      labelStyle: theme.textTheme.labelSmall?.copyWith(
        fontSize: _fieldLabelFontSize,
        color: isLightTheme ? const Color(0xFF475569) : _textSoft,
      ),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: BorderSide(
              color: isLightTheme
                  ? const Color(0xFFCBD5E1)
                  : const Color.fromARGB(255, 207, 211, 211))),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: BorderSide(
              color: isLightTheme
                  ? const Color(0xFFCBD5E1)
                  : const BorderSide(color: _borderSoft).color)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: BorderSide(
              color: isLightTheme ? colors.focusedBorder : _primaryBlue,
              width: 1.6)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
  }

  String _arabicDayName(int weekday) => const [
        'الاثنين',
        'الثلاثاء',
        'الأربعاء',
        'الخميس',
        'الجمعة',
        'السبت',
        'الأحد'
      ][weekday - 1];

  Widget _buildMainTopSection(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 900
            ? Column(children: [
                _customerCard(context),
                const SizedBox(height: 12),
                _buildPiecesSection(context),
              ])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _customerCard(context),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: _buildPiecesSection(context),
                  ),
                ],
              ),
      );

  Widget _customerCard(BuildContext context) => _darkCard(
        context,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                  child: Text('معلومات العميل',
                      style: _sectionTitleStyle(context))),
              if (!_isTailoringEdit)
                SizedBox(
                  height: 32,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color.fromARGB(255, 2, 225, 180),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        side: const BorderSide(color: Colors.black, width: 1.1),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    onPressed: _openCustomerCreation,
                    icon: const Icon(Icons.person_add_alt_1,
                        size: 15, color: Colors.black),
                    label: const Text('إنشاء عميل',
                        style: TextStyle(
                            fontSize: _buttonFontSize, color: Colors.black)),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            _customerField(context, 'رقم الهاتف', phoneController,
                focusNode: phoneFocusNode,
                readOnly: _isTailoringEdit,
                onEditingComplete: () =>
                    _searchCustomerAndNextFocus(phoneController.text.trim())),
            _customerField(context, 'اسم العميل', customerNameController,
                readOnly: _isTailoringEdit,
                onEditingComplete: () => _searchCustomerAndNextFocus(
                    customerNameController.text.trim())),
            _customerField(context, 'كود العميل', customerCodeController,
                readOnly: _isTailoringEdit,
                onEditingComplete: () => _searchCustomerAndNextFocus(
                    customerCodeController.text.trim())),
            _customerField(context, 'اسم العميل المحيل', referrerController,
                readOnly: true),
            _customerField(context, 'صلة القرابة', relationshipController,
                readOnly: true),
            _customerField(context, 'النقاط الحالية', currentPointsController,
                readOnly: true),
            _customerField(
                context, 'النقاط التراكمية', accumulatedPointsController,
                readOnly: true),
            _customerField(
                context, 'عدد العملاء في الشجرة', treeCustomerCountController,
                readOnly: true),
            Divider(
                height: 14,
                thickness: 1,
                color: Theme.of(context).colorScheme.outlineVariant),
            _customerField(context, 'القيمة الإجمالية', totalAmountController,
                readOnly: true),
            if (_hasUnpricedActivePiece &&
                _pricingQuotes.any((quote) => quote?.isReady == true))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'الإجمالي غير مكتمل: توجد قطعة غير مسعرة',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            _customerField(context, 'المدفوع مقدماً', paidAmountController,
                readOnly: _isTailoringEdit, onChanged: _updateRemainingAmount),
            _customerField(context, 'الخصم', discountAmountController,
                readOnly: _isTailoringEdit, onChanged: _updateRemainingAmount),
            _customerField(
                context, 'المتبقي بعد الخصم', remainingAmountController,
                readOnly: true),
            Row(
              children: [
                Expanded(
                  child: _customerField(
                    context,
                    'عدد أيام الاستلام',
                    deliveryDaysController,
                    focusNode: deliveryDaysFocusNode,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: _applyDeliveryDaysShortcut,
                    onEditingComplete: () =>
                        _requestFocusAfterFrame(deliveryDateFocusNode),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _customerField(
                    context,
                    'تاريخ الاستلام YYYY-MM-DD',
                    deliveryDateController,
                    focusNode: deliveryDateFocusNode,
                    keyboardType: TextInputType.datetime,
                    onChanged: _syncDeliveryDaysFromDate,
                    onEditingComplete: _advanceFromDeliveryDate,
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _customerField(
      BuildContext context, String label, TextEditingController? controller,
      {bool readOnly = false,
      ValueChanged<String>? onChanged,
      VoidCallback? onEditingComplete,
      TextInputType? keyboardType,
      List<TextInputFormatter>? inputFormatters,
      FocusNode? focusNode}) {
    final theme = Theme.of(context);
    final colors = _colors(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TextFormField(
        key: ValueKey('sales-field-$label'),
        controller: controller,
        focusNode: focusNode,
        readOnly: readOnly || !_draftEditable,
        onChanged: onChanged,
        onEditingComplete:
            onEditingComplete ?? () => FocusScope.of(context).nextFocus(),
        textInputAction: TextInputAction.next,
        keyboardType: keyboardType ?? TextInputType.text,
        inputFormatters: inputFormatters,
        textAlign: TextAlign.right,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            fontSize: _fieldLabelFontSize,
            color: colors.labelText,
          ),
          filled: true,
          fillColor:
              readOnly ? colors.readOnlyFieldSurface : colors.fieldSurface,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(5),
              borderSide: BorderSide(color: colors.normalBorder)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(5),
              borderSide: BorderSide(color: colors.normalBorder)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(5),
              borderSide: BorderSide(color: colors.focusedBorder, width: 1.5)),
        ),
        style: theme.textTheme.bodyMedium
            ?.copyWith(fontSize: _fieldFontSize, color: colors.primaryText),
      ),
    );
  }

  Widget _buildPiecesSection(BuildContext context) {
    return _darkCard(
      context,
      ListView.separated(
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: piecesCount,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) => _pieceCard(context, index + 1),
      ),
    );
  }

  Future<void> _addPiece() async {
    if (!_draftEditable || (_isTailoringEdit && !_editCanAddPiece)) return;
    late final int newPieceIndex;
    setState(() {
      piecesCount++;
      _syncPieceTypesWithCount();
      newPieceIndex = piecesCount - 1;
      _activePieceIndices.add(newPieceIndex);
    });
    _recalculateOrderTotal();
    _updateCurrentOrderPoints();
    _requestFocusAfterFrame(_pieceFocusNodes[newPieceIndex].pieceType);
    await loadMeasurementPreview(pieceIndex: newPieceIndex);
  }

  Future<void> _removePiece(int pieceIndex) async {
    if (!_draftEditable || piecesCount == 1 || !_pieceCanCancel(pieceIndex)) {
      return;
    }
    final epoch = _draftEpoch;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف القطعة'),
        content: Text('هل تريد حذف القطعة رقم ${pieceIndex + 1}؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء')),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true || !_isCurrentDraft(epoch, pieceIndex)) return;
    final pieceId = _pieceIdsByIndex[pieceIndex];
    if (pieceId != null && _isTailoringEdit) {
      _cancelledEditPieces[pieceId] = 'إلغاء القطعة من شاشة تعديل الطلب';
    }
    final retainedMeasurements = <String, Map<String, String>>{};
    for (var index = 0; index < piecesCount; index++) {
      if (index == pieceIndex) continue;
      final values = measurementValuesByType[_pieceMeasurementKey(index)];
      if (values != null) {
        retainedMeasurements[
                _pieceMeasurementKey(index > pieceIndex ? index - 1 : index)] =
            values;
      }
    }
    _invalidateDraftWork();
    setState(() {
      measurementValuesByType
        ..clear()
        ..addAll(retainedMeasurements);
      pieceTypes.removeAt(pieceIndex);
      _pieceIdsByIndex.removeAt(pieceIndex);
      _addOperationIdsByIndex.removeAt(pieceIndex);
      _pieceFocusNodes.removeAt(pieceIndex).dispose();
      _activePieceIndices
        ..remove(pieceIndex)
        ..removeWhere((index) => index > pieceIndex)
        ..addAll([
          for (var index = pieceIndex; index < piecesCount - 1; index++) index,
        ]);
      for (final controllers in [
        quantityControllers,
        fabricCodeControllers,
        fabricTypeControllers,
        fabricColorControllers,
        catalogNumberControllers,
        availableInchesControllers,
        notes1Controllers,
        notes2Controllers,
        specialRequestsControllers
      ]) {
        controllers.removeAt(pieceIndex).dispose();
      }
      _calculatedConsumptions.removeAt(pieceIndex);
      _consumptionUnits.removeAt(pieceIndex);
      _consumptionMessages.removeAt(pieceIndex);
      _pricingQuotes.removeAt(pieceIndex);
      _pricingVersions.removeAt(pieceIndex);
      _expectedLoyaltyPoints.removeAt(pieceIndex);
      _expectedLoyaltyPointVersions.removeAt(pieceIndex);
      _pieceRevisions.removeAt(pieceIndex).dispose();
      piecesCount--;
      _selectedPieceIndex = null;
    });
    _updateCurrentOrderPoints();
    _recalculateOrderTotal();
    final nextEpoch = _draftEpoch;
    for (var index = 0; index < piecesCount; index++) {
      if (!_isCurrentDraft(nextEpoch)) return;
      await _calculateConsumption(index);
      await _loadExpectedLoyaltyPoints(index);
    }
  }

  Future<void> _openMeasurements(int pieceIndex) async {
    final epoch = _draftEpoch;
    final customerId = currentCustomerId;
    if (!_isCurrentDraft(epoch, pieceIndex)) return;
    final pieceType = pieceTypes[pieceIndex];
    if (pieceType.isEmpty) return;
    final fields = _measurementFieldsForPiece(pieceType);
    final productTypeId = _productTypeIdForPiece(pieceIndex);
    final pricingFields = <String, String>{};
    if (productTypeId != null && _pieceIdsByIndex[pieceIndex] == null) {
      final requiredFields = await _requiredPricingFields(productTypeId);
      for (final field in requiredFields ?? const <Map<String, dynamic>>[]) {
        final id = field['measurementFieldId'];
        if (id is int && id > 0) {
          pricingFields['$_pricingFieldPrefix$id'] =
              'للتسعير: ${field['nameAr']} (${field['unit']}) · ${field['code']}';
        }
      }
    }
    if (!mounted ||
        !_isCurrentDraft(epoch, pieceIndex) ||
        customerId != currentCustomerId ||
        pieceType != pieceTypes[pieceIndex]) {
      return;
    }
    final values = await AppNavigation.push<Map<String, String>>(
      context,
      (_) => MeasurementEntryScreen(
        pieceType: pieceType,
        fields: fields,
        pricingFields: pricingFields,
        initialValues:
            measurementValuesByType[_pieceMeasurementKey(pieceIndex)] ??
                const {},
        onSave: customerId > 0
            ? (values) {
                if (!_isCurrentDraft(epoch, pieceIndex) ||
                    currentCustomerId != customerId) {
                  throw StateError('تغيرت جلسة العميل. أعد فتح المقاسات.');
                }
                return MeasurementsApi(baseUrl: _baseUrl)
                    .upsert(customerId, pieceType, values);
              }
            : null,
      ),
    );
    if (values != null &&
        _isCurrentDraft(epoch, pieceIndex) &&
        customerId == currentCustomerId) {
      _updatePieceViewState(
        pieceIndex,
        () =>
            measurementValuesByType[_pieceMeasurementKey(pieceIndex)] = values,
      );
      final previousConsumption = _successfulConsumptionInputs[pieceIndex];
      await _calculateConsumption(pieceIndex);
      if (_isCurrentDraft(epoch, pieceIndex) &&
          (pricingFields.isNotEmpty || _pricingQuotes[pieceIndex] == null) &&
          previousConsumption == _successfulConsumptionInputs[pieceIndex]) {
        await _schedulePricing(pieceIndex);
      }
      if (_isCurrentDraft(epoch, pieceIndex) && mounted) {
        _requestFocusAfterFrame(_pieceFocusNodes[pieceIndex].request1);
      }
    }
  }

  Widget _pieceCard(BuildContext context, int index) {
    final pieceIndex = index - 1;
    return ValueListenableBuilder<int>(
      valueListenable: _pieceRevisions[pieceIndex],
      builder: (context, _, __) => _buildPieceCard(context, index),
    );
  }

  Widget _buildPieceCard(BuildContext context, int index) {
    final pieceIndex = index - 1;
    final pieceType = pieceTypes[pieceIndex];
    final selected = _selectedPieceIndex == pieceIndex;
    final theme = Theme.of(context);
    final pricingQuote = _pricingQuotes[pieceIndex];
    final consumptionPerPiece = _calculatedConsumptionForPiece(pieceIndex) ?? 0;
    final quantity =
        int.tryParse(quantityControllers[pieceIndex].text.trim()) ?? 1;
    final requiredConsumption = consumptionPerPiece * quantity;
    final availableInches = _fabricAvailableInches(pieceIndex);
    final isFabricShortage =
        availableInches != null && availableInches < requiredConsumption;
    final isMeasurementsHidden = _hiddenMeasurementRows[pieceIndex] ?? false;
    final canToggleMeasurements = pieceType.isNotEmpty;

    final colors = _colors(context);
    final isLightTheme = Theme.of(context).brightness == Brightness.light;
    return Card(
      elevation: isLightTheme ? 0.6 : 1.5,
      color: colors.pieceCardSurface,
      shadowColor: Colors.black.withValues(alpha: isLightTheme ? 0.06 : 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: BorderSide(
          color: selected
              ? const Color(0xFF7DE7D1)
              : const Color.fromARGB(255, 102, 203, 197),
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        onTap: pieceType.isEmpty ? null : () => _selectPiece(pieceIndex),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: colors.pieceHeaderSurface,
                      border:
                          Border.all(color: colors.normalBorder, width: 1.2),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      'قطعة رقم $index',
                      style: UiPalette.adaptiveTextStyle(
                        context,
                        backgroundColor: colors.pieceHeaderSurface,
                        fontSize: _sectionTitleFontSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  SizedBox(
                    width: 130,
                    height: 40,
                    child: _pricingStatusField(context, pieceIndex),
                  ),
                  const Spacer(),
                  if (index == 1)
                    Expanded(
                      child: SizedBox(
                        height: 34,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _primaryBlue,
                            foregroundColor: const Color.fromARGB(255, 0, 0, 1),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5)),
                          ),
                          key: const ValueKey('sales-add-piece'),
                          onPressed: _draftEditable &&
                                  (!_isTailoringEdit || _editCanAddPiece)
                              ? _addPiece
                              : null,
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('إضافة قطعة',
                              style: TextStyle(fontSize: 11)),
                        ),
                      ),
                    ),
                  if (index == 1) const SizedBox(width: 8),
                  if (canToggleMeasurements) ...[
                    const SizedBox(width: 8),
                    Container(
                      decoration: BoxDecoration(
                        border:
                            Border.all(color: colors.normalBorder, width: 1.2),
                        borderRadius: BorderRadius.circular(5),
                        color: colors.pieceHeaderSurface,
                      ),
                      child: IconButton(
                        tooltip: isMeasurementsHidden
                            ? 'إظهار صف المقاسات'
                            : 'إخفاء صف المقاسات',
                        visualDensity: VisualDensity.compact,
                        color: isMeasurementsHidden
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface,
                        onPressed: () => _updatePieceViewState(pieceIndex, () {
                          _hiddenMeasurementRows[pieceIndex] =
                              !isMeasurementsHidden;
                        }),
                        icon: Icon(
                          isMeasurementsHidden
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 130,
                    height: 40,
                    child: InputDecorator(
                      decoration:
                          _pieceDecoration(context, 'معرف القطعة').copyWith(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 9),
                      ),
                      child: Text(
                        _productTypeIdForPiece(pieceIndex)?.toString() ?? '',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: _fieldFontSize,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: BoxDecoration(
                      border:
                          Border.all(color: colors.normalBorder, width: 1.2),
                      borderRadius: BorderRadius.circular(5),
                      color: colors.pieceHeaderSurface,
                    ),
                    child: IconButton(
                      key: ValueKey('sales-remove-piece-$pieceIndex'),
                      tooltip: 'حذف القطعة',
                      visualDensity: VisualDensity.compact,
                      color: theme.colorScheme.error,
                      onPressed: !_draftEditable ||
                              piecesCount == 1 ||
                              !_pieceCanCancel(pieceIndex)
                          ? null
                          : () => _removePiece(pieceIndex),
                      icon: const Icon(Icons.delete_outline, size: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = 6.0;
                    final row1Columns = constraints.maxWidth < 700 ? 2 : 7;
                    final row1Width =
                        (constraints.maxWidth - spacing * (row1Columns - 1)) /
                            row1Columns;
                    final row2Columns = constraints.maxWidth < 600 ? 2 : 6;
                    final row2Width =
                        (constraints.maxWidth - spacing * (row2Columns - 1)) /
                            row2Columns;
                    const row1ContentPadding =
                        EdgeInsets.symmetric(horizontal: 6, vertical: 4);

                    final row1Fields = <Widget>[
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(1),
                        child: DropdownMenu<String>(
                          key: ValueKey('sales-piece-type-$pieceIndex'),
                          focusNode: _pieceFocusNodes[pieceIndex].pieceType,
                          menuController:
                              _pieceFocusNodes[pieceIndex].pieceTypeMenu,
                          enabled: _pieceCanEditDetails(pieceIndex),
                          initialSelection: pieceType.isEmpty ||
                                  !_pieceTypeOptions.contains(pieceType)
                              ? null
                              : pieceType,
                          hintText: 'اختر',
                          selectOnly: true,
                          requestFocusOnTap: true,
                          expandedInsets: EdgeInsets.zero,
                          textAlign: TextAlign.right,
                          textStyle: theme.textTheme.bodySmall?.copyWith(
                              fontSize: _fieldFontSize,
                              color: colors.dropdownText),
                          inputDecorationTheme: InputDecorationThemeData(
                            labelStyle: TextStyle(
                              fontSize: _fieldLabelFontSize,
                              color: colors.labelText,
                            ),
                            filled: true,
                            fillColor: colors.fieldSurface,
                            isDense: true,
                            contentPadding: row1ContentPadding,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5),
                              borderSide:
                                  BorderSide(color: colors.normalBorder),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5),
                              borderSide:
                                  BorderSide(color: colors.normalBorder),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5),
                              borderSide: BorderSide(
                                  color: colors.focusedBorder, width: 1.5),
                            ),
                          ),
                          menuStyle: MenuStyle(
                            backgroundColor:
                                WidgetStatePropertyAll(colors.dropdownSurface),
                          ),
                          label: const Text('نوع القطعة'),
                          dropdownMenuEntries: _pieceTypeOptions
                              .map((type) => DropdownMenuEntry(
                                    value: type,
                                    label: type,
                                  ))
                              .toList(),
                          onSelected: (value) async {
                            if (value == null) return;
                            final productTypeId = _productTypeIdsByType[value];
                            if (productTypeId == null || productTypeId <= 0) {
                              _showMessage('نوع القطعة غير مرتبط بمعرف رسمي.');
                              return;
                            }
                            _activePieceIndices.add(pieceIndex);
                            _invalidatePricing(pieceIndex);
                            _updatePieceViewState(pieceIndex, () {
                              pieceTypes[pieceIndex] = value;
                            });
                            _selectPiece(pieceIndex);
                            _requestFocusAfterFrame(
                                _pieceFocusNodes[pieceIndex].measurements);
                            await _loadExpectedLoyaltyPoints(pieceIndex);
                            await loadMeasurementPreview(
                              pieceIndex: pieceIndex,
                              preserveExisting: false,
                            );
                          },
                        ),
                      ),
                      FocusTraversalOrder(
                          order: const NumericFocusOrder(2),
                          child: _legacyReadOnlyField(
                              context,
                              'النقاط المتوقعة',
                              _formatExpectedLoyaltyPoints(
                                  _expectedLoyaltyPoints[pieceIndex]),
                              contentPadding: row1ContentPadding)),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(3),
                        child: _pieceField(
                          context,
                          'عدد القطع',
                          quantityControllers[pieceIndex],
                          number: true,
                          pieceIndex: pieceIndex,
                          fieldKey: 'quantity',
                          contentPadding: row1ContentPadding,
                          focusNode: _pieceFocusNodes[pieceIndex].quantity,
                          onSubmitted: (_) => _advanceFromQuantity(pieceIndex),
                          onChanged: (_) {
                            _invalidatePricing(pieceIndex);
                            _updateCurrentOrderPoints();
                            _scheduleQuantityConsumption(pieceIndex);
                            _notifyPieceChanged(pieceIndex);
                          },
                          enabled: !_isTailoringEdit,
                        ),
                      ),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(4),
                        child: _pieceField(
                          context,
                          'كود القماش',
                          fabricCodeControllers[pieceIndex],
                          pieceIndex: pieceIndex,
                          fieldKey: 'fabricCode',
                          contentPadding: row1ContentPadding,
                          focusNode: _pieceFocusNodes[pieceIndex].fabricCode,
                          onSubmitted: (_) => _advanceFromFabric(pieceIndex),
                          onChanged: (_) async {
                            _invalidatePricing(pieceIndex);
                            _notifyPieceChanged(pieceIndex);
                            await _syncFabricDataForPiece(pieceIndex);
                            _notifyPieceChanged(pieceIndex);
                            await _schedulePricing(pieceIndex);
                          },
                          enabled: _pieceCanEditDetails(pieceIndex),
                        ),
                      ),
                      FocusTraversalOrder(
                          order: const NumericFocusOrder(5),
                          child: _legacyReadOnlyField(context, 'نوع القماش',
                              fabricTypeControllers[pieceIndex].text,
                              contentPadding: row1ContentPadding)),
                      FocusTraversalOrder(
                          order: const NumericFocusOrder(6),
                          child: _legacyReadOnlyField(context, 'لون القماش',
                              fabricColorControllers[pieceIndex].text,
                              contentPadding: row1ContentPadding)),
                      FocusTraversalOrder(
                          order: const NumericFocusOrder(7),
                          child: _legacyReadOnlyField(context, 'رقم الكتالوج',
                              catalogNumberControllers[pieceIndex].text,
                              contentPadding: row1ContentPadding)),
                    ];

                    final row2Fields = <Widget>[
                      FocusTraversalOrder(
                          order: const NumericFocusOrder(8),
                          child: _pieceField(context, 'طلب رقم 1',
                              notes1Controllers[pieceIndex],
                              pieceIndex: pieceIndex,
                              fieldKey: 'notes1',
                              focusNode: _pieceFocusNodes[pieceIndex].request1,
                              onSubmitted: (_) => _requestFocusAfterFrame(
                                  _pieceFocusNodes[pieceIndex].request2),
                              enabled: _pieceCanEditDetails(pieceIndex))),
                      FocusTraversalOrder(
                          order: const NumericFocusOrder(9),
                          child: _pieceField(context, 'طلب رقم 2',
                              notes2Controllers[pieceIndex],
                              pieceIndex: pieceIndex,
                              fieldKey: 'notes2',
                              focusNode: _pieceFocusNodes[pieceIndex].request2,
                              onSubmitted: (_) => _requestFocusAfterFrame(
                                  _pieceFocusNodes[pieceIndex].request3),
                              enabled: _pieceCanEditDetails(pieceIndex))),
                      FocusTraversalOrder(
                          order: const NumericFocusOrder(10),
                          child: _pieceField(context, 'طلبات خاصة',
                              specialRequestsControllers[pieceIndex],
                              pieceIndex: pieceIndex,
                              fieldKey: 'specialRequests',
                              focusNode: _pieceFocusNodes[pieceIndex].request3,
                              onSubmitted: (_) =>
                                  _advanceAfterPiece(pieceIndex),
                              enabled: _pieceCanEditDetails(pieceIndex))),
                      _legacyReadOnlyField(
                        context,
                        'الاستهلاك',
                        requiredConsumption == 0
                            ? '0 '
                            : '${requiredConsumption.toStringAsFixed(2)} ${_consumptionUnits[pieceIndex]}',
                      ),
                      _fabricAvailableField(
                          context,
                          pieceIndex,
                          availableInches,
                          requiredConsumption,
                          isFabricShortage),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(18),
                        child: SizedBox(
                          height: 40,
                          child: FilledButton.icon(
                            focusNode:
                                _pieceFocusNodes[pieceIndex].measurements,
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  const Color.fromARGB(255, 2, 225, 180),
                              foregroundColor:
                                  const Color.fromARGB(255, 0, 6, 4),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                            key:
                                ValueKey('sales-edit-measurements-$pieceIndex'),
                            onPressed: pieceType.isEmpty ||
                                    !_pieceCanEditMeasurements(pieceIndex)
                                ? null
                                : () {
                                    _selectPiece(pieceIndex);
                                    _openMeasurements(pieceIndex);
                                  },
                            icon: const Icon(Icons.straighten, size: 24),
                            label: const Text('المقاسات',
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                    ];

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: spacing,
                          runSpacing: 1,
                          children: row1Fields
                              .map((field) => SizedBox(
                                  width: row1Width, height: 45, child: field))
                              .toList(),
                        ),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: spacing,
                          runSpacing: 1,
                          children: row2Fields
                              .map((field) => SizedBox(
                                  width: row2Width, height: 50, child: field))
                              .toList(),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (pieceType.isNotEmpty &&
                  !(_hiddenMeasurementRows[pieceIndex] ?? false)) ...[
                const SizedBox(height: 7),
                _buildInlineMeasurements(context, pieceType, pieceIndex),
                if (_consumptionMessages[pieceIndex].isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _consumptionMessages[pieceIndex],
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 12),
                    ),
                  ),
              ],
              if (pricingQuote != null && !pricingQuote.isReady)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    pricingQuote.reason,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  double? _fabricAvailableInches(int pieceIndex) {
    final restoredText = availableInchesControllers[pieceIndex].text.trim();
    if (restoredText.isNotEmpty && restoredText != '---') {
      final parsed = double.tryParse(restoredText.replaceAll(',', '.'));
      if (parsed != null) return parsed;
    }

    final code = fabricCodeControllers[pieceIndex].text.trim();
    if (code.isEmpty) return null;
    final snapshot = _fabricStockByCode[code.toUpperCase()];
    return snapshot?.availableInches;
  }

  Widget _fabricAvailableField(BuildContext context, int pieceIndex,
      double? availableInches, double requiredConsumption, bool isShortage) {
    final value =
        availableInches == null ? '---' : availableInches.toStringAsFixed(1);
    return Container(
      height: 40,
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        color: isShortage
            ? (Theme.of(context).brightness == Brightness.light
                ? const Color(0xFFFDECEC)
                : const Color.fromARGB(255, 160, 11, 0))
            : (Theme.of(context).brightness == Brightness.light
                ? const Color(0xFFEAF7F2)
                : const Color.fromARGB(255, 101, 224, 165)),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isShortage
              ? const Color.fromARGB(255, 160, 11, 0)
              : const Color.fromARGB(255, 11, 79, 33),
          width: isShortage ? 1.4 : 1,
        ),
      ),
      child: InputDecorator(
        decoration: _pieceDecoration(context, 'الكمية المتوفرة').copyWith(
          filled: true,
          fillColor: _colors(context).fieldSurface,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: _fieldFontSize,
                    color: isShortage
                        ? const Color(0xFFFFF1C2)
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (isShortage)
              Text(
                'القماش لايكفي',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: Color.fromARGB(255, 160, 11, 0),
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _advanceFromFabric(int pieceIndex) async {
    final epoch = _draftEpoch;
    final controller = fabricCodeControllers[pieceIndex];
    final input = controller.text.trim();
    if (input.isEmpty) {
      _showMessage('أدخل كود القماش قبل المتابعة.');
      _requestFocusAfterFrame(_pieceFocusNodes[pieceIndex].fabricCode);
      return;
    }
    var code = input.toUpperCase();
    if (RegExp(r'^\d+$').hasMatch(input)) {
      try {
        final response = await http.get(
            Uri.parse('$_baseUrl/settings/code-prefixes/FabricCodePrefix'));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw const FormatException();
        }
        final setting = jsonDecode(response.body) as Map<String, dynamic>;
        final prefix = (setting['currentValue'] ?? '').toString().trim();
        if (prefix.isEmpty) throw const FormatException();
        code = '${prefix.toUpperCase()}$input';
      } catch (_) {
        if (_isCurrentDraft(epoch, pieceIndex) && controller.text.trim() == input) {
          _showMessage('تعذر تحميل بادئة كود القماش. حاول مجددًا.');
        }
        return;
      }
    }
    if (!_isCurrentDraft(epoch, pieceIndex) || controller.text.trim() != input) {
      return;
    }
    if (!_fabricStockByCode.containsKey(code) && !await _loadFabricStockData()) {
      if (_isCurrentDraft(epoch, pieceIndex) && controller.text.trim() == input) {
        _showMessage('تعذر تحميل بيانات الأقمشة. حاول مجددًا.');
      }
      return;
    }
    if (!_isCurrentDraft(epoch, pieceIndex) || controller.text.trim() != input) {
      return;
    }
    if (!_fabricStockByCode.containsKey(code)) {
      fabricTypeControllers[pieceIndex].clear();
      fabricColorControllers[pieceIndex].clear();
      catalogNumberControllers[pieceIndex].clear();
      availableInchesControllers[pieceIndex].clear();
      _invalidatePricing(pieceIndex);
      _notifyPieceChanged(pieceIndex);
      _showMessage('لم يتم العثور على القماش بهذا الكود.');
      return;
    }
    controller.text = code;
    _invalidatePricing(pieceIndex);
    await _syncFabricDataForPiece(pieceIndex);
    if (!_isCurrentDraft(epoch, pieceIndex) || controller.text.trim() != code) {
      return;
    }
    _notifyPieceChanged(pieceIndex);
    _requestFocusAfterFrame(_pieceFocusNodes[pieceIndex].quantity);
    unawaited(_schedulePricing(pieceIndex));
  }

  void _advanceFromQuantity(int pieceIndex) {
    final quantity = int.tryParse(quantityControllers[pieceIndex].text.trim());
    if (quantity == null || quantity <= 0) {
      _showMessage('أدخل عدد قطع صحيحاً قبل المتابعة.');
      _requestFocusAfterFrame(_pieceFocusNodes[pieceIndex].quantity);
      return;
    }
    _requestFocusAfterFrame(_pieceFocusNodes[pieceIndex].request1);
  }

  void _advanceAfterPiece(int pieceIndex) {
    final nextIndex = _activePieceIndices
        .where((index) => index > pieceIndex && index < piecesCount)
        .toList()
      ..sort();
    if (nextIndex.isNotEmpty) {
      _requestFocusAfterFrame(_pieceFocusNodes[nextIndex.first].pieceType);
      return;
    }
    _requestFocusAfterFrame(deliveryDaysFocusNode);
  }

  void _advanceFromDeliveryDate() {
    final value = deliveryDateController.text.trim();
    if (value.isNotEmpty && DateTime.tryParse(value) == null) {
      _showMessage('أدخل تاريخ استلام صحيحاً قبل المتابعة.');
      _requestFocusAfterFrame(deliveryDateFocusNode);
      return;
    }
    _requestFocusAfterFrame(saveOrderFocusNode);
  }

  Widget _pricingStatusField(BuildContext context, int pieceIndex) {
    final quote = _pricingQuotes[pieceIndex];
    final text = quote == null
        ? 'بانتظار المعاينة'
        : quote.isReady
            ? quote.finalPriceTotal.toStringAsFixed(2)
            : 'غير جاهز';
    return InputDecorator(
      decoration: _pieceDecoration(context, 'سعر البيع').copyWith(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: quote?.isReady == true ? _primaryBlue : _textSoft,
          fontSize: _fieldFontSize,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _pieceField(
    BuildContext context,
    String label,
    TextEditingController controller, {
    bool number = false,
    int? pieceIndex,
    String? fieldKey,
    EdgeInsets? contentPadding,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
    FocusNode? focusNode,
    bool enabled = true,
  }) {
    return Focus(
      child: TextField(
        key: ValueKey('sales-piece-${pieceIndex ?? -1}-$fieldKey'),
        controller: controller,
        focusNode: focusNode,
        readOnly: !enabled,
        onChanged: onChanged,
        decoration:
            _pieceDecoration(context, label, contentPadding: contentPadding),
        keyboardType: number ? TextInputType.number : null,
        textInputAction: TextInputAction.next,
        onSubmitted: onSubmitted ?? (_) => FocusScope.of(context).nextFocus(),
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(fontSize: _fieldFontSize, color: _textMain),
      ),
    );
  }

  Widget _legacyReadOnlyField(BuildContext context, String label, String value,
          {EdgeInsets? contentPadding}) =>
      InputDecorator(
        decoration:
            _pieceDecoration(context, label, contentPadding: contentPadding),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: _fieldFontSize,
              color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );

  Widget _buildInlineMeasurements(
      BuildContext context, String pieceType, int pieceIndex) {
    final fields = _measurementFieldsForPiece(pieceType);
    if (fields.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, constraints) {
      const spacing = 4.0;
      final count = fields.length;
      final totalSpacing = spacing * (count > 0 ? count - 1 : 0);
      final itemWidth =
          count == 0 ? 0.0 : (constraints.maxWidth - totalSpacing) / count;
      return Wrap(
        spacing: spacing,
        runSpacing: 1,
        children: fields
            .map((field) => SizedBox(
                  width: itemWidth,
                  height: 40,
                  child: _measurementSmallField(
                      context: context,
                      label: field,
                      value: measurementValuesByType[
                              _pieceMeasurementKey(pieceIndex)]?[field] ??
                          '0'),
                ))
            .toList(),
      );
    });
  }

  Widget _measurementSmallField(
          {required BuildContext context,
          required String label,
          required String value}) =>
      InputDecorator(
        decoration: _pieceDecoration(context, label).copyWith(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 4, vertical: 4)),
        child: Text(
          _formatInches(value),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontSize: _fieldFontSize,
              color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );

  String _formatInches(String value) {
    if (value == '0' || value.trim().isEmpty) return '0';
    final number = double.tryParse(value.replaceAll(',', '.'));
    if (number == null) return value;
    final formatted = number == number.truncateToDouble()
        ? number.toInt().toString()
        : number
            .toString()
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '');
    return formatted;
  }

  InputDecoration _pieceDecoration(BuildContext context, String label,
      {bool selected = false, EdgeInsets? contentPadding}) {
    final theme = Theme.of(context);
    final colors = _colors(context);
    final borderColor = selected ? colors.focusedBorder : colors.normalBorder;
    final fillColor = colors.fieldSurface;
    final labelColor = colors.labelText;
    return InputDecoration(
      labelText: label,
      labelStyle: theme.textTheme.labelSmall
          ?.copyWith(fontSize: _fieldLabelFontSize, color: labelColor),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: fillColor,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: BorderSide(color: borderColor)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: BorderSide(color: borderColor)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: BorderSide(color: borderColor, width: 1.6)),
      isDense: true,
      contentPadding: contentPadding ??
          const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
    );
  }

  Widget _darkCard(BuildContext context, Widget child) {
    final isLightTheme = Theme.of(context).brightness == Brightness.light;
    final colors = _colors(context);
    return Card(
      elevation: 1.5,
      color: colors.cardSurface,
      shadowColor: Colors.black.withValues(alpha: isLightTheme ? 0.04 : 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(5),
        side: BorderSide(
            color: (isLightTheme ? colors.normalBorder : _borderSoft)
                .withValues(alpha: isLightTheme ? 0.85 : 0.7)),
      ),
      child: Padding(padding: const EdgeInsets.all(10), child: child),
    );
  }

  TextStyle _sectionTitleStyle(BuildContext context) {
    return UiPalette.adaptiveTextStyle(
      context,
      backgroundColor: const Color.fromARGB(255, 10, 15, 21),
      fontSize: _sectionTitleFontSize,
      fontWeight: FontWeight.w700,
    );
  }
}

class _SalesColorPalette {
  const _SalesColorPalette.light()
      : screenBackground = const Color(0xFFF4F7FA),
        headerBackground = const Color(0xFFFFFFFF),
        cardSurface = const Color(0xFFFFFFFF),
        pieceCardSurface = const Color(0xFFFFFFFF),
        pieceHeaderSurface = const Color(0xFFF7FAFC),
        fieldSurface = const Color(0xFFFFFFFF),
        readOnlyFieldSurface = const Color(0xFFF1F5F9),
        primaryText = const Color(0xFF172033),
        secondaryText = const Color(0xFF5B687A),
        labelText = const Color(0xFF475569),
        normalBorder = const Color(0xFFCBD5E1),
        focusedBorder = const Color(0xFF168F86),
        selectedBorder = const Color(0xFF168F86),
        disabledSurface = const Color(0xFFE9EEF4),
        disabledText = const Color(0xFF7A8696),
        primaryAction = const Color(0xFF168F86),
        onPrimaryAction = const Color(0xFFFFFFFF),
        danger = const Color(0xFFC43D3D),
        warning = const Color(0xFFB7791F),
        success = const Color(0xFF18855B),
        loadingOverlay = const Color(0xCCF4F7FA),
        dropdownSurface = const Color(0xFFFFFFFF),
        dropdownText = const Color(0xFF172033);

  const _SalesColorPalette.dark()
      : screenBackground = const Color.fromARGB(255, 12, 20, 32),
        headerBackground = const Color.fromARGB(255, 18, 28, 40),
        cardSurface = const Color.fromARGB(255, 18, 28, 40),
        pieceCardSurface = const Color.fromARGB(255, 18, 28, 40),
        pieceHeaderSurface = const Color.fromARGB(255, 10, 18, 28),
        fieldSurface = const Color.fromARGB(255, 13, 19, 28),
        readOnlyFieldSurface = const Color.fromARGB(255, 13, 19, 28),
        primaryText = const Color(0xFFEAF2FF),
        secondaryText = const Color(0xFFB7C7DA),
        labelText = const Color(0xFFB7C7DA),
        normalBorder = const Color.fromARGB(255, 43, 104, 101),
        focusedBorder = const Color.fromARGB(255, 2, 225, 180),
        selectedBorder = const Color(0xFF7DE7D1),
        disabledSurface = const Color.fromARGB(255, 18, 28, 40),
        disabledText = const Color(0xFF7F93A8),
        primaryAction = const Color.fromARGB(255, 2, 225, 180),
        onPrimaryAction = const Color(0xFF000001),
        danger = const Color(0xFFEF5350),
        warning = const Color(0xFFFFD166),
        success = const Color(0xFF65E0A5),
        loadingOverlay = const Color(0xB30C1420),
        dropdownSurface = const Color(0xFF101820),
        dropdownText = const Color(0xFFEAF2FF);

  final Color screenBackground;
  final Color headerBackground;
  final Color cardSurface;
  final Color pieceCardSurface;
  final Color pieceHeaderSurface;
  final Color fieldSurface;
  final Color readOnlyFieldSurface;
  final Color primaryText;
  final Color secondaryText;
  final Color labelText;
  final Color normalBorder;
  final Color focusedBorder;
  final Color selectedBorder;
  final Color disabledSurface;
  final Color disabledText;
  final Color primaryAction;
  final Color onPrimaryAction;
  final Color danger;
  final Color warning;
  final Color success;
  final Color loadingOverlay;
  final Color dropdownSurface;
  final Color dropdownText;
}

class _FabricStockSnapshot {
  const _FabricStockSnapshot({
    required this.fabricType,
    required this.fabricColor,
    required this.catalogNumber,
    required this.availableInches,
  });

  final String fabricType;
  final String fabricColor;
  final String catalogNumber;
  final double availableInches;
}

class _SalesPricingQuote {
  const _SalesPricingQuote({
    required this.isReady,
    required this.reason,
    required this.inchPrice,
    required this.finalPriceTotal,
    required this.pieceProfitValuePerPiece,
    required this.globalProfitValuePerPiece,
    this.officialMeasurements = const [],
    this.measurementCostQuoteVersion,
  });

  factory _SalesPricingQuote.fromJson(
      Map<String, dynamic> json, List<Map<String, num>> officialMeasurements) {
    final reasons =
        (json['reasons'] as List?)?.map((item) => item.toString()).join(' ');
    return _SalesPricingQuote(
      isReady: json['isReady'] == true,
      reason:
          reasons?.isNotEmpty == true ? reasons! : 'تعذر احتساب سعر القطعة.',
      inchPrice: (json['inchPrice'] as num?)?.toDouble() ?? 0,
      finalPriceTotal: (json['finalPriceTotal'] as num?)?.toDouble() ?? 0,
      pieceProfitValuePerPiece:
          (json['pieceProfitValuePerPiece'] as num?)?.toDouble() ?? 0,
      globalProfitValuePerPiece:
          (json['globalProfitValuePerPiece'] as num?)?.toDouble() ?? 0,
      officialMeasurements: officialMeasurements,
      measurementCostQuoteVersion:
          json['measurementCostQuoteVersion'] as String?,
    );
  }

  factory _SalesPricingQuote.notReady(String reason) => _SalesPricingQuote(
        isReady: false,
        reason: reason,
        inchPrice: 0,
        finalPriceTotal: 0,
        pieceProfitValuePerPiece: 0,
        globalProfitValuePerPiece: 0,
      );

  final bool isReady;
  final String reason;
  final double inchPrice;
  final double finalPriceTotal;
  final double pieceProfitValuePerPiece;
  final double globalProfitValuePerPiece;
  final List<Map<String, num>> officialMeasurements;
  final String? measurementCostQuoteVersion;
}

class _SalesDraft {
  const _SalesDraft({
    this.requestReference,
    this.createPayload,
    required this.number,
    required this.customerId,
    required this.customerFound,
    required this.customerName,
    required this.customerCode,
    required this.phone,
    required this.referrer,
    required this.relationship,
    required this.total,
    required this.paid,
    required this.discount,
    required this.remaining,
    required this.deliveryDate,
    required this.pieceTypes,
    required this.quantities,
    required this.fabricCodes,
    required this.fabricTypes,
    required this.fabricColors,
    required this.catalogNumbers,
    required this.availableInches,
    required this.notes1,
    required this.notes2,
    required this.specialRequests,
    required this.measurements,
  });

  factory _SalesDraft.fromJson(Map<String, dynamic> json) => _SalesDraft(
        requestReference: json['requestReference'] as String?,
        createPayload: json['createPayload'] as Map<String, dynamic>?,
        number: (json['number'] as num?)?.toInt() ?? 1,
        customerId: (json['customerId'] as num?)?.toInt() ?? 0,
        customerFound: json['customerFound'] as bool? ?? false,
        customerName: json['customerName']?.toString() ?? '',
        customerCode: json['customerCode']?.toString() ?? '',
        phone: json['phone']?.toString() ?? '',
        referrer: json['referrer']?.toString() ?? '',
        relationship: json['relationship']?.toString() ?? '',
        total: json['total']?.toString() ?? '0.00',
        paid: json['paid']?.toString() ?? '0.00',
        discount: json['discount']?.toString() ?? '0.00',
        remaining: json['remaining']?.toString() ?? '0.00',
        deliveryDate: json['deliveryDate']?.toString() ?? '',
        pieceTypes: (json['pieceTypes'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [''],
        quantities: (json['quantities'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const ['1'],
        fabricCodes: (json['fabricCodes'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        fabricTypes: (json['fabricTypes'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        fabricColors: (json['fabricColors'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        catalogNumbers: (json['catalogNumbers'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        availableInches: (json['availableInches'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        notes1: (json['notes1'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        notes2: (json['notes2'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        specialRequests: (json['specialRequests'] as List?)
                ?.map((item) => item.toString())
                .toList() ??
            const [],
        measurements: ((json['measurements'] as Map?) ?? const {})
            .map((key, value) => MapEntry(
                  key.toString(),
                  (value as Map?)?.map(
                        (innerKey, innerValue) => MapEntry(
                            innerKey.toString(), innerValue.toString()),
                      ) ??
                      const <String, String>{},
                )),
      );

  Map<String, dynamic> toJson() => {
        'schemaVersion': 2,
        'requestReference': requestReference,
        'createPayload': createPayload,
        'number': number,
        'customerId': customerId,
        'customerFound': customerFound,
        'customerName': customerName,
        'customerCode': customerCode,
        'phone': phone,
        'referrer': referrer,
        'relationship': relationship,
        'total': total,
        'paid': paid,
        'discount': discount,
        'remaining': remaining,
        'deliveryDate': deliveryDate,
        'pieceTypes': pieceTypes,
        'quantities': quantities,
        'fabricCodes': fabricCodes,
        'fabricTypes': fabricTypes,
        'fabricColors': fabricColors,
        'catalogNumbers': catalogNumbers,
        'availableInches': availableInches,
        'notes1': notes1,
        'notes2': notes2,
        'specialRequests': specialRequests,
        'measurements': {
          for (final entry in measurements.entries)
            entry.key: {
              for (final inner in entry.value.entries) inner.key: inner.value
            }
        },
      };

  final int number;
  final String? requestReference;
  final Map<String, dynamic>? createPayload;
  final int customerId;
  final bool customerFound;
  final String customerName;
  final String customerCode;
  final String phone;
  final String referrer;
  final String relationship;
  final String total;
  final String paid;
  final String discount;
  final String remaining;
  final String deliveryDate;
  final List<String> pieceTypes;
  final List<String> quantities;
  final List<String> fabricCodes;
  final List<String> fabricTypes;
  final List<String> fabricColors;
  final List<String> catalogNumbers;
  final List<String> availableInches;
  final List<String> notes1;
  final List<String> notes2;
  final List<String> specialRequests;
  final Map<String, Map<String, String>> measurements;
}
