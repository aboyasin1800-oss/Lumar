typedef JsonMap = Map<String, dynamic>;

DateTime _date(JsonMap json, String key) => DateTime.parse(json[key] as String);
double _amount(JsonMap json, String key) => (json[key] as num).toDouble();

class EnterpriseExpenseLine {
  const EnterpriseExpenseLine(
      {required this.amount,
      required this.expenseDate,
      required this.details,
      this.notes});
  final double amount;
  final DateTime expenseDate;
  final String details;
  final String? notes;
  JsonMap toJson() => {
        'amount': amount,
        'expenseDate': expenseDate.toIso8601String().substring(0, 10),
        'details': details,
        'notes': notes,
      };
}

class EnterpriseExpenseSummary {
  const EnterpriseExpenseSummary(
      {required this.id,
      required this.cashAccountId,
      required this.cashAccountName,
      required this.amount,
      required this.expenseDate,
      required this.details,
      required this.notes,
      required this.referenceNumber,
      required this.status,
      required this.firstSavedAt,
      required this.createdAt,
      required this.updatedAt,
      required this.sourceOperationId});

  factory EnterpriseExpenseSummary.fromJson(JsonMap json) =>
      EnterpriseExpenseSummary(
        id: (json['enterpriseExpenseId'] as num).toInt(),
        cashAccountId: (json['cashAccountId'] as num).toInt(),
        cashAccountName: json['cashAccountName'] as String,
        amount: _amount(json, 'amount'),
        expenseDate: _date(json, 'expenseDate'),
        details: json['details'] as String,
        notes: json['notes'] as String?,
        referenceNumber: json['referenceNumber'] as String,
        status: json['status'] as String,
        firstSavedAt: _date(json, 'firstSavedAt'),
        createdAt: _date(json, 'createdAt'),
        updatedAt: json['updatedAt'] == null ? null : _date(json, 'updatedAt'),
        sourceOperationId: json['sourceOperationId'] as String,
      );

  final int id;
  final int cashAccountId;
  final String cashAccountName;
  final double amount;
  final DateTime expenseDate;
  final String details;
  final String? notes;
  final String referenceNumber;
  final String status;
  final DateTime firstSavedAt;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String sourceOperationId;
}

class FixedAsset {
  const FixedAsset(
      {required this.id,
      required this.assetName,
      required this.category,
      required this.description,
      required this.originalValue,
      required this.quantity,
      required this.acquisitionDate,
      required this.status,
      required this.referenceNumber,
      required this.supplierId,
      required this.supplierName,
      required this.supplierInvoiceId,
      required this.invoiceNumber,
      required this.supplierInvoiceLineId,
      required this.createdAt});

  factory FixedAsset.fromJson(JsonMap json) => FixedAsset(
        id: (json['fixedAssetId'] as num).toInt(),
        assetName: json['assetName'] as String,
        category: json['category'] as String,
        description: json['description'] as String?,
        originalValue: _amount(json, 'originalValue'),
        quantity: _amount(json, 'quantity'),
        acquisitionDate: _date(json, 'acquisitionDate'),
        status: json['status'] as String,
        referenceNumber: json['referenceNumber'] as String,
        supplierId: (json['supplierId'] as num).toInt(),
        supplierName: json['supplierName'] as String,
        supplierInvoiceId: (json['supplierInvoiceId'] as num).toInt(),
        invoiceNumber: json['invoiceNumber'] as String,
        supplierInvoiceLineId: (json['supplierInvoiceLineId'] as num).toInt(),
        createdAt: _date(json, 'createdAt'),
      );

  final int id;
  final String assetName;
  final String category;
  final String? description;
  final double originalValue;
  final double quantity;
  final DateTime acquisitionDate;
  final String status;
  final String referenceNumber;
  final int supplierId;
  final String supplierName;
  final int supplierInvoiceId;
  final String invoiceNumber;
  final int supplierInvoiceLineId;
  final DateTime createdAt;
}

