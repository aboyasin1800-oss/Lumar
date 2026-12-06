namespace LUMAR_ERP_API_V2.DTOs.Finance;
public sealed record FinancialTransactionDto(int FinancialTransactionId, string ReferenceNumber, string TransactionType, decimal Amount, string? Description, DateTime CreatedAt);
public sealed record JournalEntryDto(int JournalEntryId, string ReferenceNumber, string? Description, DateTime EntryDate, DateTime CreatedAt, decimal TotalDebit, decimal TotalCredit, int LineCount);
public sealed record JournalEntryLineDto(int JournalEntryLineId, int JournalEntryId, int LedgerAccountId, decimal DebitAmount, decimal CreditAmount, string? Description);
public sealed record LedgerAccountDto(int LedgerAccountId, string AccountCode, string AccountName, string AccountType, bool IsActive, DateTime CreatedAt, DateTime? UpdatedAt);
public sealed record CashAccountDto(int CashAccountId, string AccountName, decimal DerivedBalance, decimal HistoricalSnapshotBalance, bool IsActive, bool IsReceiptEnabled, bool IsDisbursementEnabled, string? CurrencyCode, DateTime CreatedAt);
public sealed record CashMovementDto(long CashMovementId, int CashAccountId, string CashAccountName, byte CashDirection, decimal Amount, DateTime OccurredAt, DateTime CreatedAt);
public sealed record CustomerLedgerEntryDto(int CustomerLedgerEntryId, int CustomerId, string ReferenceNumber, decimal DebitAmount, decimal CreditAmount, decimal BalanceAfterTransaction, DateTime CreatedAt);
public sealed record SupplierLedgerEntryDto(int SupplierLedgerEntryId, int SupplierId, string ReferenceNumber, decimal DebitAmount, decimal CreditAmount, decimal BalanceAfterTransaction, DateTime CreatedAt);
public sealed record SupplierPaymentDto(int SupplierPaymentId, int SupplierId, string PaymentNumber, DateTime PaymentDate, decimal Amount, string? PaymentMethod, string? ReferenceNumber, string? Notes, DateTime CreatedAt, int? JournalEntryId);
public sealed record SupplierInvoiceDto(int SupplierInvoiceId, int SupplierId, int PurchaseOrderId, string InvoiceNumber, DateTime InvoiceDate, DateTime DueDate, decimal TotalAmount, decimal AmountPaid, string Status, string? Notes, DateTime CreatedAt);
public sealed record FixedAssetDto(long FixedAssetId, string AssetName, string Category, string? Description, decimal OriginalValue, decimal Quantity, DateTime AcquisitionDate, string Status, string ReferenceNumber, int SupplierId, string SupplierName, int SupplierInvoiceId, string InvoiceNumber, long SupplierInvoiceLineId, DateTime CreatedAt);
public sealed record FinancialReconciliationDto(int FinancialTransactions, int JournalEntries, int BalancedJournalEntries, int UnbalancedJournalEntries, int SharedReferences, int FinancialReferencesWithoutJournal, int JournalReferencesWithoutTransaction, int OrphanJournalLines);
public sealed record FinancialStatementsDto(FinancialBalanceSheetDto BalanceSheet, FinancialCashFlowDto CashFlow, FinancialProfitLossDto ProfitLoss);
public sealed record FinancialBalanceSheetDto(decimal Assets, decimal Liabilities, decimal AccountsReceivable, decimal AccountsPayable, decimal InventoryValue, decimal Equity, decimal OpenOrdersRemaining = 0m);
public sealed record FinancialCashFlowDto(decimal CustomerCollections, decimal CustomerAdvances, decimal Refunds, decimal NetCashPosition, decimal NetCashMovement, decimal GeneralLedgerCashBalance, decimal CashDifference, bool IsAccountingComplete);
public sealed record FinancialCostBreakdownDto(decimal Fabric, decimal Sewing, decimal Consumables, decimal IroningAndPackaging, decimal FixedOperating, decimal LocalReadyMade, decimal ImportedReadyMade, decimal Other)
{
	public decimal Total => Fabric + Sewing + Consumables + IroningAndPackaging + FixedOperating + LocalReadyMade + ImportedReadyMade + Other;
}
public sealed record FinancialProfitLossDto(decimal Revenue, decimal Expenses, decimal CostOfGoodsSold, decimal GrossProfit, decimal NetProfit)
{
	public FinancialCostBreakdownDto CostBreakdown { get; init; } = new(0m, 0m, 0m, 0m, 0m, 0m, 0m, 0m);
	public decimal OtherExpenses { get; init; } = Expenses - CostOfGoodsSold;
	public bool IsCostComplete { get; init; }
}
public sealed record FinanceCustomerMetricDto(int CustomerId, string CustomerCode, string CustomerName, decimal Amount);
public sealed record FinancialActivityDto(int FinancialTransactionId, string ReferenceNumber, string TransactionType, decimal Amount, string? Description, DateTime CreatedAt);
public sealed record FinancialDashboardDto(decimal Revenue, decimal Collections, decimal Receivables, decimal CashBalance, int JournalEntries, int FinancialTransactions, int FinancialCustomers, decimal DailyRevenue, decimal MonthlyRevenue, IReadOnlyList<FinanceCustomerMetricDto> TopDebtors, IReadOnlyList<FinanceCustomerMetricDto> TopCollections, IReadOnlyList<FinancialActivityDto> RecentActivities);
public sealed record CashReconciliationDto(DateTime CutoverUtc, decimal CashMovementsBalance, decimal GeneralLedgerCashBalance, decimal Difference, bool IsReconciled, string Status);

