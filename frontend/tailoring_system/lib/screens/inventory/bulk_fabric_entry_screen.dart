import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../core/app_navigation.dart';
import '../../core/ui_palette.dart';
import '../../models/pending_receipt_storage.dart';
import '../../services/auth_state.dart';
import '../printing_screen.dart';

String _friendlyInventorySaveError(http.Response response) {
  final raw = response.body.trim();
  if (raw.isEmpty) {
    return 'تعذر حفظ الدفعة. يرجى مراجعة البيانات ثم إعادة المحاولة.';
  }

  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      final userFriendly = decoded['userFriendlyMessage']?.toString();
      final message = decoded['message']?.toString();
      final friendly = (userFriendly ?? message ?? '').trim();
      if (friendly.isNotEmpty && friendly.toLowerCase() != 'null') {
        return friendly;
      }
    }
  } catch (_) {
    // Ignore malformed JSON and fall back to safe cleanup below.
  }

  if (raw.startsWith('{') || raw.startsWith('[')) {
    return 'تعذر حفظ الدفعة. يرجى مراجعة البيانات ثم إعادة المحاولة.';
  }

  return raw;
}

List<double> distributeRollQuantities({
  required int rollCount,
  required double totalQuantity,
}) {
  final safeCount = rollCount > 0 ? rollCount : 1;
  if (safeCount == 1) {
    return [totalQuantity];
  }

  final base = totalQuantity / safeCount;
  final values = List<double>.filled(safeCount, base, growable: false);
  final roundedSum = values.fold<double>(0, (sum, value) => sum + value);
  final delta = totalQuantity - roundedSum;
  values[safeCount - 1] = values.last + delta;

  return values
      .map((value) => double.parse(value.toStringAsFixed(6)))
      .toList(growable: false);
}

String? validateRollQuantities({
  required double expectedTotal,
  required List<Object> rolls,
}) {
  final total = rolls.fold<double>(0, (sum, rawRoll) {
    final quantity = switch (rawRoll) {
      _RollEntryItem(:final quantityYardsController) => double.tryParse(quantityYardsController.text.trim().replaceAll(',', '.')) ?? 0,
      FabricRollQuantityInput(:final quantityYardsController) => double.tryParse(quantityYardsController.text.trim().replaceAll(',', '.')) ?? 0,
      _ => 0.0,
    };
    return sum + quantity;
  });

  final difference = total - expectedTotal;
  if ((difference.abs() > 0.0001)) {
    final deltaText = difference.abs().toStringAsFixed(3);
    final direction = difference > 0 ? 'زيادة' : 'نقصان';
    return 'لا يمكن حفظ الاستلام: كمية البند المطلوبة هي ${expectedTotal.toStringAsFixed(3)} ياردة، مجموع كميات الرولات المدخلة هو ${total.toStringAsFixed(3)} ياردة، والفرق هو $direction قدره $deltaText ياردة.';
  }

  return null;
}

Map<String, dynamic> buildFabricReceiptPayload({
  required bool isPendingStorage,
  PendingReceiptStorage? pendingReceipt,
  required String batchCatalogNumber,
  required String itemCode,
  required String fabricTypeCode,
  required double fabricWidth,
  required String colorValue,
  required int unitId,
  required String sourceOperationId,
  required List<Map<String, dynamic>> rolls,
  Map<String, dynamic>? extraFields,
}) {
  final usesOfficialLinkedSupplierInvoiceAccount = isPendingStorage &&
      pendingReceipt != null &&
      pendingReceipt.supplierInvoiceLineId != null &&
      pendingReceipt.supplierInvoiceLineId! > 0;

  final approved = {
    'opposingLedgerAccountCode': usesOfficialLinkedSupplierInvoiceAccount ? '1120' : '2100',
  };

  if (isPendingStorage) {
    if (pendingReceipt == null) {
      throw ArgumentError('pendingReceipt is required when isPendingStorage is true.');
    }

    final payload = {
      'goodsReceiptItemId': pendingReceipt.goodsReceiptItemId,
      'catalogNumber': batchCatalogNumber.trim(),
      'itemCode': itemCode.trim(),
      'fabricTypeCode': fabricTypeCode.trim(),
      'fabricWidth': fabricWidth,
      'colorValue': colorValue.trim(),
      'unitId': unitId,
      'sourceOperationId': sourceOperationId,
      'rolls': rolls,
    };

    return {...payload, ...approved, ...(extraFields ?? const {})};
  }

  final payload = {
    'rolls': rolls,
  };
  return {...payload, ...approved, ...(extraFields ?? const {})};
}

class FabricCodeUtils {
  static String _normalizeCode(String value) => value.trim().toUpperCase();

  static String nextFabricCode(
    List<String> existingCodes, {
    String prefix = 'FA',
    int width = 4,
  }) {
    final normalizedPrefix = _normalizeCode(prefix);
    final resolvedPrefix = normalizedPrefix.isEmpty ? 'FA' : normalizedPrefix;

    int maxNumber = 0;
    for (final code in existingCodes.map(_normalizeCode)) {
      if (code.isEmpty || !code.startsWith(resolvedPrefix)) {
        continue;
      }

      final numeric = code.substring(resolvedPrefix.length);
      if (!RegExp(r'^\d+$').hasMatch(numeric)) {
        continue;
      }

      final parsed = int.tryParse(numeric);
      if (parsed != null && parsed > maxNumber) {
        maxNumber = parsed;
      }
    }

    return '$resolvedPrefix${(maxNumber + 1).toString().padLeft(width, '0')}';
  }

  static String nextCatalogNumber(
    List<String> existingCatalogs, {
    String prefix = 'CAT',
    int width = 4,
  }) {
    final normalizedPrefix = _normalizeCode(prefix);
    final resolvedPrefix = normalizedPrefix.isEmpty ? 'CAT' : normalizedPrefix;

    int maxNumber = 0;
    for (final code in existingCatalogs.map(_normalizeCode)) {
      if (code.isEmpty || !code.startsWith(resolvedPrefix)) {
        continue;
      }

      final numeric = code.substring(resolvedPrefix.length);
      if (!RegExp(r'^\d+$').hasMatch(numeric)) {
        continue;
      }

      final parsed = int.tryParse(numeric);
      if (parsed != null && parsed > maxNumber) {
        maxNumber = parsed;
      }
    }

    return '$resolvedPrefix${(maxNumber + 1).toString().padLeft(width, '0')}';
  }