class FinancialTransaction {
  const FinancialTransaction(
      {required this.id,
      required this.referenceNumber,
      required this.transactionType,
      required this.amount,
      required this.description,
      required this.createdAt});
  factory FinancialTransaction.fromJson(JsonMap json) => FinancialTransaction(
      id: json['financialTransactionId'] as int,
      referenceNumber: json['referenceNumber'] as String,
      transactionType: json['transactionType'] as String,
      amount: _amount(json, 'amount'),
      description: json['description'] as String?,
      createdAt: _date(json, 'createdAt'));
  final int id;
  final String referenceNumber;
  final String transactionType;
  final double amount;
  final String? description;
  final DateTime createdAt;
}

class JournalEntry {
  const JournalEntry(
      {required this.id,
      required this.referenceNumber,
      required this.description,
      required this.entryDate,
      required this.createdAt,
      required this.totalDebit,
      required this.totalCredit,
      required this.lineCount});
  factory JournalEntry.fromJson(JsonMap json) => JournalEntry(
      id: json['journalEntryId'] as int,
      referenceNumber: json['referenceNumber'] as String,
      description: json['description'] as String?,
      entryDate: _date(json, 'entryDate'),
      createdAt: _date(json, 'createdAt'),
      totalDebit: _amount(json, 'totalDebit'),
      totalCredit: _amount(json, 'totalCredit'),
      lineCount: json['lineCount'] as int);
  final int id;
  final String referenceNumber;
  final String? description;
  final DateTime entryDate;
  final DateTime createdAt;
  final double totalDebit;
  final double totalCredit;
  final int lineCount;
}

class JournalEntryLine {
  const JournalEntryLine(
      {required this.id,
      required this.journalEntryId,
      required this.ledgerAccountId,
      required this.debitAmount,
      required this.creditAmount,
      required this.description});
  factory JournalEntryLine.fromJson(JsonMap json) => JournalEntryLine(
      id: json['journalEntryLineId'] as int,
      journalEntryId: json['journalEntryId'] as int,
      ledgerAccountId: json['ledgerAccountId'] as int,
      debitAmount: _amount(json, 'debitAmount'),
      creditAmount: _amount(json, 'creditAmount'),
      description: json['description'] as String?);
  final int id;
  final int journalEntryId;
  final int ledgerAccountId;
  final double debitAmount;
  final double creditAmount;
  final String? description;
}

class LedgerAccount {
  const LedgerAccount(
      {required this.id,
      required this.accountCode,
      required this.accountName,
      required this.accountType,
      required this.isActive,
      required this.createdAt,
      required this.updatedAt});
  factory LedgerAccount.fromJson(JsonMap json) => LedgerAccount(
      id: json['ledgerAccountId'] as int,
      accountCode: json['accountCode'] as String,
      accountName: json['accountName'] as String,
      accountType: json['accountType'] as String,
      isActive: json['isActive'] as bool,
      createdAt: _date(json, 'createdAt'),
      updatedAt: json['updatedAt'] == null ? null : _date(json, 'updatedAt'));
  final int id;
  final String accountCode;
  final String accountName;
  final String accountType;
  final bool isActive;
  final DateTime createdAt;
  final DateTime? updatedAt;
}

bool _boolSetting(JsonMap json, String key, {required bool fallback}) {
  final value = json[key];
  if (value is bool) return value;
  return fallback;
}

class CashAccount {
  const CashAccount(
      {required this.id,
      required this.accountName,
      required this.derivedBalance,
      required this.historicalSnapshotBalance,
      required this.isActive,
      this.isReceiptEnabled = true,
      this.isDisbursementEnabled = true,
      required this.currencyCode,
      required this.createdAt});
  factory CashAccount.fromJson(JsonMap json) => CashAccount(
        id: json['cashAccountId'] as int,
        accountName: json['accountName'] as String,
        derivedBalance: _amount(json, 'derivedBalance'),
        historicalSnapshotBalance: _amount(json, 'historicalSnapshotBalance'),
        isActive: json['isActive'] as bool,
        isReceiptEnabled: _boolSetting(json, 'isReceiptEnabled',
            fallback: _boolSetting(json, 'allowsReceipts', fallback: true)),
        isDisbursementEnabled: _boolSetting(json, 'isDisbursementEnabled',
            fallback:
                _boolSetting(json, 'allowsDisbursements', fallback: true)),
        currencyCode: json['currencyCode'] as String?,
        createdAt: _date(json, 'createdAt'),
      );
  final int id;
  final String accountName;
  final double derivedBalance;
  final double historicalSnapshotBalance;
  final bool isActive;
  final bool isReceiptEnabled;
  final bool isDisbursementEnabled;
  final String? currencyCode;
  final DateTime createdAt;
}

