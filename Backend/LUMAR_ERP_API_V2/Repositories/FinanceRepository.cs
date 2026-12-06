using System.Text.Json; using LUMAR_ERP_API_V2.Data; using LUMAR_ERP_API_V2.DTOs.Finance; using Microsoft.Data.SqlClient;
namespace LUMAR_ERP_API_V2.Repositories;
public sealed class FinanceRepository(ReadOnlySqlConnectionFactory connections) : IFinanceRepository
{
    public Task<IReadOnlyList<EnterpriseExpenseSummaryDto>> GetEnterpriseExpensesAsync(int? year, int? month, CancellationToken ct)
    {
        var sql = """
            SELECT ee.EnterpriseExpenseId,ee.CashAccountId,ca.AccountName,ee.Amount,ee.ExpenseDate,
                   ee.Details,ee.Notes,ee.ReferenceNumber,ee.Status,ee.FirstSavedAt,ee.CreatedAt,ee.UpdatedAt,ee.SourceOperationId
            FROM dbo.EnterpriseExpenses ee
            INNER JOIN dbo.CashAccounts ca ON ca.CashAccountId=ee.CashAccountId
            WHERE (@year IS NULL OR YEAR(ee.ExpenseDate)=@year)
              AND (@month IS NULL OR MONTH(ee.ExpenseDate)=@month)
            ORDER BY ee.ExpenseDate DESC,ee.EnterpriseExpenseId DESC;
            """;
        return QueryAsync(sql, year, month, ct, r => new EnterpriseExpenseSummaryDto(r.GetInt64(0),r.GetInt32(1),r.GetString(2),r.GetDecimal(3),DateOnly.FromDateTime(r.GetDateTime(4)),r.GetString(5),r.NullableString("Notes"),r.GetString(7),r.GetString(8),r.GetDateTime(9),r.GetDateTime(10),r.NullableDateTime("UpdatedAt"),r.GetGuid(12)));
    }