  static List<String> nextUniqueFabricCodesForBatch({
    required int count,
    required List<String> existingCodes,
    required List<String> currentBatchCodes,
    String prefix = 'FA',
    int width = 4,
  }) {
    final used = <String>{};
    for (final code in existingCodes.map(_normalizeCode)) {
      if (code.isNotEmpty) {
        used.add(code);
      }
    }
    for (final code in currentBatchCodes.map(_normalizeCode)) {
      if (code.isNotEmpty) {
        used.add(code);
      }
    }

    final result = <String>[];
    for (var i = 0; i < count; i++) {
      final next = nextFabricCode(used.toList(), prefix: prefix, width: width);
      used.add(next);
      result.add(next);
    }
    return result;
  }

  static String formatYardPriceDisplay(num value) {
    final numeric = value.toDouble();
    if (numeric.isNaN || numeric.isInfinite) {
      return '0';
    }

    final text = numeric.toStringAsFixed(2);
    if (text.endsWith('.00')) {
      return text.substring(0, text.length - 3);
    }
    if (text.endsWith('0')) {
      return text.substring(0, text.length - 1);
    }
    return text;
  }
}

class _FabricBatchUtils {
  static String nextCatalogNumber(
    List<String> existingCatalogs, {
    String prefix = 'CAT',
    int width = 4,
  }) => FabricCodeUtils.nextCatalogNumber(existingCatalogs, prefix: prefix, width: width);

  static double inchPriceFromYardPrice(double yardPrice) => yardPrice > 0 ? yardPrice / 36.0 : 0.0;

  static double batchTotalYards(List<_RollEntryItem> rolls) => rolls.fold(0.0, (sum, roll) {
        final yards = double.tryParse(roll.quantityYardsController.text.trim().replaceAll(',', '.')) ?? 0;
        return sum + yards;
      });

  static double batchTotalCost(List<_RollEntryItem> rolls) => rolls.fold(0.0, (sum, roll) {
        final yards = double.tryParse(roll.quantityYardsController.text.trim().replaceAll(',', '.')) ?? 0;
        final price = double.tryParse(roll.yardPriceController.text.trim().replaceAll(',', '.')) ?? 0;
        return sum + (yards * price);
      });
}

class FabricEntryScreenPalette {
  const FabricEntryScreenPalette({
    required this.screenBackground,
    required this.surfaceCard,
    required this.surfaceSoft,
    required this.primary,
    required this.primaryStrong,
    required this.accent,
    required this.textMain,
    required this.textSoft,
    required this.border,
  });

  final Color screenBackground;
  final Color surfaceCard;
  final Color surfaceSoft;
  final Color primary;
  final Color primaryStrong;
  final Color accent;
  final Color textMain;
  final Color textSoft;
  final Color border;

  static const defaults = FabricEntryScreenPalette(
    screenBackground: UiPalette.screenBackground,
    surfaceCard: Color.fromARGB(255, 18, 31, 41),
    surfaceSoft: Color.fromARGB(255, 18, 31, 41),
    primary: UiPalette.primary,
    primaryStrong: UiPalette.primaryDark,
    accent: UiPalette.primary,
    textMain: UiPalette.textMain,
    textSoft: UiPalette.textSoft,
    border: UiPalette.primaryBorder,
  );
}

class BulkFabricEntryScreen extends StatefulWidget {
  const BulkFabricEntryScreen({
    super.key,
    this.palette = FabricEntryScreenPalette.defaults,
    this.pendingReceipt,
  });

  final FabricEntryScreenPalette palette;
  final PendingReceiptStorage? pendingReceipt;

  @override
  State<BulkFabricEntryScreen> createState() => _BulkFabricEntryScreenState();
}

class _InventoryFabricItem {
  const _InventoryFabricItem({
    required this.id,
    required this.code,
    required this.name,
    required this.color,
    required this.width,
    required this.unitPrice,
    required this.currentQuantity,
    required this.availableQuantity,
    required this.consumedQuantity,
    required this.catalogNumber,
  });

  final int id;
  final String code;
  final String name;
  final String color;
  final double width;
  final double unitPrice;
  final double currentQuantity;
  final double availableQuantity;
  final double consumedQuantity;
  final String catalogNumber;
}

class FabricRollQuantityInput {
  FabricRollQuantityInput({String quantityYards = ''}) : quantityYardsController = TextEditingController(text: quantityYards);

  final TextEditingController quantityYardsController;

  void dispose() {
    quantityYardsController.dispose();
  }
}

class _RollEntryItem {
  _RollEntryItem({
    String fabricCode = '',
    String catalogNumber = '',
    String fabricType = '',
    String fabricColor = '',
    String fabricWidth = '',
    String quantityYards = '',
    String yardPrice = '',
  })  : fabricCodeController = TextEditingController(text: fabricCode),
        catalogNumberController = TextEditingController(text: catalogNumber),
        fabricTypeController = TextEditingController(text: fabricType),
        fabricColorController = TextEditingController(text: fabricColor),
        fabricWidthController = TextEditingController(text: fabricWidth),
        quantityYardsController = TextEditingController(text: quantityYards),
        yardPriceController = TextEditingController(text: yardPrice),
        inchPriceController = TextEditingController(),
        totalRollCostController = TextEditingController();

  final TextEditingController fabricCodeController;
  final TextEditingController catalogNumberController;
  final TextEditingController fabricTypeController;
  final TextEditingController fabricColorController;
  final TextEditingController fabricWidthController;
  final TextEditingController quantityYardsController;
  final TextEditingController yardPriceController;
  final TextEditingController inchPriceController;
  final TextEditingController totalRollCostController;

  void updateCalculations() {
    final yards = double.tryParse(quantityYardsController.text.trim().replaceAll(',', '.')) ?? 0;
    final yardPrice = double.tryParse(yardPriceController.text.trim().replaceAll(',', '.')) ?? 0;

    final inchPrice = _FabricBatchUtils.inchPriceFromYardPrice(yardPrice);
    final totalCost = yards * yardPrice;

    inchPriceController.text = inchPrice > 0 ? inchPrice.toStringAsFixed(3) : '0.000';
    totalRollCostController.text = totalCost > 0 ? totalCost.toStringAsFixed(2) : '0.00';
    if (yardPrice > 0) {
      yardPriceController.text = FabricCodeUtils.formatYardPriceDisplay(yardPrice);
    }
  }