class CashMovement {
  const CashMovement(
      {required this.id,
      required this.cashAccountId,
      required this.cashAccountName,
      required this.cashDirection,
      required this.amount,
      required this.occurredAt,
      required this.createdAt});
  factory CashMovement.fromJson(JsonMap json) => CashMovement(
      id: json['cashMovementId'] as int,
      cashAccountId: json['cashAccountId'] as int,
      cashAccountName: json['cashAccountName'] as String,
      cashDirection: json['cashDirection'] as int,
      amount: _amount(json, 'amount'),
      occurredAt: _date(json, 'occurredAt'),
      createdAt: _date(json, 'createdAt'));
  final int id;
  final int cashAccountId;
  final String cashAccountName;
  final int cashDirection;
  final double amount;
  final DateTime occurredAt;
  final DateTime createdAt;
}

class CashCapitalFundingResult {
  const CashCapitalFundingResult({
    required this.capitalFundingTransactionId,
    required this.accountingEventId,
    required this.cashMovementId,
    required this.cashAccountId,
    required this.amount,
    required this.fundingDate,
    required this.referenceNumber,
    required this.operationalCashBalanceAfter,
    required this.isExisting,
  });

  factory CashCapitalFundingResult.fromJson(JsonMap json) =>
      CashCapitalFundingResult(
        capitalFundingTransactionId:
            (json['capitalFundingTransactionId'] as num).toInt(),
        accountingEventId: (json['accountingEventId'] as num).toInt(),
        cashMovementId: (json['cashMovementId'] as num).toInt(),
        cashAccountId: (json['cashAccountId'] as num).toInt(),
        amount: _amount(json, 'amount'),
        fundingDate: _date(json, 'fundingDate'),
        referenceNumber: json['referenceNumber'] as String,
        operationalCashBalanceAfter:
            _amount(json, 'operationalCashBalanceAfter'),
        isExisting: json['isExisting'] as bool,
      );

  final int capitalFundingTransactionId;
  final int accountingEventId;
  final int cashMovementId;
  final int cashAccountId;
  final double amount;
  final DateTime fundingDate;
  final String referenceNumber;
  final double operationalCashBalanceAfter;
  final bool isExisting;
}

class CustomerLedgerEntry {
  const CustomerLedgerEntry(
      {required this.id,
      required this.customerId,
      required this.referenceNumber,
      required this.debitAmount,
      required this.creditAmount,
      required this.balanceAfterTransaction,
      required this.createdAt});
  factory CustomerLedgerEntry.fromJson(JsonMap json) => CustomerLedgerEntry(
      id: json['customerLedgerEntryId'] as int,
      customerId: json['customerId'] as int,
      referenceNumber: json['referenceNumber'] as String,
      debitAmount: _amount(json, 'debitAmount'),
      creditAmount: _amount(json, 'creditAmount'),
      balanceAfterTransaction: _amount(json, 'balanceAfterTransaction'),
      createdAt: _date(json, 'createdAt'));
  final int id;
  final int customerId;
  final String referenceNumber;
  final double debitAmount;
  final double creditAmount;
  final double balanceAfterTransaction;
  final DateTime createdAt;
}

class SupplierLedgerEntry {
  const SupplierLedgerEntry(
      {required this.id,
      required this.supplierId,
      required this.referenceNumber,
      required this.debitAmount,
      required this.creditAmount,
      required this.balanceAfterTransaction,
      required this.createdAt});
  factory SupplierLedgerEntry.fromJson(JsonMap json) => SupplierLedgerEntry(
      id: json['supplierLedgerEntryId'] as int,
      supplierId: json['supplierId'] as int,
      referenceNumber: json['referenceNumber'] as String,
      debitAmount: _amount(json, 'debitAmount'),
      creditAmount: _amount(json, 'creditAmount'),
      balanceAfterTransaction: _amount(json, 'balanceAfterTransaction'),
      createdAt: _date(json, 'createdAt'));
  final int id;
  final int supplierId;
  final String referenceNumber;
  final double debitAmount;
  final double creditAmount;
  final double balanceAfterTransaction;
  final DateTime createdAt;
}