    public Task<IReadOnlyList<FixedAssetDto>> GetFixedAssetsAsync(CancellationToken ct) => QueryAsync("""
        SELECT fa.FixedAssetId, fa.AssetName, fa.Category, fa.Description, fa.OriginalValue,
               fa.Quantity, fa.AcquisitionDate, fa.Status, fa.ReferenceNumber,
               fa.SupplierId, s.SupplierName, fa.SupplierInvoiceId,
               si.InvoiceNumber, fa.SupplierInvoiceLineId, fa.CreatedAt
        FROM dbo.FixedAssets fa
        INNER JOIN dbo.Suppliers s ON s.SupplierId = fa.SupplierId
        INNER JOIN dbo.SupplierFinancialInvoices si ON si.SupplierInvoiceId = fa.SupplierInvoiceId
        ORDER BY fa.CreatedAt DESC, fa.FixedAssetId DESC
        """, null, r => new FixedAssetDto(r.GetInt64(0), r.GetString(1), r.GetString(2), r.NullableString("Description"), r.GetDecimal(4), r.GetDecimal(5), r.GetDateTime(6), r.GetString(7), r.GetString(8), r.GetInt32(9), r.GetString(10), r.GetInt32(11), r.GetString(12), r.GetInt64(13), r.GetDateTime(14)), ct);
    public Task<IReadOnlyList<FinancialTransactionDto>> GetTransactionsAsync(CancellationToken ct) => QueryAsync("SELECT FinancialTransactionId, ReferenceNumber, TransactionType, Amount, Description, CreatedAt FROM dbo.FinancialTransactions ORDER BY CreatedAt DESC, FinancialTransactionId DESC", null, r => new FinancialTransactionDto(r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetDecimal(3), r.NullableString("Description"), r.GetDateTime(5)), ct);
    public Task<IReadOnlyList<JournalEntryDto>> GetJournalEntriesAsync(CancellationToken ct) => QueryAsync(JournalSummarySql + " ORDER BY je.EntryDate DESC, je.JournalEntryId DESC", null, MapJournal, ct);
    public async Task<JournalEntryDto?> GetJournalEntryAsync(int id, CancellationToken ct) => (await QueryAsync(JournalSummarySql + " HAVING je.JournalEntryId = @id", id, MapJournal, ct)).FirstOrDefault();
    public Task<IReadOnlyList<JournalEntryLineDto>> GetJournalLinesAsync(int id, CancellationToken ct) => QueryAsync("SELECT JournalEntryLineId, JournalEntryId, LedgerAccountId, DebitAmount, CreditAmount, Description FROM dbo.JournalEntryLines WHERE JournalEntryId = @id ORDER BY JournalEntryLineId", id, r => new JournalEntryLineDto(r.GetInt32(0), r.GetInt32(1), r.GetInt32(2), r.GetDecimal(3), r.GetDecimal(4), r.NullableString("Description")), ct);
    public Task<IReadOnlyList<LedgerAccountDto>> GetLedgerAccountsAsync(CancellationToken ct) => QueryAsync("SELECT LedgerAccountId, AccountCode, AccountName, AccountType, IsActive, CreatedAt, UpdatedAt FROM dbo.LedgerAccounts ORDER BY AccountCode, LedgerAccountId", null, r => new LedgerAccountDto(r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetBoolean(4), r.GetDateTime(5), r.NullableDateTime("UpdatedAt")), ct);
    public async Task<LedgerAccountDto?> GetLedgerAccountAsync(int id, CancellationToken ct)
    {
        var items = await QueryAsync("SELECT LedgerAccountId, AccountCode, AccountName, AccountType, IsActive, CreatedAt, UpdatedAt FROM dbo.LedgerAccounts WHERE LedgerAccountId = @id ORDER BY LedgerAccountId", id,
            r => new LedgerAccountDto(r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetBoolean(4), r.GetDateTime(5), r.NullableDateTime("UpdatedAt")), ct);
        return items.FirstOrDefault();
    }
    public Task<IReadOnlyList<JournalEntryLineDto>> GetLedgerAccountLinesAsync(int id, CancellationToken ct) => QueryAsync("SELECT JournalEntryLineId, JournalEntryId, LedgerAccountId, DebitAmount, CreditAmount, Description FROM dbo.JournalEntryLines WHERE LedgerAccountId = @id ORDER BY JournalEntryId DESC, JournalEntryLineId DESC", id, r => new JournalEntryLineDto(r.GetInt32(0), r.GetInt32(1), r.GetInt32(2), r.GetDecimal(3), r.GetDecimal(4), r.NullableString("Description")), ct);
    public Task<IReadOnlyList<CashAccountDto>> GetCashAccountsAsync(CancellationToken ct) => QueryAsync("""
        SELECT ca.CashAccountId, ca.AccountName,
               COALESCE(SUM(CASE cm.CashDirection WHEN 1 THEN cm.Amount WHEN 2 THEN -cm.Amount ELSE 0 END), 0),
               ca.CurrentBalance, ca.IsActive,
               CASE WHEN ca.IsActive = 1 AND ca.CashAccountType = 1 AND ca.AllowsReceipts = 1 AND ca.CurrencyCode IS NOT NULL AND ca.LedgerControlAccountId IS NOT NULL THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END,
               CASE WHEN ca.IsActive = 1 AND ca.CashAccountType = 1 AND ca.AllowsDisbursements = 1 AND ca.CurrencyCode IS NOT NULL AND ca.LedgerControlAccountId IS NOT NULL THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END,
               ca.CurrencyCode, ca.CreatedAt
        FROM dbo.CashAccounts ca
        LEFT JOIN dbo.CashMovements cm ON cm.CashAccountId = ca.CashAccountId
        GROUP BY ca.CashAccountId, ca.AccountName, ca.CurrentBalance, ca.IsActive, ca.CashAccountType, ca.AllowsReceipts, ca.AllowsDisbursements, ca.CurrencyCode, ca.LedgerControlAccountId, ca.CreatedAt
        ORDER BY ca.AccountName, ca.CashAccountId
        """, null, r => new CashAccountDto(r.GetInt32(0), r.GetString(1), r.GetDecimal(2), r.GetDecimal(3), r.GetBoolean(4), r.GetBoolean(5), r.GetBoolean(6), r.NullableString("CurrencyCode"), r.GetDateTime(8)), ct);
    public Task<IReadOnlyList<CashMovementDto>> GetCashMovementsAsync(CancellationToken ct) => QueryAsync("SELECT cm.CashMovementId, cm.CashAccountId, ca.AccountName, cm.CashDirection, cm.Amount, cm.OccurredAt, cm.CreatedAt FROM dbo.CashMovements cm INNER JOIN dbo.CashAccounts ca ON ca.CashAccountId = cm.CashAccountId ORDER BY cm.OccurredAt DESC, cm.CashMovementId DESC", null, r => new CashMovementDto(r.GetInt64(0), r.GetInt32(1), r.GetString(2), r.GetByte(3), r.GetDecimal(4), r.GetDateTime(5), r.GetDateTime(6)), ct);
    public async Task<CashReconciliationDto> GetCashReconciliationAsync(CancellationToken ct)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(ct);
        const string sql = """
            DECLARE @cutoverUtc datetime2(7) = TRY_CONVERT(datetime2(7),
                (SELECT CAST(value AS nvarchar(128))
                 FROM fn_listextendedproperty(N'CashMovementFoundationCutoverUtc', N'SCHEMA', N'dbo', N'TABLE', N'CashMovements', NULL, NULL)));
            SELECT @cutoverUtc,
                (SELECT COALESCE(SUM(CASE cm.CashDirection WHEN 1 THEN cm.Amount WHEN 2 THEN -cm.Amount ELSE 0 END), 0)
                 FROM dbo.CashMovements cm WHERE cm.CreatedAt >= @cutoverUtc),
                (SELECT COALESCE(SUM(jel.DebitAmount - jel.CreditAmount), 0)
                 FROM dbo.JournalEntryLines jel
                 INNER JOIN dbo.JournalEntries je ON je.JournalEntryId = jel.JournalEntryId
                 INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId = je.AccountingEventId
                 INNER JOIN dbo.CashMovements cm ON cm.AccountingEventId = ae.AccountingEventId
                 INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId = jel.LedgerAccountId
                 WHERE la.AccountCode = N'1000' AND cm.CreatedAt >= @cutoverUtc);
            """;
        await using var command = new SqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync(ct);
        await reader.ReadAsync(ct);
        var cutoverUtc = reader.GetDateTime(0);
        var cashMovements = reader.GetDecimal(1);
        var generalLedger = reader.GetDecimal(2);
        var difference = cashMovements - generalLedger;
        return new CashReconciliationDto(cutoverUtc, cashMovements, generalLedger, difference, Math.Abs(difference) < 0.005m, "GoLiveCashMovementsOnly");
    }

    public async Task<FinancialDashboardDto> GetDashboardAsync(CancellationToken ct)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(ct);
        const string sql = """
            DECLARE @cashMovementCutoverUtc datetime2(7) = TRY_CONVERT(datetime2(7),
                (SELECT CAST(value AS nvarchar(128))
                 FROM fn_listextendedproperty(N'CashMovementFoundationCutoverUtc', N'SCHEMA', N'dbo', N'TABLE', N'CashMovements', NULL, NULL)));

            SELECT
                COALESCE((SELECT SUM(CASE WHEN ft.TransactionType = N'RevenueRecognized' THEN ft.Amount WHEN ft.TransactionType = N'RevenueReversal' THEN -ft.Amount ELSE 0 END) FROM dbo.FinancialTransactions ft), 0),
                COALESCE((SELECT SUM(p.Amount) FROM dbo.Payments p WHERE p.PaymentKind NOT IN (N'Refund')), 0),
                COALESCE((SELECT SUM(x.BalanceAfterTransaction) FROM (SELECT cle.BalanceAfterTransaction, ROW_NUMBER() OVER (PARTITION BY cle.CustomerID ORDER BY cle.CreatedAt DESC, cle.CustomerLedgerEntryId DESC) AS RowNumber FROM dbo.CustomerLedgerEntries cle) x WHERE x.RowNumber = 1 AND x.BalanceAfterTransaction > 0), 0),
                COALESCE((SELECT SUM(CASE cm.CashDirection WHEN 1 THEN cm.Amount WHEN 2 THEN -cm.Amount ELSE 0 END) FROM dbo.CashMovements cm WHERE cm.CreatedAt >= @cashMovementCutoverUtc), 0),
                (SELECT COUNT(*) FROM dbo.JournalEntries),
                (SELECT COUNT(*) FROM dbo.FinancialTransactions),
                (SELECT COUNT(DISTINCT CustomerID) FROM dbo.CustomerLedgerEntries),
                COALESCE((SELECT SUM(CASE WHEN ft.TransactionType = N'RevenueRecognized' THEN ft.Amount WHEN ft.TransactionType = N'RevenueReversal' THEN -ft.Amount ELSE 0 END) FROM dbo.FinancialTransactions ft WHERE CAST(ft.CreatedAt AS date) = CAST(SYSUTCDATETIME() AS date)), 0),
                COALESCE((SELECT SUM(CASE WHEN ft.TransactionType = N'RevenueRecognized' THEN ft.Amount WHEN ft.TransactionType = N'RevenueReversal' THEN -ft.Amount ELSE 0 END) FROM dbo.FinancialTransactions ft WHERE YEAR(ft.CreatedAt) = YEAR(SYSUTCDATETIME()) AND MONTH(ft.CreatedAt) = MONTH(SYSUTCDATETIME())), 0);

            WITH LatestBalance AS (
                SELECT cle.CustomerID, cle.BalanceAfterTransaction,
                       ROW_NUMBER() OVER (PARTITION BY cle.CustomerID ORDER BY cle.CreatedAt DESC, cle.CustomerLedgerEntryId DESC) AS RowNumber
                FROM dbo.CustomerLedgerEntries cle
            )
            SELECT TOP (5) c.CustomerID, c.CustomerCode, c.CustomerName, lb.BalanceAfterTransaction
            FROM LatestBalance lb
            INNER JOIN dbo.Customers c ON c.CustomerID = lb.CustomerID
            WHERE lb.RowNumber = 1 AND lb.BalanceAfterTransaction > 0
            ORDER BY lb.BalanceAfterTransaction DESC, c.CustomerID;

            SELECT TOP (5) c.CustomerID, c.CustomerCode, c.CustomerName, SUM(p.Amount)
            FROM dbo.Payments p
            INNER JOIN dbo.Orders o ON o.OrderID = p.OrderID
            INNER JOIN dbo.Customers c ON c.CustomerID = o.CustomerID
            WHERE p.PaymentKind <> N'Refund'
            GROUP BY c.CustomerID, c.CustomerCode, c.CustomerName
            ORDER BY SUM(p.Amount) DESC, c.CustomerID;

            SELECT TOP (12) FinancialTransactionId, ReferenceNumber, TransactionType, Amount, Description, CreatedAt
            FROM dbo.FinancialTransactions
            ORDER BY CreatedAt DESC, FinancialTransactionId DESC;
            """;
        await using var command = new SqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync(ct);
        await reader.ReadAsync(ct);
        var revenue = reader.GetDecimal(0);
        var collections = reader.GetDecimal(1);
        var receivables = reader.GetDecimal(2);
        var cashBalance = reader.GetDecimal(3);
        var journalEntries = reader.GetInt32(4);
        var financialTransactions = reader.GetInt32(5);
        var financialCustomers = reader.GetInt32(6);
        var dailyRevenue = reader.GetDecimal(7);
        var monthlyRevenue = reader.GetDecimal(8);

        var topDebtors = new List<FinanceCustomerMetricDto>();
        await reader.NextResultAsync(ct);
        while (await reader.ReadAsync(ct)) topDebtors.Add(new FinanceCustomerMetricDto(reader.GetInt32(0), reader.GetString(1), reader.GetString(2), reader.GetDecimal(3)));

        var topCollections = new List<FinanceCustomerMetricDto>();
        await reader.NextResultAsync(ct);
        while (await reader.ReadAsync(ct)) topCollections.Add(new FinanceCustomerMetricDto(reader.GetInt32(0), reader.GetString(1), reader.GetString(2), reader.GetDecimal(3)));

        var activities = new List<FinancialActivityDto>();
        await reader.NextResultAsync(ct);
        while (await reader.ReadAsync(ct)) activities.Add(new FinancialActivityDto(reader.GetInt32(0), reader.GetString(1), reader.GetString(2), reader.GetDecimal(3), reader.NullableString("Description"), reader.GetDateTime(5)));
        return new FinancialDashboardDto(revenue, collections, receivables, cashBalance, journalEntries, financialTransactions, financialCustomers, dailyRevenue, monthlyRevenue, topDebtors, topCollections, activities);
    }
    public Task<IReadOnlyList<CustomerLedgerEntryDto>> GetCustomerLedgerAsync(int id, CancellationToken ct) => QueryAsync("SELECT CustomerLedgerEntryId, CustomerID, ReferenceNumber, DebitAmount, CreditAmount, BalanceAfterTransaction, CreatedAt FROM dbo.CustomerLedgerEntries WHERE CustomerID = @id ORDER BY CreatedAt DESC, CustomerLedgerEntryId DESC", id, r => new CustomerLedgerEntryDto(r.GetInt32(0), r.GetInt32(1), r.GetString(2), r.GetDecimal(3), r.GetDecimal(4), r.GetDecimal(5), r.GetDateTime(6)), ct);
    public Task<IReadOnlyList<SupplierLedgerEntryDto>> GetSupplierLedgerAsync(int id, CancellationToken ct) => QueryAsync("SELECT SupplierLedgerEntryId, SupplierId, ReferenceNumber, DebitAmount, CreditAmount, BalanceAfterTransaction, CreatedAt FROM dbo.SupplierLedgerEntries WHERE SupplierId = @id ORDER BY CreatedAt DESC, SupplierLedgerEntryId DESC", id, r => new SupplierLedgerEntryDto(r.GetInt32(0), r.GetInt32(1), r.GetString(2), r.GetDecimal(3), r.GetDecimal(4), r.GetDecimal(5), r.GetDateTime(6)), ct);
    public Task<IReadOnlyList<SupplierPaymentDto>> GetSupplierPaymentsAsync(CancellationToken ct) => QueryAsync("SELECT SupplierPaymentId, SupplierId, PaymentNumber, PaymentDate, Amount, PaymentMethod, ReferenceNumber, Notes, CreatedAt, JournalEntryId FROM dbo.SupplierPayments ORDER BY PaymentDate DESC, SupplierPaymentId DESC", null, r => new SupplierPaymentDto(r.GetInt32(0), r.GetInt32(1), r.GetString(2), r.GetDateTime(3), r.GetDecimal(4), r.NullableString("PaymentMethod"), r.NullableString("ReferenceNumber"), r.NullableString("Notes"), r.GetDateTime(8), r.NullableInt32("JournalEntryId")), ct);
    public Task<IReadOnlyList<SupplierInvoiceDto>> GetSupplierInvoicesAsync(CancellationToken ct) => QueryAsync("SELECT SupplierInvoiceId, SupplierId, PurchaseOrderId, InvoiceNumber, InvoiceDate, DueDate, TotalAmount, AmountPaid, Status, Notes, CreatedAt FROM dbo.SupplierInvoices ORDER BY InvoiceDate DESC, SupplierInvoiceId DESC", null, r => new SupplierInvoiceDto(r.GetInt32(0), r.GetInt32(1), r.GetInt32(2), r.GetString(3), r.GetDateTime(4), r.GetDateTime(5), r.GetDecimal(6), r.GetDecimal(7), r.GetString(8), r.NullableString("Notes"), r.GetDateTime(10)), ct);
    public async Task<FinancialStatementsDto> GetFinancialStatementsAsync(CancellationToken ct)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(ct);

        const string ledgerSql = @"
            SELECT la.AccountCode, la.AccountType,
                   COALESCE(SUM(jl.DebitAmount), 0),
                   COALESCE(SUM(jl.CreditAmount), 0)
            FROM dbo.LedgerAccounts la
            LEFT JOIN dbo.JournalEntryLines jl ON jl.LedgerAccountId = la.LedgerAccountId
            WHERE la.IsActive = 1
            GROUP BY la.AccountCode, la.AccountType;";
        var balances = new Dictionary<string, (string Type, decimal Balance)>(StringComparer.OrdinalIgnoreCase);
        await using (var ledgerCommand = new SqlCommand(ledgerSql, connection))
        await using (var reader = await ledgerCommand.ExecuteReaderAsync(ct))
        {
            while (await reader.ReadAsync(ct))
            {
                var accountCode = reader.GetString(0);
                var accountType = reader.GetString(1);
                var debit = reader.GetDecimal(2);
                var credit = reader.GetDecimal(3);
                var normalBalance = accountType.Equals("Asset", StringComparison.OrdinalIgnoreCase)
                    || accountType.Equals("Expense", StringComparison.OrdinalIgnoreCase)
                    ? debit - credit
                    : credit - debit;
                balances[accountCode] = (accountType, normalBalance);
            }
        }

        decimal SumType(string type) => balances.Values
            .Where(item => item.Type.Equals(type, StringComparison.OrdinalIgnoreCase))
            .Sum(item => item.Balance);
        decimal Account(string code) => balances.TryGetValue(code, out var item) ? item.Balance : 0m;

        var assets = SumType("Asset");
        var liabilities = SumType("Liability");
        var explicitEquity = SumType("Equity");
        var equity = explicitEquity != 0m ? explicitEquity : assets - liabilities;
        var accountsReceivable = Account("1200");
        var accountsPayable = Account("2100");
        var inventoryValue = new[] { "1100", "1101", "1102", "1103", "1110", "1130" }
            .Sum(Account);
        var openOrdersRemaining = await ReadDecimalAsync(connection, @"
            SELECT COALESCE(SUM(RemainingAmount), 0)
            FROM dbo.Orders
            WHERE RemainingAmount > 0
              AND RevenueRecognized = 0
              AND OrderStatus NOT IN (N'Delivered', N'Cancelled')", ct);

        const string financialSql = @"
            SELECT TransactionType, COALESCE(SUM(Amount), 0)
            FROM dbo.FinancialTransactions
            GROUP BY TransactionType;";
        var financialTotals = new Dictionary<string, decimal>(StringComparer.OrdinalIgnoreCase);
        await using (var financialCommand = new SqlCommand(financialSql, connection))
        await using (var reader = await financialCommand.ExecuteReaderAsync(ct))
        {
            while (await reader.ReadAsync(ct)) financialTotals[reader.GetString(0)] = reader.GetDecimal(1);
        }

        decimal Financial(params string[] types) => types.Sum(type => financialTotals.GetValueOrDefault(type));
        var customerCollections = Financial("CustomerPayment");
        var customerAdvances = Financial("CustomerAdvance");
        var refunds = Financial("OrderCancellationRefund");
        var cashAccountsBalance = await ReadDecimalAsync(connection, "SELECT COALESCE(SUM(CASE CashDirection WHEN 1 THEN Amount WHEN 2 THEN -Amount ELSE 0 END), 0) FROM dbo.CashMovements", ct);
        var generalLedgerCashBalance = Account("1000");
        var cashDifference = cashAccountsBalance - generalLedgerCashBalance;

        var revenue = SumType("Revenue");
        var expenses = SumType("Expense");
        var profitLoss = await ReadProfitLossAsync(connection, revenue, expenses, ct);

        return new FinancialStatementsDto(
            new FinancialBalanceSheetDto(assets, liabilities, accountsReceivable, accountsPayable, inventoryValue, equity, openOrdersRemaining),
            new FinancialCashFlowDto(customerCollections, customerAdvances, refunds, cashAccountsBalance, customerCollections + customerAdvances - refunds, generalLedgerCashBalance, cashDifference, Math.Abs(cashDifference) < 0.005m),
            profitLoss);
    }

    private static async Task<FinancialProfitLossDto> ReadProfitLossAsync(SqlConnection connection, decimal revenue, decimal expenses, CancellationToken ct)
    {
        const string postingsSql = """
            WITH CostJournal AS (
                SELECT CASE WHEN ae.AccountingEventType = 33 THEN ae.OriginalAccountingEventId ELSE ae.AccountingEventId END AS OriginalEventId,
                       SUM(CASE WHEN ae.AccountingEventType = 33 THEN CAST(0 AS decimal(18,2)) ELSE jl.DebitAmount - jl.CreditAmount END) AS OriginalExpense,
                       SUM(CASE WHEN ae.AccountingEventType = 33 THEN jl.DebitAmount - jl.CreditAmount ELSE CAST(0 AS decimal(18,2)) END) AS ReversalExpense,
                       SUM(CASE WHEN ae.AccountingEventType = 33 THEN 0 ELSE 1 END) AS OriginalLines,
                       SUM(CASE WHEN ae.AccountingEventType = 33 THEN 1 ELSE 0 END) AS ReversalLines
                FROM dbo.JournalEntryLines jl
                INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId = jl.LedgerAccountId AND la.IsActive = 1 AND la.AccountType = N'Expense'
                INNER JOIN dbo.JournalEntries je ON je.JournalEntryId = jl.JournalEntryId
                INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId = je.AccountingEventId
                WHERE ae.AccountingEventType IN (11, 13, 35)
                   OR (ae.AccountingEventType = 33 AND ae.OriginalAccountingEventId IS NOT NULL)
                GROUP BY CASE WHEN ae.AccountingEventType = 33 THEN ae.OriginalAccountingEventId ELSE ae.AccountingEventId END
            )
            SELECT original.AccountingEventId, original.AccountingEventType, original.PostingAmount,
                   COALESCE(tailoring.PostingAmount, localCost.PostingAmount, importedCost.PostingAmount), tailoring.OrderId,
                   COALESCE(journal.OriginalExpense, 0), COALESCE(journal.ReversalExpense, 0),
                   COALESCE(journal.OriginalLines, 0), COALESCE(journal.ReversalLines, 0),
                   CAST(CASE WHEN EXISTS (SELECT 1 FROM dbo.AccountingEvents reversal
                       WHERE reversal.AccountingEventType = 33 AND reversal.OriginalAccountingEventId = original.AccountingEventId) THEN 1 ELSE 0 END AS bit),
                   original.Status, localCost.Quantity, product.MeasurementSnapshot
            FROM dbo.AccountingEvents original
            LEFT JOIN CostJournal journal ON journal.OriginalEventId = original.AccountingEventId
            LEFT JOIN dbo.TailoringCostPostings tailoring ON original.AccountingEventType = 35
                AND original.SourceType = N'TailoringCostPosting' AND original.SourceId = tailoring.TailoringCostPostingId
                AND tailoring.AccountingEventId = original.AccountingEventId
            LEFT JOIN dbo.ReadyMadeSaleCostPostings localCost ON original.AccountingEventType = 11
                AND original.ReadyMadeSaleCostPostingId = localCost.ReadyMadeSaleCostPostingId
                AND localCost.AccountingEventId = original.AccountingEventId
            LEFT JOIN dbo.ImportedReadyMadeSaleCostPostings importedCost ON original.AccountingEventType = 13
                AND original.ImportedReadyMadeSaleCostPostingId = importedCost.ImportedReadyMadeSaleCostPostingId
                AND importedCost.AccountingEventId = original.AccountingEventId
            LEFT JOIN dbo.ReadyMadeInventoryProducts product ON product.ReadyMadeInventoryProductId = localCost.ReadyMadeInventoryProductId
            WHERE original.AccountingEventType IN (11, 13, 35)
            ORDER BY original.AccountingEventId;
            """;
        var postings = new List<CostPosting>();
        await using (var command = new SqlCommand(postingsSql, connection))
        await using (var reader = await command.ExecuteReaderAsync(ct))
        {
            while (await reader.ReadAsync(ct))
                postings.Add(new CostPosting(reader.GetInt64(0), reader.GetByte(1), reader.GetDecimal(2),
                    reader.IsDBNull(3) ? null : reader.GetDecimal(3), reader.IsDBNull(4) ? null : reader.GetInt32(4),
                    reader.GetDecimal(5), reader.GetDecimal(6), reader.GetInt32(7), reader.GetInt32(8),
                    reader.GetBoolean(9), reader.GetString(10), reader.IsDBNull(11) ? null : reader.GetDecimal(11),
                    reader.IsDBNull(12) ? null : reader.GetString(12)));
        }

        const string piecesSql = """
            SELECT item.OrderID, item.OrderItemID, item.Quantity, piece.PieceID, piece.PieceStatus,
                   CAST(CASE WHEN EXISTS (SELECT 1 FROM dbo.FabricConsumptionSources source
                       WHERE source.OrderItemId = item.OrderItemID AND source.AccountingEventId IS NOT NULL) THEN 1 ELSE 0 END AS bit),
                   sale.OriginalPricingSnapshot, sale.ApprovedPricingSnapshot
            FROM dbo.TailoringCostPostings posting
            INNER JOIN dbo.OrderItems item ON item.OrderID = posting.OrderId
            LEFT JOIN dbo.Pieces piece ON piece.OrderItemID = item.OrderItemID
            LEFT JOIN dbo.TailoringPieceSaleValues sale ON sale.PieceID = piece.PieceID
            WHERE posting.AccountingEventId IS NOT NULL
              AND item.ReadyMadeInventoryProductId IS NULL AND item.ImportedReadyMadeProductId IS NULL
            ORDER BY item.OrderID, item.OrderItemID, piece.PieceID;
            """;
        var pieces = new List<TailoringPiece>();
        await using (var command = new SqlCommand(piecesSql, connection))
        await using (var reader = await command.ExecuteReaderAsync(ct))
        {
            while (await reader.ReadAsync(ct))
                pieces.Add(new TailoringPiece(reader.GetInt32(0), reader.GetInt32(1), reader.GetInt32(2),
                    reader.IsDBNull(3) ? null : reader.GetInt32(3), reader.IsDBNull(4) ? null : reader.GetString(4),
                    reader.GetBoolean(5), reader.IsDBNull(6) ? null : reader.GetString(6), reader.IsDBNull(7) ? null : reader.GetString(7)));
        }

        const string unpostedSalesSql = """
            SELECT CAST(CASE WHEN EXISTS (
                SELECT 1 FROM dbo.Orders orders
                WHERE orders.RevenueRecognized = 1 AND orders.OrderStatus <> N'Cancelled'
                  AND EXISTS (SELECT 1 FROM dbo.OrderItems item WHERE item.OrderID = orders.OrderID
                      AND item.ReadyMadeInventoryProductId IS NULL AND item.ImportedReadyMadeProductId IS NULL)
                  AND NOT EXISTS (SELECT 1 FROM dbo.TailoringCostPostings posting
                      INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId = posting.AccountingEventId
                          AND ae.AccountingEventType = 35 AND ae.SourceType = N'TailoringCostPosting'
                          AND ae.SourceId = posting.TailoringCostPostingId
                      WHERE posting.OrderId = orders.OrderID)
            ) OR EXISTS (
                SELECT 1 FROM dbo.OrderItems item
                INNER JOIN dbo.Orders orders ON orders.OrderID = item.OrderID
                WHERE orders.RevenueRecognized = 1 AND orders.OrderStatus <> N'Cancelled'
                  AND ((item.ReadyMadeInventoryProductId IS NOT NULL AND NOT EXISTS (
                      SELECT 1 FROM dbo.ReadyMadeSaleCostPostings posting
                      INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId = posting.AccountingEventId
                          AND ae.AccountingEventType = 11 AND ae.ReadyMadeSaleCostPostingId = posting.ReadyMadeSaleCostPostingId
                      WHERE posting.OrderItemId = item.OrderItemID))
                    OR (item.ImportedReadyMadeProductId IS NOT NULL AND NOT EXISTS (
                      SELECT 1 FROM dbo.ImportedReadyMadeSaleCostPostings posting
                      INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId = posting.AccountingEventId
                          AND ae.AccountingEventType = 13 AND ae.ImportedReadyMadeSaleCostPostingId = posting.ImportedReadyMadeSaleCostPostingId
                      WHERE posting.OrderItemId = item.OrderItemID)))
            ) THEN 1 ELSE 0 END AS decimal(18,2));
            """;
        var hasUnpostedSales = await ReadDecimalAsync(connection, unpostedSalesSql, ct) != 0m;
        return BuildProfitLoss(revenue, expenses, postings, pieces, hasUnpostedSales);
    }

    internal sealed record CostPosting(long EventId, byte EventType, decimal EventAmount, decimal? SourceAmount, int? TailoringOrderId, decimal OriginalExpense, decimal ReversalExpense, int OriginalLines, int ReversalLines, bool HasReversal, string Status, decimal? LocalQuantity = null, string? LocalSnapshot = null);
    internal sealed record TailoringPiece(int OrderId, int OrderItemId, int Quantity, int? PieceId, string? Status, bool HasFabricSource, string? OriginalSnapshot, string? ApprovedSnapshot);
    private sealed record CostSnapshot(decimal Fabric, decimal Sewing, decimal Consumables, decimal Ironing, decimal Fixed, decimal Full);

    internal static FinancialProfitLossDto BuildProfitLoss(decimal revenue, decimal expenses, IReadOnlyList<CostPosting> postings, IReadOnlyList<TailoringPiece> pieces, bool hasUnpostedSales = false)
    {
        decimal fabric = 0m, sewing = 0m, consumables = 0m, ironing = 0m, fixedOperating = 0m;
        decimal local = 0m, imported = 0m, other = 0m, postedExpenses = 0m;
        var complete = !hasUnpostedSales;
        var seenEvents = new HashSet<long>();
        var piecesByOrder = pieces.ToLookup(piece => piece.OrderId);

        foreach (var posting in postings)
        {
            if (!seenEvents.Add(posting.EventId))
            {
                complete = false;
                continue;
            }
            if (posting.EventType is not (11 or 13 or 35) || posting.SourceAmount is null)
            {
                complete = false;
                continue;
            }

            var netExpense = posting.OriginalExpense + posting.ReversalExpense;
            postedExpenses += netExpense;
            var validReversal = posting.HasReversal
                ? posting.ReversalLines > 0 && posting.ReversalExpense == -posting.OriginalExpense
                : posting.ReversalLines == 0 && posting.ReversalExpense == 0m && !posting.Status.Equals("Reversed", StringComparison.OrdinalIgnoreCase);
            var validPosting = posting.OriginalLines > 0 && posting.EventAmount == posting.SourceAmount.Value
                && posting.OriginalExpense == posting.SourceAmount.Value && validReversal;
            if (!validPosting) complete = false;

            if (posting.EventType == 35)
            {
                if (validPosting && netExpense == 0m) continue;
                if (validPosting && posting.TailoringOrderId is int orderId
                    && TryGetTailoringCost(netExpense, piecesByOrder[orderId], out var cost))
                {
                    fabric += netExpense;
                    sewing += cost.Sewing;
                    consumables += cost.Consumables;
                    ironing += cost.Ironing;
                    fixedOperating += cost.Fixed;
                }
                else
                {
                    other += netExpense;
                    complete = false;
                }
            }
            else if (posting.EventType == 11)
            {
                if (validPosting && netExpense == 0m) continue;
                if (validPosting && posting.LocalQuantity is > 0m
                    && TryReadCostSnapshot(posting.LocalSnapshot, true, out var cost))
                {
                    var quantity = posting.LocalQuantity.Value;
                    var localFabric = RoundCost(cost.Fabric * quantity);
                    var localSewing = RoundCost(cost.Sewing * quantity);
                    var localConsumables = RoundCost(cost.Consumables * quantity);
                    var localIroning = RoundCost(cost.Ironing * quantity);
                    var localFixed = RoundCost(cost.Fixed * quantity);
                    if (localFabric + localSewing + localConsumables + localIroning + localFixed == netExpense)
                    {
                        fabric += localFabric;
                        sewing += localSewing;
                        consumables += localConsumables;
                        ironing += localIroning;
                        fixedOperating += localFixed;
                        continue;
                    }
                }
                local += netExpense;
            }
            else
            {
                imported += netExpense;
            }
        }

        var breakdown = new FinancialCostBreakdownDto(RoundCost(fabric), RoundCost(sewing), RoundCost(consumables), RoundCost(ironing), RoundCost(fixedOperating), local, imported, other);
        return CalculateProfitLoss(revenue, expenses, postedExpenses, breakdown, complete);
    }

    private static bool TryGetTailoringCost(decimal postedFabric, IEnumerable<TailoringPiece> pieces, out CostSnapshot cost)
    {
        cost = new CostSnapshot(0m, 0m, 0m, 0m, 0m, 0m);
        var orderPieces = pieces.ToArray();
        if (orderPieces.Length == 0) return false;
        var seenPieces = new HashSet<int>();
        var activePieces = 0;
        foreach (var item in orderPieces.GroupBy(piece => piece.OrderItemId))
        {
            var quantity = item.First().Quantity;
            if (quantity <= 0 || item.Any(piece => piece.Quantity != quantity || piece.PieceId is null)
                || item.Select(piece => piece.PieceId).Distinct().Count() != quantity) return false;
            foreach (var piece in item)
            {
                if (!seenPieces.Add(piece.PieceId!.Value)) return false;
                if (string.Equals(piece.Status, "Cancelled", StringComparison.OrdinalIgnoreCase)) continue;
                if (string.IsNullOrWhiteSpace(piece.Status) || !piece.HasFabricSource
                    || !TryReadCostSnapshot(piece.OriginalSnapshot, false, out var original)
                    || !TryReadCostSnapshot(piece.ApprovedSnapshot, false, out var approved)
                    || original != approved) return false;
                cost = new CostSnapshot(cost.Fabric + original.Fabric, cost.Sewing + original.Sewing,
                    cost.Consumables + original.Consumables, cost.Ironing + original.Ironing,
                    cost.Fixed + original.Fixed, cost.Full + original.Full);
                activePieces++;
            }
        }
        return activePieces > 0 && RoundCost(cost.Fabric) == postedFabric;
    }

    private static bool TryReadCostSnapshot(string? json, bool local, out CostSnapshot cost)
    {
        cost = new CostSnapshot(0m, 0m, 0m, 0m, 0m, 0m);
        if (string.IsNullOrWhiteSpace(json)) return false;
        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return false;
            if (local && (!root.TryGetProperty("_pricing", out root) || root.ValueKind != JsonValueKind.Object)) return false;
            var prefix = local ? "fabricCostPerPiece" : "FabricCostPerPiece";
            if (!TryReadCost(root, prefix, out var fabric)
                || !TryReadCost(root, local ? "sewingCost" : "SewingCost", out var sewing)
                || !TryReadCost(root, local ? "consumablesCost" : "ConsumablesCost", out var consumables)
                || !TryReadCost(root, local ? "ironingAndPackagingCost" : "IroningAndPackagingCost", out var ironing)
                || !TryReadCost(root, local ? "fixedOperatingCost" : "FixedOperatingCost", out var fixedOperating)
                || !TryReadCost(root, local ? "fullCostPerPiece" : "FullCostPerPiece", out var full)
                || Math.Abs(full - fabric - sewing - consumables - ironing - fixedOperating) > 0.00000001m) return false;
            cost = new CostSnapshot(fabric, sewing, consumables, ironing, fixedOperating, full);
            return true;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    private static bool TryReadCost(JsonElement element, string name, out decimal value)
    {
        value = 0m;
        return element.TryGetProperty(name, out var property) && property.ValueKind == JsonValueKind.Number
            && property.TryGetDecimal(out value) && value >= 0m;
    }

    private static decimal RoundCost(decimal value) => decimal.Round(value, 2, MidpointRounding.AwayFromZero);

    internal static FinancialProfitLossDto CalculateProfitLoss(decimal revenue, decimal expenses, decimal postedCostExpenses, FinancialCostBreakdownDto costBreakdown, bool isCostComplete)
    {
        ArgumentNullException.ThrowIfNull(costBreakdown);
        var costOfGoodsSold = costBreakdown.Total;
        var grossProfit = revenue - costOfGoodsSold;
        var otherExpenses = expenses - postedCostExpenses;
        return new FinancialProfitLossDto(revenue, expenses, costOfGoodsSold, grossProfit, grossProfit - otherExpenses)
        {
            CostBreakdown = costBreakdown,
            OtherExpenses = otherExpenses,
            IsCostComplete = isCostComplete
        };
    }

    private static async Task<decimal> ReadDecimalAsync(SqlConnection connection, string sql, CancellationToken ct)
    {
        await using var command = new SqlCommand(sql, connection);
        var value = await command.ExecuteScalarAsync(ct);
        return value is decimal decimalValue ? decimalValue : Convert.ToDecimal(value ?? 0m);
    }

    public async Task<FinancialReconciliationDto> GetReconciliationAsync(CancellationToken ct)
    {
        const string sql = """
            WITH JournalTotals AS (
                SELECT je.JournalEntryId,
                       COALESCE(SUM(jel.DebitAmount), 0) AS DebitTotal,
                       COALESCE(SUM(jel.CreditAmount), 0) AS CreditTotal
                FROM dbo.JournalEntries je
                LEFT JOIN dbo.JournalEntryLines jel ON jel.JournalEntryId = je.JournalEntryId
                GROUP BY je.JournalEntryId
            ), FinancialReferences AS (
                SELECT DISTINCT ReferenceNumber FROM dbo.FinancialTransactions
            ), JournalReferences AS (
                SELECT DISTINCT ReferenceNumber FROM dbo.JournalEntries
            )
            SELECT
                (SELECT COUNT(*) FROM dbo.FinancialTransactions),
                (SELECT COUNT(*) FROM dbo.JournalEntries),
                (SELECT COUNT(*) FROM JournalTotals WHERE DebitTotal = CreditTotal),
                (SELECT COUNT(*) FROM JournalTotals WHERE DebitTotal <> CreditTotal),
                (SELECT COUNT(*) FROM FinancialReferences f INNER JOIN JournalReferences j ON j.ReferenceNumber = f.ReferenceNumber),
                (SELECT COUNT(*) FROM FinancialReferences f LEFT JOIN JournalReferences j ON j.ReferenceNumber = f.ReferenceNumber WHERE j.ReferenceNumber IS NULL),
                (SELECT COUNT(*) FROM JournalReferences j LEFT JOIN FinancialReferences f ON f.ReferenceNumber = j.ReferenceNumber WHERE f.ReferenceNumber IS NULL),
                (SELECT COUNT(*) FROM dbo.JournalEntryLines l LEFT JOIN dbo.JournalEntries e ON e.JournalEntryId = l.JournalEntryId WHERE e.JournalEntryId IS NULL)
            """;
        await using var connection = connections.Create();
        await connection.OpenAsync(ct);
        await using var command = new SqlCommand(sql, connection);
        await using var reader = await command.ExecuteReaderAsync(ct);
        await reader.ReadAsync(ct);
        return new FinancialReconciliationDto(reader.GetInt32(0), reader.GetInt32(1), reader.GetInt32(2), reader.GetInt32(3), reader.GetInt32(4), reader.GetInt32(5), reader.GetInt32(6), reader.GetInt32(7));
    }
    private const string JournalSummarySql = """
        SELECT je.JournalEntryId, je.ReferenceNumber, je.Description, je.EntryDate, je.CreatedAt,
               COALESCE(SUM(jel.DebitAmount), 0) AS TotalDebit,
               COALESCE(SUM(jel.CreditAmount), 0) AS TotalCredit,
               COUNT(jel.JournalEntryLineId) AS LineCount
        FROM dbo.JournalEntries je
        LEFT JOIN dbo.JournalEntryLines jel ON jel.JournalEntryId = je.JournalEntryId
        GROUP BY je.JournalEntryId, je.ReferenceNumber, je.Description, je.EntryDate, je.CreatedAt
        """;
    private static JournalEntryDto MapJournal(SqlDataReader reader) => new(reader.GetInt32(0), reader.GetString(1), reader.NullableString("Description"), reader.GetDateTime(3), reader.GetDateTime(4), reader.GetDecimal(5), reader.GetDecimal(6), reader.GetInt32(7));
    private async Task<IReadOnlyList<T>> QueryAsync<T>(string sql, int? year, int? month, CancellationToken ct, Func<SqlDataReader, T> map)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(ct);
        await using var command = new SqlCommand(sql, connection);
        command.Parameters.AddWithValue("@year", year ?? (object)DBNull.Value);
        command.Parameters.AddWithValue("@month", month ?? (object)DBNull.Value);
        await using var reader = await command.ExecuteReaderAsync(ct);
        var items = new List<T>();
        while (await reader.ReadAsync(ct)) items.Add(map(reader));
        return items;
    }

    private async Task<IReadOnlyList<T>> QueryAsync<T>(string sql, int? id, Func<SqlDataReader, T> map, CancellationToken ct) { await using var connection = connections.Create(); await connection.OpenAsync(ct); await using var command = new SqlCommand(sql, connection); if (id.HasValue) command.Parameters.AddWithValue("@id", id.Value); await using var reader = await command.ExecuteReaderAsync(ct); var items = new List<T>(); while (await reader.ReadAsync(ct)) items.Add(map(reader)); return items; }
}