  void dispose() {
    fabricCodeController.dispose();
    catalogNumberController.dispose();
    fabricTypeController.dispose();
    fabricColorController.dispose();
    fabricWidthController.dispose();
    quantityYardsController.dispose();
    yardPriceController.dispose();
    inchPriceController.dispose();
    totalRollCostController.dispose();
  }
}

class _SupplierItem {
  const _SupplierItem({required this.id, required this.name, required this.code});
  final int id;
  final String name;
  final String code;
}

enum _FabricEntryMode { renewExisting, newFabric }

class _BulkFabricEntryScreenState extends State<BulkFabricEntryScreen> {
  static const _baseUrl = String.fromEnvironment('LUMAR_API_URL', defaultValue: 'http://127.0.0.1:5093');

  final _formKey = GlobalKey<FormState>();
  final _invoiceNumberController = TextEditingController();
  final _purchaseDateController = TextEditingController(text: DateFormat('yyyy/MM/dd').format(DateTime.now()));
  final _notesController = TextEditingController();
  final _fabricTypeController = TextEditingController();
  final _catalogNumberController = TextEditingController();
  final _fabricWidthController = TextEditingController();
  final _yardPriceController = TextEditingController();
  final _inchPriceController = TextEditingController();
  final _rollCountController = TextEditingController();

  String _fabricCodePrefix = 'FA';
  String _catalogNumberPrefix = 'CAT';

  DateTime _selectedDate = DateTime.now();
  int? _selectedSupplierId;
  List<_SupplierItem> _suppliers = [];
  bool _loadingSuppliers = false;
  bool _isSaving = false;
  _FabricEntryMode _mode = _FabricEntryMode.newFabric;
  List<_InventoryFabricItem> _availableInventory = [];
  final List<String> _allKnownFabricCodes = [];
  _InventoryFabricItem? _selectedExistingFabric;

  final List<_RollEntryItem> _rolls = [];

  static const _commonColors = [
    'أبيض',
    'سكري',
    'كريمي',
    'أوف وايت',
    'أسود',
    'كحلي',
    'رمادي',
    'بني',
    'بيج',
  ];

  @override
  void initState() {
    super.initState();
    _loadCodePrefixes();
    _loadSuppliers();
    _loadInventoryItems();
    _updateRollsFromCount();
    _applyPendingReceipt();
  }

  @override
  void dispose() {
    _invoiceNumberController.dispose();
    _purchaseDateController.dispose();
    _notesController.dispose();
    _fabricTypeController.dispose();
    _catalogNumberController.dispose();
    _fabricWidthController.dispose();
    _yardPriceController.dispose();
    _inchPriceController.dispose();
    _rollCountController.dispose();
    for (final roll in _rolls) {
      roll.dispose();
    }
    super.dispose();
  }

  void _applyPendingReceipt() {
    final pending = widget.pendingReceipt;
    if (pending == null || pending.itemType != 'Fabric') return;

    final rollCount = pending.rollCount ?? 1;
    _selectedSupplierId = pending.supplierId;
    _invoiceNumberController.text = pending.receiptNumber;
    _fabricTypeController.text = pending.itemDescription;
    _yardPriceController.text = FabricCodeUtils.formatYardPriceDisplay(pending.unitCost);
    _rollCountController.text = rollCount.toString();
    _catalogNumberController.text = _nextCatalogNumber();
    _updateRollsFromCount();

    for (var i = 0; i < _rolls.length; i++) {
      final roll = _rolls[i];
      roll.quantityYardsController.text = '';
      roll.yardPriceController.text = FabricCodeUtils.formatYardPriceDisplay(pending.unitCost);
      roll.fabricTypeController.text = pending.itemDescription;
      roll.updateCalculations();
    }
  }