class SupplierPayment {
  const SupplierPayment(
      {required this.id,
      required this.supplierId,
      required this.paymentNumber,
      required this.paymentDate,
      required this.amount,
      required this.paymentMethod,
      required this.referenceNumber,
      required this.notes,
      required this.createdAt,
      required this.journalEntryId});
  factory SupplierPayment.fromJson(JsonMap json) => SupplierPayment(
      id: json['supplierPaymentId'] as int,
      supplierId: json['supplierId'] as int,
      paymentNumber: json['paymentNumber'] as String,
      paymentDate: _date(json, 'paymentDate'),
      amount: _amount(json, 'amount'),
      paymentMethod: json['paymentMethod'] as String?,
      referenceNumber: json['referenceNumber'] as String?,
      notes: json['notes'] as String?,
      createdAt: _date(json, 'createdAt'),
      journalEntryId: json['journalEntryId'] as int?);
  final int id;
  final int supplierId;
  final String paymentNumber;
  final DateTime paymentDate;
  final double amount;
  final String? paymentMethod;
  final String? referenceNumber;
  final String? notes;
  final DateTime createdAt;
  final int? journalEntryId;
}

class SupplierInvoice {
  const SupplierInvoice(
      {required this.id,
      required this.supplierId,
      required this.purchaseOrderId,
      required this.invoiceNumber,
      required this.invoiceDate,
      required this.dueDate,
      required this.totalAmount,
      required this.amountPaid,
      required this.status,
      required this.notes,
      required this.createdAt});
  factory SupplierInvoice.fromJson(JsonMap json) => SupplierInvoice(
        id: json['supplierInvoiceId'] as int? ?? 0,
        supplierId: json['supplierId'] as int? ?? 0,
        purchaseOrderId: (json['purchaseOrderId'] as num?)?.toInt(),
        invoiceNumber: json['invoiceNumber'] as String? ?? '',
        invoiceDate: _date(json, 'invoiceDate'),
        dueDate: _date(json, 'dueDate'),
        totalAmount: _amount(json, 'totalAmount'),
        amountPaid: _amount(json, 'amountPaid'),
        status: json['status'] as String? ?? '',
        notes: json['notes'] as String?,
        createdAt: _date(json, 'createdAt'),
      );
  final int id;
  final int supplierId;
  final int? purchaseOrderId;
  final String invoiceNumber;
  final DateTime invoiceDate;
  final DateTime dueDate;
  final double totalAmount;
  final double amountPaid;
  final String status;
  final String? notes;
  final DateTime createdAt;
}

class FinancialReconciliation {
  const FinancialReconciliation(
      {required this.financialTransactions,
      required this.journalEntries,
      required this.balancedJournalEntries,
      required this.unbalancedJournalEntries,
      required this.sharedReferences,
      required this.financialReferencesWithoutJournal,
      required this.journalReferencesWithoutTransaction,
      required this.orphanJournalLines});
  factory FinancialReconciliation.fromJson(
          JsonMap json) =>
      FinancialReconciliation(
          financialTransactions: json['financialTransactions'] as int,
          journalEntries: json['journalEntries'] as int,
          balancedJournalEntries: json['balancedJournalEntries'] as int,
          unbalancedJournalEntries: json['unbalancedJournalEntries'] as int,
          sharedReferences: json['sharedReferences'] as int,
          financialReferencesWithoutJournal:
              json['financialReferencesWithoutJournal'] as int,
          journalReferencesWithoutTransaction:
              json['journalReferencesWithoutTransaction'] as int,
          orphanJournalLines: json['orphanJournalLines'] as int);
  final int financialTransactions;
  final int journalEntries;
  final int balancedJournalEntries;
  final int unbalancedJournalEntries;
  final int sharedReferences;
  final int financialReferencesWithoutJournal;
  final int journalReferencesWithoutTransaction;
  final int orphanJournalLines;
}

class FinancialStatements {
  const FinancialStatements(
      {required this.balanceSheet,
      required this.cashFlow,
      required this.profitLoss});

  factory FinancialStatements.fromJson(JsonMap json) => FinancialStatements(
        balanceSheet:
            FinancialBalanceSheet.fromJson(json['balanceSheet'] as JsonMap),
        cashFlow: FinancialCashFlow.fromJson(json['cashFlow'] as JsonMap),
        profitLoss: FinancialProfitLoss.fromJson(json['profitLoss'] as JsonMap),
      );