public sealed record CreateCashCapitalFundingRequestDto(int CashAccountId, decimal Amount, DateOnly FundingDate, string ReferenceNumber, string? Notes, Guid SourceOperationId);

public sealed record CashCapitalFundingResultDto(long CapitalFundingTransactionId, long AccountingEventId, long CashMovementId, int CashAccountId, decimal Amount, DateOnly FundingDate, string ReferenceNumber, decimal OperationalCashBalanceAfter, bool IsExisting);

public sealed record ReverseCashCapitalFundingRequestDto(long CapitalFundingTransactionId, Guid SourceOperationId, string Reason);

public sealed record ReverseCashCapitalFundingResultDto(long CapitalFundingTransactionId, long ReversalAccountingEventId, decimal Amount, decimal OperationalCashBalanceAfter, bool IsExisting);

public sealed record EnterpriseExpenseLineDto(decimal Amount, DateOnly ExpenseDate, string Details, string? Notes);
public sealed record CreateEnterpriseExpenseBatchDto(int CashAccountId, Guid BatchOperationId, IReadOnlyList<EnterpriseExpenseLineDto> Lines);
public sealed record EnterpriseExpenseResultDto(long EnterpriseExpenseId, long AccountingEventId, long CashMovementId, int CashAccountId, decimal Amount, DateOnly ExpenseDate, string Details, string? Notes, string ReferenceNumber, Guid SourceOperationId, DateTime FirstSavedAt, bool IsExisting);
public sealed record EnterpriseExpenseBatchResultDto(Guid BatchOperationId, decimal TotalAmount, decimal CashBalanceBefore, decimal CashBalanceAfter, IReadOnlyList<EnterpriseExpenseResultDto> Expenses);
public sealed record EditEnterpriseExpenseDto(long EnterpriseExpenseId, decimal Amount, DateOnly ExpenseDate, string Details, string? Notes);
public sealed record ReverseEnterpriseExpenseDto(Guid SourceOperationId, string Reason);
public sealed record EnterpriseExpenseSummaryDto(long EnterpriseExpenseId, int CashAccountId, string CashAccountName, decimal Amount, DateOnly ExpenseDate, string Details, string? Notes, string ReferenceNumber, string Status, DateTime FirstSavedAt, DateTime CreatedAt, DateTime? UpdatedAt, Guid SourceOperationId);