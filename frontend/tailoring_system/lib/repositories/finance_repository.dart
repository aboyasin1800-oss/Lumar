import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../core/authenticated_api_client.dart';
import '../models/finance_models.dart';
import '../services/auth_state.dart';

class FinanceRepository {
  FinanceRepository({http.Client? client, AuthState? auth})
      : _client = client ?? http.Client(),
        _auth = auth ?? AuthState.instance;
  static const _baseUrl = String.fromEnvironment('LUMAR_API_URL',
      defaultValue: 'http://127.0.0.1:5093');
  final http.Client _client;
  final AuthState _auth;

  Future<List<T>> _list<T>(String path, T Function(JsonMap) fromJson) async {
    final response = await _client.get(Uri.parse('$_baseUrl$path'));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FinanceApiException(response.statusCode);
    }

    final decoded = jsonDecode(response.body);
    final items = switch (decoded) {
      List list => list,
      Map map => map['data'] ??
          map['items'] ??
          map['value'] ??
          map['result'] ??
          const [],
      _ => throw const FormatException('Financial response is not a list.'),
    };

    if (items is! List) {
      throw const FormatException('Financial response is not a list.');
    }

    return items.cast<JsonMap>().map(fromJson).toList();
  }

  Future<JsonMap> _object(String path) async {
    final response = await _client.get(Uri.parse('$_baseUrl$path'));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FinanceApiException(response.statusCode);
    }
    return jsonDecode(response.body) as JsonMap;
  }

  Future<List<FinancialTransaction>> getTransactions() =>
      _list('/finance/transactions', FinancialTransaction.fromJson);
  Future<List<JournalEntry>> getJournalEntries() =>
      _list('/finance/journal-entries', JournalEntry.fromJson);
  Future<JournalEntry> getJournalEntry(int id) async =>
      JournalEntry.fromJson(await _object('/finance/journal-entries/$id'));
  Future<List<JournalEntryLine>> getJournalEntryLines(int id) =>
      _list('/finance/journal-entries/$id/lines', JournalEntryLine.fromJson);
  Future<LedgerAccount> getLedgerAccount(int id) async =>
      LedgerAccount.fromJson(await _object('/finance/ledger-accounts/$id'));
  Future<List<LedgerAccount>> getLedgerAccounts() =>
      _list('/finance/ledger-accounts', LedgerAccount.fromJson);
  Future<List<JournalEntryLine>> getLedgerAccountLines(int id) =>
      _list('/finance/ledger-accounts/$id/lines', JournalEntryLine.fromJson);
  Future<List<CashAccount>> getCashAccounts() =>
      _list('/finance/cash-accounts', CashAccount.fromJson);

  Future<int?> getGeneralCashAccountId() async {
    try {
      final response = await _client.get(
        Uri.parse('$_baseUrl/settings/general-cash-account'),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        return null;
      }
      final value = decoded['cashAccountId'];
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value);
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<CashAccount?> resolveGeneralCashAccount({
    bool requireReceiptEnabled = true,
    bool requireDisbursementEnabled = false,
  }) async {
    final generalCashAccountId = await getGeneralCashAccountId();
    if (generalCashAccountId == null || generalCashAccountId <= 0) {
      return null;
    }

    final accounts = await getCashAccounts();
    for (final account in accounts) {
      final matchesId = account.id == generalCashAccountId;
      final isActive = account.isActive;
      final isReceiptEligible =
          !requireReceiptEnabled || account.isReceiptEnabled;
      final isDisbursementEligible =
          !requireDisbursementEnabled || account.isDisbursementEnabled;
      final isYER = (account.currencyCode ?? '').trim().toUpperCase() == 'YER';
      if (matchesId &&
          isActive &&
          isReceiptEligible &&
          isDisbursementEligible &&
          isYER) {
        return account;
      }
    }

    return null;
  }

  Future<List<CashMovement>> getCashMovements() =>
      _list('/finance/cash-movements', CashMovement.fromJson);
  Future<List<EnterpriseExpenseSummary>> getEnterpriseExpenses(
      {int? year, int? month}) async {
    final query = <String>[];
    if (year != null) query.add('year=$year');
    if (month != null) query.add('month=$month');
    final suffix = query.isEmpty ? '' : '?${query.join('&')}';
    return _list('/finance/enterprise-expenses$suffix',
        EnterpriseExpenseSummary.fromJson);
  }

  Future<JsonMap> createEnterpriseExpenses(
      {required int cashAccountId,
      required List<EnterpriseExpenseLine> lines}) async {
    return AuthenticatedApiClient(auth: _auth, client: _client)
        .postObject('/finance/enterprise-expenses', {
      'cashAccountId': cashAccountId,
      'batchOperationId': const Uuid().v4(),
      'lines': lines.map((line) => line.toJson()).toList(growable: false),
    });
  }

  Future<void> editEnterpriseExpense({
    required int id,
    required double amount,
    required DateTime expenseDate,
    required String details,
    String? notes,
  }) async {
    await AuthenticatedApiClient(auth: _auth, client: _client)
        .putObject('/finance/enterprise-expenses/$id', {
      'enterpriseExpenseId': id,
      'amount': amount,
      'expenseDate': expenseDate.toIso8601String().substring(0, 10),
      'details': details,
      'notes': notes,
    });
  }

  Future<void> reverseEnterpriseExpense({
    required int id,
    required String sourceOperationId,
    required String reason,
  }) async {
    await AuthenticatedApiClient(auth: _auth, client: _client)
        .postEmpty('/finance/enterprise-expenses/$id/reverse', {
      'sourceOperationId': sourceOperationId,
      'reason': reason,
    });
  }

  Future<List<FixedAsset>> getFixedAssets() =>
      _list('/finance/fixed-assets', FixedAsset.fromJson);

  Future<CashCapitalFundingResult> fundCashCapital({
    required int cashAccountId,
    required double amount,
    required DateTime fundingDate,
    required String referenceNumber,
    String? notes,
    required String sourceOperationId,
  }) async {
    final result = await AuthenticatedApiClient(auth: _auth, client: _client)
        .postProtectedObject('/finance/cash-capital-funding', {
      'cashAccountId': cashAccountId,
      'amount': amount,
      'fundingDate': fundingDate.toIso8601String().substring(0, 10),
      'referenceNumber': referenceNumber,
      'notes': notes,
      'sourceOperationId': sourceOperationId,
    });
    return CashCapitalFundingResult.fromJson(result);
  }

  Future<JsonMap> reverseCashCapitalFunding({
    required int capitalFundingTransactionId,
    required String sourceOperationId,
    required String reason,
  }) =>
      AuthenticatedApiClient(auth: _auth, client: _client)
          .postProtectedObject('/finance/cash-capital-funding/reverse', {
        'capitalFundingTransactionId': capitalFundingTransactionId,
        'sourceOperationId': sourceOperationId,
        'reason': reason,
      });

  Future<List<CustomerLedgerEntry>> getCustomerLedger(int customerId) => _list(
      '/finance/customers/$customerId/ledger', CustomerLedgerEntry.fromJson);
  Future<List<SupplierLedgerEntry>> getSupplierLedger(int supplierId) => _list(
      '/finance/suppliers/$supplierId/ledger', SupplierLedgerEntry.fromJson);
  Future<List<SupplierLedgerEntry>> getSupplierLedgerBySupplierId(
          int supplierId) =>
      _list('/suppliers/$supplierId/ledger', SupplierLedgerEntry.fromJson);
  Future<List<SupplierPayment>> getSupplierPayments() =>
      _list('/finance/supplier-payments', SupplierPayment.fromJson);
  Future<List<SupplierPayment>> getSupplierPaymentsBySupplierId(
          int supplierId) =>
      _list('/suppliers/$supplierId/payments', SupplierPayment.fromJson);
  Future<List<SupplierInvoice>> getSupplierInvoices() =>
      _list('/finance/supplier-invoices', SupplierInvoice.fromJson);
  Future<List<SupplierInvoice>> getSupplierInvoicesBySupplierId(
          int supplierId) =>
      _list('/suppliers/$supplierId/invoices', SupplierInvoice.fromJson);
  Future<FinancialReconciliation> getReconciliation() async =>
      FinancialReconciliation.fromJson(
          await _object('/finance/reconciliation'));
  Future<FinancialStatements> getFinancialStatements() async =>
      FinancialStatements.fromJson(await _object('/finance/statements'));
  Future<FinancialDashboard> getDashboard() async =>
      FinancialDashboard.fromJson(await _object('/finance/dashboard'));
  Future<CashReconciliation> getCashReconciliation() async =>
      CashReconciliation.fromJson(
          await _object('/finance/cash-reconciliation'));
}

class FinanceApiException implements Exception {
  const FinanceApiException(this.statusCode);
  final int statusCode;
}