  final FinancialBalanceSheet balanceSheet;
  final FinancialCashFlow cashFlow;
  final FinancialProfitLoss profitLoss;
}

class FinancialBalanceSheet {
  const FinancialBalanceSheet(
      {required this.assets,
      required this.liabilities,
      required this.accountsReceivable,
      required this.accountsPayable,
      required this.inventoryValue,
      required this.equity,
      required this.openOrdersRemaining});
  factory FinancialBalanceSheet.fromJson(JsonMap json) => FinancialBalanceSheet(
        assets: _amount(json, 'assets'),
        liabilities: _amount(json, 'liabilities'),
        accountsReceivable: _amount(json, 'accountsReceivable'),
        accountsPayable: _amount(json, 'accountsPayable'),
        inventoryValue: _amount(json, 'inventoryValue'),
        equity: _amount(json, 'equity'),
        openOrdersRemaining: _amount(json, 'openOrdersRemaining'),
      );
  final double assets;
  final double liabilities;
  final double accountsReceivable;
  final double accountsPayable;
  final double inventoryValue;
  final double equity;
  final double openOrdersRemaining;
}

class FinancialCashFlow {
  const FinancialCashFlow(
      {required this.customerCollections,
      required this.customerAdvances,
      required this.refunds,
      required this.netCashPosition,
      required this.netCashMovement,
      required this.generalLedgerCashBalance,
      required this.cashDifference,
      required this.isAccountingComplete});
  factory FinancialCashFlow.fromJson(JsonMap json) => FinancialCashFlow(
        customerCollections: _amount(json, 'customerCollections'),
        customerAdvances: _amount(json, 'customerAdvances'),
        refunds: _amount(json, 'refunds'),
        netCashPosition: _amount(json, 'netCashPosition'),
        netCashMovement: _amount(json, 'netCashMovement'),
        generalLedgerCashBalance: _amount(json, 'generalLedgerCashBalance'),
        cashDifference: _amount(json, 'cashDifference'),
        isAccountingComplete: json['isAccountingComplete'] as bool,
      );
  final double customerCollections;
  final double customerAdvances;
  final double refunds;
  final double netCashPosition;
  final double netCashMovement;
  final double generalLedgerCashBalance;
  final double cashDifference;
  final bool isAccountingComplete;
}

class FinancialCostBreakdown {
  const FinancialCostBreakdown(
      {required this.fabric,
      required this.sewing,
      required this.consumables,
      required this.ironingAndPackaging,
      required this.fixedOperating,
      required this.localReadyMade,
      required this.importedReadyMade,
      required this.other});
  factory FinancialCostBreakdown.fromJson(JsonMap json) =>
      FinancialCostBreakdown(
        fabric: _amount(json, 'fabric'),
        sewing: _amount(json, 'sewing'),
        consumables: _amount(json, 'consumables'),
        ironingAndPackaging: _amount(json, 'ironingAndPackaging'),
        fixedOperating: _amount(json, 'fixedOperating'),
        localReadyMade: _amount(json, 'localReadyMade'),
        importedReadyMade: _amount(json, 'importedReadyMade'),
        other: _amount(json, 'other'),
      );
  final double fabric;
  final double sewing;
  final double consumables;
  final double ironingAndPackaging;
  final double fixedOperating;
  final double localReadyMade;
  final double importedReadyMade;
  final double other;
}

class FinancialProfitLoss {
  const FinancialProfitLoss(
      {required this.revenue,
      required this.expenses,
      required this.costOfGoodsSold,
      required this.grossProfit,
      required this.netProfit,
      this.otherExpenses,
      this.costBreakdown,
      this.isCostComplete = false});
  factory FinancialProfitLoss.fromJson(JsonMap json) => FinancialProfitLoss(
        revenue: _amount(json, 'revenue'),
        expenses: _amount(json, 'expenses'),
        costOfGoodsSold: _amount(json, 'costOfGoodsSold'),
        grossProfit: _amount(json, 'grossProfit'),
        netProfit: _amount(json, 'netProfit'),
        otherExpenses: (json['otherExpenses'] as num?)?.toDouble(),
        costBreakdown: json['costBreakdown'] == null
            ? null
            : FinancialCostBreakdown.fromJson(json['costBreakdown'] as JsonMap),
        isCostComplete: json['isCostComplete'] == true,
      );
  final double revenue;
  final double expenses;
  final double costOfGoodsSold;
  final double grossProfit;
  final double netProfit;
  final double? otherExpenses;
  final FinancialCostBreakdown? costBreakdown;
  final bool isCostComplete;
}