  Future<void> _loadSuppliers() async {
    setState(() => _loadingSuppliers = true);
    try {
      final response = await http.get(Uri.parse('$_baseUrl/suppliers'));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          final list = decoded.whereType<Map<String, dynamic>>().map((item) {
            return _SupplierItem(
              id: item['supplierId'] as int,
              name: item['supplierName']?.toString() ?? '-',
              code: item['supplierCode']?.toString() ?? '',
            );
          }).toList();
          setState(() {
            _suppliers = list;
            if (_suppliers.isNotEmpty && _selectedSupplierId == null) {
              _selectedSupplierId = _suppliers.first.id;
            }
          });
        }
      }
    } catch (_) {
      // Ignore supplier loading issues and keep the form usable.
    } finally {
      if (mounted) setState(() => _loadingSuppliers = false);
    }
  }

  Future<void> _loadCodePrefixes() async {
    try {
      final response = await http.get(Uri.parse('$_baseUrl/settings/code-prefixes'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        return;
      }

      for (final item in decoded.whereType<Map<String, dynamic>>()) {
        final key = (item['key'] ?? item['SettingName'] ?? '').toString();
        final value = (item['currentValue'] ?? item['value'] ?? item['SettingValue'] ?? '').toString();
        if (key == 'FabricCodePrefix' && value.trim().isNotEmpty) {
          _fabricCodePrefix = value.trim().toUpperCase();
        } else if (key == 'CatalogNumberPrefix' && value.trim().isNotEmpty) {
          _catalogNumberPrefix = value.trim().toUpperCase();
        }
      }

      if (mounted) {
        setState(() {
          _refreshCatalogNumberSeed();
          if (_rolls.isNotEmpty) {
            _updateRollsFromCount();
          }
        });
      }
    } catch (_) {
      // Ignore prefix loading issues and keep the defaults in place.
    }
  }

  Future<void> _loadInventoryItems() async {
    try {
      _allKnownFabricCodes.clear();

      final response = await http.get(Uri.parse('$_baseUrl/inventory/items'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        return;
      }

      final inventory = decoded.whereType<Map<String, dynamic>>().map((item) {
        final category = (item['category'] ?? '').toString();
        final fabricCategory = (item['fabricCategory'] ?? '').toString();
        final isFabric = category.toLowerCase().contains('fabric') ||
            fabricCategory.toLowerCase().contains('fabric') ||
            category.toLowerCase().contains('قماش') ||
            fabricCategory.toLowerCase().contains('قماش');

        final code = (item['itemCode'] ?? '').toString();
        final normalized = code.trim();
        if (normalized.toUpperCase().startsWith('FA') && RegExp(r'^FA\d+$').hasMatch(normalized.toUpperCase())) {
          _allKnownFabricCodes.add(normalized.toUpperCase());
        }

        if (normalized.toUpperCase().startsWith('FAB') && RegExp(r'^FAB\d+$').hasMatch(normalized.toUpperCase())) {
          _allKnownFabricCodes.add(normalized.toUpperCase());
        }

        if (!isFabric) {
          return null;
        }

        final name = (item['itemName'] ?? '').toString();
        final color = (item['fabricColor'] ?? '').toString();
        final width = (item['fabricWidth'] as num?)?.toDouble() ?? 0;
        final unitPrice = (item['yardPrice'] as num?)?.toDouble() ?? 0;
        final currentQuantity = (item['currentQuantity'] as num?)?.toDouble() ?? 0;
        final availableQuantity = (item['availableQuantity'] as num?)?.toDouble() ?? 0;
        final consumedQuantity = (item['reservedQuantity'] as num?)?.toDouble() ?? 0;
        final catalog = (item['barcode'] ?? '').toString();

        return _InventoryFabricItem(
          id: item['inventoryItemId'] as int? ?? 0,
          code: code,
          name: name,
          color: color,
          width: width,
          unitPrice: unitPrice,
          currentQuantity: currentQuantity,
          availableQuantity: availableQuantity,
          consumedQuantity: consumedQuantity,
          catalogNumber: catalog,
        );
      }).whereType<_InventoryFabricItem>().toList();

      if (mounted) {
        setState(() {
          _availableInventory = inventory;
          if (_availableInventory.isNotEmpty && _selectedExistingFabric == null) {
            _selectedExistingFabric = _availableInventory.first;
            if (_mode == _FabricEntryMode.renewExisting) {
              _applySelectedFabric();
            }
          }
          if (_mode == _FabricEntryMode.newFabric) {
            _refreshCatalogNumberSeed();
          }
        });
        if (_mode == _FabricEntryMode.newFabric) {
          _updateRollsFromCount();
        }
      }
    } catch (_) {
      // Ignore inventory loading issues; user can still add new fabric.
    } finally {
      if (mounted) setState(() {});
    }
  }

  void _refreshCatalogNumberSeed() {
    final current = _catalogNumberController.text.trim();
    final existingCatalogs = _availableInventory
        .map((item) => item.catalogNumber.trim())
        .where((catalog) => catalog.isNotEmpty && catalog.startsWith(_catalogNumberPrefix))
        .toList();

    if (current.isEmpty || current == _catalogNumberPrefix) {
      _catalogNumberController.text = _nextCatalogNumber();
      return;
    }

    final currentNumber = int.tryParse(current.replaceFirst(_catalogNumberPrefix, ''));
    final maxExisting = existingCatalogs
        .map((catalog) => int.tryParse(catalog.replaceFirst(_catalogNumberPrefix, '')))
        .whereType<int>()
        .fold<int>(0, (max, value) => value > max ? value : max);

    if (currentNumber == null || currentNumber <= maxExisting) {
      _catalogNumberController.text = _nextCatalogNumber();
    }
  }

  void _applySelectedFabric() {
    final item = _selectedExistingFabric;
    if (item == null) return;

    setState(() {
      _fabricTypeController.text = item.name;
      _catalogNumberController.text = item.catalogNumber;
      _fabricWidthController.text = item.width > 0 ? item.width.toStringAsFixed(0) : '58';
      _yardPriceController.text = item.unitPrice > 0 ? FabricCodeUtils.formatYardPriceDisplay(item.unitPrice) : '';
      _inchPriceController.text = item.unitPrice > 0 ? _FabricBatchUtils.inchPriceFromYardPrice(item.unitPrice).toStringAsFixed(3) : '0.000';
      if (_rolls.isNotEmpty) {
        for (final roll in _rolls) {
          roll.fabricCodeController.text = item.code;
          roll.fabricTypeController.text = item.name;
          roll.catalogNumberController.text = item.catalogNumber;
          roll.fabricWidthController.text = item.width > 0 ? item.width.toStringAsFixed(0) : '58';
          roll.yardPriceController.text = item.unitPrice > 0 ? FabricCodeUtils.formatYardPriceDisplay(item.unitPrice) : '';
          roll.quantityYardsController.text = '';
          roll.fabricColorController.text = item.color;
          roll.updateCalculations();
        }
      }
    });
  }

  void _updateRollsFromCount() {
    final count = int.tryParse(_rollCountController.text) ?? 1;
    final safeCount = count <= 0 ? 1 : count;

    setState(() {
      final oldLength = _rolls.length;
      final batchCatalog = _catalogNumberController.text.trim();
      final activeCatalog = batchCatalog.isNotEmpty ? batchCatalog : _nextCatalogNumber();
      if (batchCatalog.isEmpty) {
        _catalogNumberController.text = activeCatalog;
      }
      if (oldLength < safeCount) {
        final currentBatchCodes = _rolls.map((roll) => roll.fabricCodeController.text.trim()).where((code) => code.isNotEmpty).toList();
        final existingCodes = <String>{..._allKnownFabricCodes, ..._availableInventory.map((item) => item.code)};
        final generatedCodes = FabricCodeUtils.nextUniqueFabricCodesForBatch(
          count: safeCount - oldLength,
          existingCodes: existingCodes.toList(),
          currentBatchCodes: currentBatchCodes,
          prefix: _fabricCodePrefix,
        );

        for (var i = 0; i < safeCount - oldLength; i++) {
          final newRoll = _RollEntryItem(
            fabricCode: generatedCodes[i],
            catalogNumber: _catalogNumberController.text.trim(),
            fabricType: _fabricTypeController.text.trim(),
            fabricColor: '',
            fabricWidth: _fabricWidthController.text.trim(),
            quantityYards: '',
            yardPrice: _yardPriceController.text.trim(),
          );
          newRoll.updateCalculations();
          _rolls.add(newRoll);
        }
      } else if (oldLength > safeCount) {
        while (_rolls.length > safeCount) {
          final last = _rolls.removeLast();
          last.dispose();
        }
      }

      if (_mode == _FabricEntryMode.renewExisting && _selectedExistingFabric != null) {
        _catalogNumberController.text = _selectedExistingFabric!.catalogNumber;
      }

      for (var i = 0; i < _rolls.length; i++) {
        final roll = _rolls[i];
        roll.catalogNumberController.text = _catalogNumberController.text.trim();
        if (_mode == _FabricEntryMode.renewExisting && _selectedExistingFabric != null) {
          roll.fabricCodeController.text = _selectedExistingFabric!.code;
          roll.fabricTypeController.text = _selectedExistingFabric!.name;
          roll.fabricWidthController.text = _selectedExistingFabric!.width > 0 ? _selectedExistingFabric!.width.toStringAsFixed(0) : '58';
          roll.yardPriceController.text = _selectedExistingFabric!.unitPrice > 0 ? FabricCodeUtils.formatYardPriceDisplay(_selectedExistingFabric!.unitPrice) : '';
        } else {
          if (roll.fabricCodeController.text.trim().isEmpty) {
            final batchCodes = _rolls.map((entry) => entry.fabricCodeController.text.trim()).where((code) => code.isNotEmpty).toList();
            final nextCode = FabricCodeUtils.nextFabricCode(
              [..._availableInventory.map((item) => item.code), ...batchCodes],
              prefix: _fabricCodePrefix,
            );
            roll.fabricCodeController.text = nextCode;
          }
          roll.fabricTypeController.text = _fabricTypeController.text.trim();
          roll.fabricWidthController.text = _fabricWidthController.text.trim();
          roll.yardPriceController.text = FabricCodeUtils.formatYardPriceDisplay(double.tryParse(_yardPriceController.text.trim().replaceAll(',', '.')) ?? 0);
        }
        roll.updateCalculations();
      }
    });
  }

  String _nextCatalogNumber() => _FabricBatchUtils.nextCatalogNumber(
        _availableInventory.map((item) => item.catalogNumber).toList(),
        prefix: _catalogNumberPrefix,
      );

  void _addRoll() {
    final nextCount = (_rolls.length + 1);
    _rollCountController.text = nextCount.toString();
    _updateRollsFromCount();
  }

  void _removeRoll(int index) {
    if (_rolls.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب أن تحتوي الدفعة على رول واحد على الأقل.')),
      );
      return;
    }

    setState(() {
      final removed = _rolls.removeAt(index);
      removed.dispose();
      _rollCountController.text = _rolls.length.toString();
    });
    _updateRollsFromCount();
  }

  double get _totalYards => _FabricBatchUtils.batchTotalYards(_rolls);

  double get _totalBatchCost => _FabricBatchUtils.batchTotalCost(_rolls);

  String _operationId() {
    final random = Random.secure();
    final hex = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-4${hex.substring(13, 16)}-8${hex.substring(17, 20)}-${hex.substring(20)}';
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _purchaseDateController.text = DateFormat('yyyy/MM/dd').format(picked);
      });
    }
  }

  void _validateUniqueInputs() {
    final seenCodes = <String>{};

    for (final roll in _rolls) {
      final code = roll.fabricCodeController.text.trim();
      if (_mode == _FabricEntryMode.newFabric && code.isNotEmpty && !seenCodes.add(code)) {
        throw StateError('كود القماش مكرر داخل نفس الدفعة: $code');
      }
    }

    final batchCatalog = _catalogNumberController.text.trim();
    if (_mode == _FabricEntryMode.newFabric && batchCatalog.isNotEmpty) {
      final existingCatalogs = _availableInventory.map((item) => item.catalogNumber.trim()).toSet();
      if (existingCatalogs.contains(batchCatalog)) {
        throw StateError('رقم الكتالوج موجود بالفعل في المخزون: $batchCatalog');
      }
    }

    if (_mode == _FabricEntryMode.newFabric) {
      final existingCodes = _availableInventory.map((item) => item.code.trim()).toSet();
      for (final roll in _rolls) {
        final code = roll.fabricCodeController.text.trim();
        if (code.isNotEmpty && existingCodes.contains(code)) {
          throw StateError('كود القماش موجود بالفعل في المخزون: $code');
        }
      }
    }
  }

  Future<void> _saveBatch() async {
    if (_isSaving) return;

    if (_selectedSupplierId == null || _selectedSupplierId! <= 0) {
      _showMessage('الرجاء اختيار المورد.');
      return;
    }

    final invoice = _invoiceNumberController.text.trim();
    if (invoice.isEmpty) {
      _showMessage('الرجاء إدخال رقم فاتورة المورد.');
      return;
    }

    if (_rolls.isEmpty) {
      _showMessage('الرجاء إضافة رول قماش واحد على الأقل.');
      return;
    }

    try {
      if (_mode != _FabricEntryMode.newFabric) {
        _validateUniqueInputs();
      }
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', '').replaceFirst('StateError: ', ''));
      return;
    }

    for (var i = 0; i < _rolls.length; i++) {
      final roll = _rolls[i];
      final code = roll.fabricCodeController.text.trim();
      final type = roll.fabricTypeController.text.trim();
      final width = double.tryParse(roll.fabricWidthController.text.trim().replaceAll(',', '.')) ?? 0;
      final yards = double.tryParse(roll.quantityYardsController.text.trim().replaceAll(',', '.')) ?? 0;
      final price = double.tryParse(roll.yardPriceController.text.trim().replaceAll(',', '.')) ?? 0;
      final color = roll.fabricColorController.text.trim();

      if (_mode != _FabricEntryMode.newFabric && code.isEmpty) {
        _showMessage('الرجاء إدخال كود القماش للرول رقم ${i + 1}.');
        return;
      }
      if (type.isEmpty) {
        _showMessage('الرجاء إدخال نوع القماش للرول رقم ${i + 1}.');
        return;
      }
      if (width <= 0) {
        _showMessage('عرض القماش يجب أن يكون أكبر من الصفر للرول رقم ${i + 1}.');
        return;
      }
      if (yards <= 0) {
        _showMessage('عدد الياردات يجب أن يكون أكبر من الصفر للرول رقم ${i + 1}.');
        return;
      }
      if (price <= 0) {
        _showMessage('سعر الياردة يجب أن يكون أكبر من الصفر للرول رقم ${i + 1}.');
        return;
      }
      if (color.isEmpty) {
        _showMessage('الرجاء إدخال لون القماش للرول رقم ${i + 1}.');
        return;
      }
    }

    setState(() => _isSaving = true);

    final pendingReceipt = widget.pendingReceipt;
    final isPendingStorage = pendingReceipt != null && pendingReceipt.itemType == 'Fabric';
    if (isPendingStorage) {
      final activePendingReceipt = pendingReceipt;
      final validationMessage = validateRollQuantities(
        expectedTotal: activePendingReceipt.remainingQuantity,
        rolls: _rolls.cast<Object>().toList(),
      );
      if (validationMessage != null) {
        if (mounted) setState(() => _isSaving = false);
        _showMessage(validationMessage);
        return;
      }
    }

    final batchPlaceholderCatalog = 'LOCAL-CATALOG-${DateTime.now().microsecondsSinceEpoch % 1000000}';
    final batchPlaceholderItemCode = 'LOCAL-ITEM-${DateTime.now().microsecondsSinceEpoch % 1000000}';

    final payload = buildFabricReceiptPayload(
      isPendingStorage: isPendingStorage,
      pendingReceipt: pendingReceipt,
      batchCatalogNumber: batchPlaceholderCatalog,
      itemCode: batchPlaceholderItemCode,
      fabricTypeCode: (_rolls.firstOrNull?.fabricTypeController.text.trim() ?? _fabricTypeController.text.trim()).isNotEmpty
          ? (_rolls.firstOrNull?.fabricTypeController.text.trim() ?? _fabricTypeController.text.trim())
          : _selectedExistingFabric?.name ?? '',
      fabricWidth: (double.tryParse((_rolls.firstOrNull?.fabricWidthController.text.trim() ?? '').replaceAll(',', '.')) ?? 58.0),
      colorValue: _rolls.firstOrNull?.fabricColorController.text.trim() ?? '',
      unitId: 1,
      sourceOperationId: _operationId(),
      rolls: _rolls.asMap().entries.map((entry) {
        final index = entry.key;
        final roll = entry.value;
        final placeholderCode = _mode == _FabricEntryMode.renewExisting && _selectedExistingFabric != null
            ? _selectedExistingFabric!.code
            : 'LOCAL-ROLL-${DateTime.now().microsecondsSinceEpoch + index}';
        return {
          'fabricCode': placeholderCode,
          'rollCode': placeholderCode,
          'colorValue': roll.fabricColorController.text.trim(),
          'quantity': double.tryParse(roll.quantityYardsController.text.trim().replaceAll(',', '.')) ?? 0,
        };
      }).toList(),
      extraFields: isPendingStorage
          ? null
          : {
              'supplierId': _selectedSupplierId,
              'invoiceNumber': invoice,
              'purchaseDate': _selectedDate.toIso8601String(),
              'notes': _notesController.text.trim(),
            },
    );

    final endpoint = isPendingStorage ? '$_baseUrl/inventory/foundation/fabric-receipts' : '$_baseUrl/inventory/fabric-batches';

    try {
      final response = await http.post(
        Uri.parse(endpoint),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (!mounted) return;
        if (isPendingStorage) {
          String? firstItemCode;
          if (_mode == _FabricEntryMode.newFabric) {
            try {
              final result = jsonDecode(response.body);
              if (result is Map<String, dynamic> && result['itemCode'] is String) {
                final itemCode = (result['itemCode'] as String).trim();
                if (itemCode.isNotEmpty) firstItemCode = itemCode;
              }
            } on FormatException {
              firstItemCode = null;
            }
          }
          final printLabels = await showDialog<bool>(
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
              title: const Text('تم تخزين الرولات بنجاح'),
                content: Text(firstItemCode == null
                  ? 'تم تخزين الرولات بنجاح وأصبحت ملصقاتها جاهزة للطباعة.'
                  : 'تم تخزين الرولات بنجاح وأصبحت ملصقاتها جاهزة للطباعة.\nكود الرول الأول: $firstItemCode'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('لاحقًا'),
                ),
                FilledButton.icon(
                  autofocus: true,
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('طباعة الملصقات'),
                ),
              ],
            ),
            ),
          );
          if (!mounted) return;
          if (printLabels == true) {
            await AppNavigation.push(
              context,
              (_) => PrintingScreen(auth: AuthState.instance),
            );
          }
          if (mounted) Navigator.of(context).pop(true);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Theme.of(context).colorScheme.primary,
              content: Text('تم استلام دفعة الأقمشة بنجاح وإضافتها للمخزون (${_rolls.length} رولات).'),
            ),
          );
          Navigator.of(context).pop(true);
        }
      } else {
        debugPrint('Bulk fabric receipt save failed. Status=${response.statusCode}; Body=${response.body}');
        _showMessage(_friendlyInventorySaveError(response));
      }
    } catch (e) {
      debugPrint('Bulk fabric receipt save exception: $e');
      _showMessage('حدث خطأ أثناء الاتصال بالخادم. يرجى إعادة المحاولة.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final money = NumberFormat('#,##0.00');
    final quantity = NumberFormat('#,##0.##');

    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة الأقمشة - إضافة دفعة قماش'),
        actions: [
          IconButton(
            tooltip: 'إضافة رول جديد',
            onPressed: _addRoll,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildModeSwitcher(theme),
              const SizedBox(height: 12),
              if (_mode == _FabricEntryMode.renewExisting) _buildRenewSection(theme) else _buildNewFabricSection(theme),
              const SizedBox(height: 12),
              _buildSummaryHeader(theme, money, quantity),
              const SizedBox(height: 12),
              _buildBatchHeaderCard(theme),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(Icons.texture_outlined, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'جدول إدخال رولات الأقمشة',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    onPressed: _addRoll,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('إضافة رول جديد'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < _rolls.length; i++) ...[
                _buildRollCard(theme, i),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 14),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _isSaving ? null : _saveBatch,
                  icon: _isSaving
                      ? SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: theme.colorScheme.onPrimary),
                        )
                      : const Icon(Icons.inventory_2_outlined),
                  label: Text(_isSaving ? 'جارٍ حفظ واستلام الدفعة...' : 'حفظ دفعة القماش',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeSwitcher(ThemeData theme) {
    return SegmentedButton<_FabricEntryMode>(
      segments: const [
        ButtonSegment<_FabricEntryMode>(value: _FabricEntryMode.renewExisting, label: Text('تجديد قماش موجود')),
        ButtonSegment<_FabricEntryMode>(value: _FabricEntryMode.newFabric, label: Text('إضافة قماش جديد')),
      ],
      selected: {_mode},
      onSelectionChanged: (selection) {
        setState(() {
          _mode = selection.first;
          if (_mode == _FabricEntryMode.renewExisting && _selectedExistingFabric != null) {
            _applySelectedFabric();
          } else {
            _catalogNumberController.text = _nextCatalogNumber();
            _fabricTypeController.clear();
            _fabricWidthController.clear();
            _yardPriceController.clear();
            _inchPriceController.clear();
            _rollCountController.clear();
            _updateRollsFromCount();
          }
        });
      },
    );
  }

  Widget _buildRenewSection(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('تجديد قماش موجود', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            DropdownButtonFormField<_InventoryFabricItem>(
              initialValue: _selectedExistingFabric,
              isExpanded: true,
              decoration: _inputDecoration(theme, 'اختر القماش الحالي *'),
              items: _availableInventory.map((item) {
                return DropdownMenuItem<_InventoryFabricItem>(
                  value: item,
                  child: Text('${item.code} • ${item.name} • ${item.color}', overflow: TextOverflow.ellipsis),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedExistingFabric = value;
                  _applySelectedFabric();
                });
              },
            ),
            const SizedBox(height: 12),
            if (_selectedExistingFabric != null)
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  _miniInfo(theme, 'الكود', _selectedExistingFabric!.code),
                  _miniInfo(theme, 'اللون', _selectedExistingFabric!.color.isEmpty ? 'غير محدد' : _selectedExistingFabric!.color),
                  _miniInfo(theme, 'المتاح', '${_selectedExistingFabric!.availableQuantity} ياردة'),
                  _miniInfo(theme, 'المستهلك', '${_selectedExistingFabric!.consumedQuantity} ياردة'),
                  _miniInfo(theme, 'السعر', '${_selectedExistingFabric!.unitPrice} ريال/ياردة'),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNewFabricSection(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('إضافة قماش جديد', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 220,
                  child: TextFormField(
                    controller: _fabricTypeController,
                    textInputAction: TextInputAction.next,
                    onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                    decoration: _inputDecoration(theme, 'نوع القماش *'),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextFormField(
                    initialValue: 'يُحدد عند الحفظ',
                    readOnly: true,
                    decoration: _inputDecoration(theme, 'رقم الكتالوج التلقائي'),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextFormField(
                    controller: _fabricWidthController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.next,
                    onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                    decoration: _inputDecoration(theme, 'عرض القماش (بوصة) *'),
                    onChanged: (_) => _updateRollsFromCount(),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextFormField(
                    controller: _yardPriceController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.next,
                    onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                    decoration: _inputDecoration(theme, 'سعر الياردة (ريال) *'),
                    onChanged: (_) {
                      final value = double.tryParse(_yardPriceController.text.trim().replaceAll(',', '.')) ?? 0;
                      _inchPriceController.text = value > 0 ? _FabricBatchUtils.inchPriceFromYardPrice(value).toStringAsFixed(3) : '0.000';
                      _updateRollsFromCount();
                    },
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextFormField(
                    controller: _inchPriceController,
                    readOnly: true,
                    decoration: _inputDecoration(theme, 'سعر البوصة (تلقائي)'),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextFormField(
                    controller: _rollCountController,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                    decoration: _inputDecoration(theme, 'عدد الرولات *'),
                    onChanged: (_) => _updateRollsFromCount(),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniInfo(ThemeData theme, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildSummaryHeader(ThemeData theme, NumberFormat money, NumberFormat quantity) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth < 600 ? constraints.maxWidth : (constraints.maxWidth - 20) / 3;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          _statBox(
            width: width,
            icon: Icons.numbers_outlined,
            title: 'إجمالي الرولات',
            value: '${_rolls.length} رول',
            theme: theme,
          ),
          _statBox(
            width: width,
            icon: Icons.straighten_outlined,
            title: 'إجمالي الياردات',
            value: '${quantity.format(_totalYards)} ياردة',
            theme: theme,
          ),
          _statBox(
            width: width,
            icon: Icons.payments_outlined,
            title: 'إجمالي قيمة الدفعة',
            value: '${money.format(_totalBatchCost)} ريال',
            theme: theme,
            emphasized: true,
          ),
        ],
      );
    });
  }

  Widget _statBox({
    required double width,
    required IconData icon,
    required String title,
    required String value,
    required ThemeData theme,
    bool emphasized = false,
  }) {
    return SizedBox(
      width: width,
      height: 76,
      child: Card(
        elevation: 0,
        color: emphasized ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: emphasized ? theme.colorScheme.primary : theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: emphasized ? theme.colorScheme.primary : theme.colorScheme.secondaryContainer,
                foregroundColor: emphasized ? theme.colorScheme.onPrimary : theme.colorScheme.onSecondaryContainer,
                child: Icon(icon, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontSize: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: emphasized ? theme.colorScheme.onPrimaryContainer : theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBatchHeaderCard(ThemeData theme) {
    final palette = widget.palette;
    return Card(
      elevation: 0,
      color: palette.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt_long_outlined, size: 20),
                const SizedBox(width: 8),
                Text(
                  'بيانات رأس الدفعة',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: LayoutBuilder(builder: (context, constraints) {
                final itemWidth = ((constraints.maxWidth - 36) / 4).clamp(180.0, double.infinity);
                return Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: itemWidth,
                      child: _loadingSuppliers
                          ? const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()))
                          : DropdownButtonFormField<int>(
                              initialValue: _selectedSupplierId,
                              isExpanded: true,
                              decoration: _inputDecoration(theme, 'المورد *'),
                              dropdownColor: theme.colorScheme.surfaceContainerHighest,
                              items: _suppliers.map((s) {
                                return DropdownMenuItem<int>(
                                  value: s.id,
                                  child: Text('${s.name} (${s.code.isNotEmpty ? s.code : s.id})', maxLines: 1, overflow: TextOverflow.ellipsis),
                                );
                              }).toList(),
                              onChanged: (val) => setState(() => _selectedSupplierId = val),
                            ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: TextFormField(
                        controller: _invoiceNumberController,
                        textInputAction: TextInputAction.next,
                        onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                        decoration: _inputDecoration(theme, 'رقم فاتورة المورد *'),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: TextFormField(
                        controller: _purchaseDateController,
                        readOnly: true,
                        canRequestFocus: false,
                        onTap: _pickDate,
                        decoration: _inputDecoration(theme, 'تاريخ الشراء').copyWith(
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.calendar_today_outlined, size: 18),
                            onPressed: _pickDate,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: itemWidth,
                      child: TextFormField(
                        controller: _notesController,
                        textInputAction: TextInputAction.next,
                        onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                        decoration: _inputDecoration(theme, 'ملاحظات عامة'),
                      ),
                    ),
                  ],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRollCard(ThemeData theme, int index) {
    final roll = _rolls[index];
    final palette = widget.palette;
    return Card(
      elevation: 0,
      color: palette.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Text('${index + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.colorScheme.onPrimaryContainer)),
                ),
                const SizedBox(width: 8),
                Text('رول رقم ${index + 1}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                const Spacer(),
                if (_rolls.length > 1)
                  IconButton(
                    tooltip: 'حذف الرول',
                    visualDensity: VisualDensity.compact,
                    color: theme.colorScheme.error,
                    onPressed: () => _removeRoll(index),
                    icon: const Icon(Icons.delete_outline, size: 18),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const spacing = 8.0;
                  final rowWidth = ((constraints.maxWidth - (spacing * 4)) / 5).clamp(120.0, double.infinity);
                  final rowTwoWidth = ((constraints.maxWidth - (spacing * 3)) / 4).clamp(120.0, double.infinity);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          SizedBox(
                            width: rowWidth,
                            child: Autocomplete<String>(
                              initialValue: TextEditingValue(text: roll.fabricColorController.text),
                              optionsBuilder: (textVal) {
                                if (textVal.text.isEmpty) return _commonColors;
                                return _commonColors.where((c) => c.contains(textVal.text));
                              },
                              onSelected: (val) {
                                roll.fabricColorController.text = val;
                                setState(() {});
                              },
                              fieldViewBuilder: (context, textController, focusNode, onFieldSubmitted) {
                                return TextFormField(
                                  controller: textController,
                                  focusNode: focusNode,
                                  textInputAction: TextInputAction.next,
                                  onChanged: (val) => roll.fabricColorController.text = val,
                                  onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                                  decoration: _inputDecoration(theme, 'لون القماش *'),
                                );
                              },
                            ),
                          ),
                          SizedBox(
                            width: rowWidth,
                            child: TextFormField(
                              key: ValueKey('fabric-code-$index-${_mode.name}'),
                              controller: _mode == _FabricEntryMode.newFabric ? null : roll.fabricCodeController,
                              initialValue: _mode == _FabricEntryMode.newFabric ? 'يُحدد عند الحفظ' : null,
                              readOnly: true,
                              canRequestFocus: false,
                              decoration: _inputDecoration(theme, 'كود القماش').copyWith(
                                fillColor: theme.colorScheme.surfaceContainerLow,
                              ),
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                            ),
                          ),
                          SizedBox(
                            width: rowWidth,
                            child: TextFormField(
                              key: ValueKey('fabric-catalog-$index-${_mode.name}'),
                              controller: _mode == _FabricEntryMode.newFabric ? null : roll.catalogNumberController,
                              initialValue: _mode == _FabricEntryMode.newFabric ? 'يُحدد عند الحفظ' : null,
                              readOnly: true,
                              canRequestFocus: false,
                              decoration: _inputDecoration(theme, 'رقم الكتالوج').copyWith(
                                fillColor: theme.colorScheme.surfaceContainerLow,
                              ),
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                            ),
                          ),
                          SizedBox(
                            width: rowWidth,
                            child: TextFormField(
                              controller: roll.fabricTypeController,
                              readOnly: true,
                              canRequestFocus: false,
                              decoration: _inputDecoration(theme, 'نوع القماش').copyWith(
                                fillColor: theme.colorScheme.surfaceContainerLow,
                              ),
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                            ),
                          ),
                          SizedBox(
                            width: rowWidth,
                            child: TextFormField(
                              controller: roll.fabricWidthController,
                              readOnly: true,
                              canRequestFocus: false,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _inputDecoration(theme, 'عرض القماش (بوصة)').copyWith(
                                fillColor: theme.colorScheme.surfaceContainerLow,
                              ),
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          SizedBox(
                            width: rowTwoWidth,
                            child: TextFormField(
                              controller: roll.quantityYardsController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              textInputAction: TextInputAction.next,
                              onChanged: (_) {
                                setState(() => roll.updateCalculations());
                              },
                              onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
                              decoration: _inputDecoration(theme, 'كمية القماش (ياردة) *'),
                            ),
                          ),
                          SizedBox(
                            width: rowTwoWidth,
                            child: TextFormField(
                              controller: roll.yardPriceController,
                              readOnly: true,
                              canRequestFocus: false,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: _inputDecoration(theme, 'سعر الياردة (ريال)').copyWith(
                                fillColor: theme.colorScheme.surfaceContainerLow,
                              ),
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                            ),
                          ),
                          SizedBox(
                            width: rowTwoWidth,
                            child: TextFormField(
                              controller: roll.inchPriceController,
                              readOnly: true,
                              canRequestFocus: false,
                              decoration: _inputDecoration(theme, 'سعر البوصة').copyWith(
                                fillColor: theme.colorScheme.surfaceContainerLow,
                              ),
                              style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.bold),
                            ),
                          ),
                          SizedBox(
                            width: rowTwoWidth,
                            child: TextFormField(
                              controller: roll.totalRollCostController,
                              readOnly: true,
                              canRequestFocus: false,
                              decoration: _inputDecoration(theme, 'إجمالي الرول').copyWith(
                                fillColor: theme.colorScheme.surfaceContainerLow,
                              ),
                              style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(ThemeData theme, String label) {
    final palette = widget.palette;
    return InputDecoration(
      labelText: label,
      labelStyle: theme.textTheme.bodyLarge?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: palette.textSoft,
      ),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: palette.surfaceSoft,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: palette.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: palette.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: palette.primary, width: 1.4)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    );
  }
}