class FinanceCustomerMetric {
  const FinanceCustomerMetric(
      {required this.customerId,
      required this.customerCode,
      required this.customerName,
      required this.amount});
  factory FinanceCustomerMetric.fromJson(JsonMap json) => FinanceCustomerMetric(
      customerId: json['customerId'] as int,
      customerCode: json['customerCode'] as String,
      customerName: json['customerName'] as String,
      amount: _amount(json, 'amount'));
  final int customerId;
  final String customerCode;
  final String customerName;
  final double amount;
}

class FinancialActivity {
  const FinancialActivity(
      {required this.id,
      required this.referenceNumber,
      required this.transactionType,
      required this.amount,
      required this.description,
      required this.createdAt});
  factory FinancialActivity.fromJson(JsonMap json) => FinancialActivity(
      id: json['financialTransactionId'] as int,
      referenceNumber: json['referenceNumber'] as String,
      transactionType: json['transactionType'] as String,
      amount: _amount(json, 'amount'),
      description: json['description'] as String?,
      createdAt: _date(json, 'createdAt'));
  final int id;
  final String referenceNumber;
  final String transactionType;
  final double amount;
  final String? description;
  final DateTime createdAt;
}

class FinancialDashboard {
  const FinancialDashboard(
      {required this.revenue,
      required this.collections,
      required this.receivables,
      required this.cashBalance,
      required this.journalEntries,
      required this.financialTransactions,
      required this.financialCustomers,
      required this.dailyRevenue,
      required this.monthlyRevenue,
      required this.topDebtors,
      required this.topCollections,
      required this.recentActivities});
  factory FinancialDashboard.fromJson(JsonMap json) => FinancialDashboard(
      revenue: _amount(json, 'revenue'),
      collections: _amount(json, 'collections'),
      receivables: _amount(json, 'receivables'),
      cashBalance: _amount(json, 'cashBalance'),
      journalEntries: json['journalEntries'] as int,
      financialTransactions: json['financialTransactions'] as int,
      financialCustomers: json['financialCustomers'] as int,
      dailyRevenue: _amount(json, 'dailyRevenue'),
      monthlyRevenue: _amount(json, 'monthlyRevenue'),
      topDebtors: (json['topDebtors'] as List)
          .cast<JsonMap>()
          .map(FinanceCustomerMetric.fromJson)
          .toList(),
      topCollections: (json['topCollections'] as List)
          .cast<JsonMap>()
          .map(FinanceCustomerMetric.fromJson)
          .toList(),
      recentActivities: (json['recentActivities'] as List)
          .cast<JsonMap>()
          .map(FinancialActivity.fromJson)
          .toList());
  final double revenue;
  final double collections;
  final double receivables;
  final double cashBalance;
  final int journalEntries;
  final int financialTransactions;
  final int financialCustomers;
  final double dailyRevenue;
  final double monthlyRevenue;
  final List<FinanceCustomerMetric> topDebtors;
  final List<FinanceCustomerMetric> topCollections;
  final List<FinancialActivity> recentActivities;
}

class CashReconciliation {
  const CashReconciliation(
      {required this.cutoverUtc,
      required this.cashMovementsBalance,
      required this.generalLedgerCashBalance,
      required this.difference,
      required this.isReconciled,
      required this.status});
  factory CashReconciliation.fromJson(JsonMap json) => CashReconciliation(
      cutoverUtc: _date(json, 'cutoverUtc'),
      cashMovementsBalance: _amount(json, 'cashMovementsBalance'),
      generalLedgerCashBalance: _amount(json, 'generalLedgerCashBalance'),
      difference: _amount(json, 'difference'),
      isReconciled: json['isReconciled'] as bool,
      status: json['status'] as String);
  final DateTime cutoverUtc;
  final double cashMovementsBalance;
  final double generalLedgerCashBalance;
  final double difference;
  final bool isReconciled;
  final String status;
}
