using System.Data;
using LUMAR_ERP_API_V2.DTOs.Finance;
using LUMAR_ERP_API_V2.FinancialFoundation;
using Microsoft.Data.SqlClient;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class CashCapitalFundingIntegrationTests
{
    [Fact]
    public async Task CapitalFunding_FundsOnce_BalancesAndReversesOfficially()
    {
        var connectionString = GetConnectionString();
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);

        try
        {
            var cashAccountId = await ResolveCashAccountIdAsync(connection, transaction);
            var before = await ReadCashBalanceAsync(connection, transaction, cashAccountId);
            var sourceOperationId = Guid.NewGuid();
            var reference = $"CAPITAL-LIVE-{Guid.NewGuid():N}";
            var runtime = new CashCapitalFundingRuntime();
            var request = new CreateCashCapitalFundingRequestDto(
                cashAccountId,
                1234.56m,
                new DateOnly(2026, 12, 5),
                reference,
                "Capital funding integration proof",
                sourceOperationId);

            var created = await runtime.FundAsync(connection, transaction, request, "integration-test", CancellationToken.None);
            Assert.False(created.IsExisting);
            Assert.Equal(request.Amount, created.Amount);

            var replay = await runtime.FundAsync(connection, transaction, request, "integration-test", CancellationToken.None);
            Assert.True(replay.IsExisting);
            Assert.Equal(created.CapitalFundingTransactionId, replay.CapitalFundingTransactionId);
            Assert.Equal(created.AccountingEventId, replay.AccountingEventId);
            Assert.Equal(created.CashMovementId, replay.CashMovementId);

            Assert.Equal(1, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.CapitalFundingTransactions WHERE SourceOperationId=@sourceOperationId",
                sourceOperationId));
            Assert.Equal(1, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.CashMovements WHERE AccountingEventId=@eventId AND CashAccountId=@cashAccountId AND CashDirection=1 AND Amount=@amount",
                created.AccountingEventId,
                cashAccountId,
                created.Amount));
            Assert.Equal(1, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.FinancialTransactions WHERE AccountingEventId=@eventId",
                created.AccountingEventId));
            Assert.Equal(1, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.JournalEntries WHERE AccountingEventId=@eventId",
                created.AccountingEventId));

            Assert.Equal(0m, await ScalarDecimalAsync(connection, transaction,
                "SELECT COALESCE(SUM(DebitAmount-CreditAmount),0) FROM dbo.JournalEntryLines jel INNER JOIN dbo.JournalEntries je ON je.JournalEntryId=jel.JournalEntryId WHERE je.AccountingEventId=@eventId",
                created.AccountingEventId));

            Assert.Equal(1, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.AccountingEvents ae INNER JOIN dbo.JournalEntryLines jel ON jel.JournalEntryId=(SELECT JournalEntryId FROM dbo.JournalEntries WHERE AccountingEventId=ae.AccountingEventId) INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=jel.LedgerAccountId WHERE ae.AccountingEventId=@eventId AND la.AccountCode=N'1000' AND jel.DebitAmount=@amount",
                created.AccountingEventId,
                created.Amount));
            Assert.Equal(1, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.AccountingEvents ae INNER JOIN dbo.JournalEntryLines jel ON jel.JournalEntryId=(SELECT JournalEntryId FROM dbo.JournalEntries WHERE AccountingEventId=ae.AccountingEventId) INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=jel.LedgerAccountId WHERE ae.AccountingEventId=@eventId AND la.AccountCode=N'3000' AND jel.CreditAmount=@amount",
                created.AccountingEventId,
                created.Amount));
            Assert.Equal(0, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.AccountingEvents WHERE AccountingEventId=@eventId AND AccountingEventType IN (3,4,5,28,29,30,31)",
                created.AccountingEventId));

            var after = await ReadCashBalanceAsync(connection, transaction, cashAccountId);
            Assert.Equal(before + created.Amount, after);
            Assert.Equal(after, created.OperationalCashBalanceAfter);

            var reversalOperation = Guid.NewGuid();
            var reversal = await runtime.ReverseAsync(connection, transaction,
                new ReverseCashCapitalFundingRequestDto(created.CapitalFundingTransactionId, reversalOperation, "integration reversal"),
                "integration-test",
                CancellationToken.None);
            Assert.False(reversal.IsExisting);
            Assert.True(reversal.ReversalAccountingEventId > 0);

            var replayReversal = await runtime.ReverseAsync(connection, transaction,
                new ReverseCashCapitalFundingRequestDto(created.CapitalFundingTransactionId, reversalOperation, "integration reversal"),
                "integration-test",
                CancellationToken.None);
            Assert.True(replayReversal.IsExisting);
            Assert.Equal(reversal.ReversalAccountingEventId, replayReversal.ReversalAccountingEventId);

            await Assert.ThrowsAsync<InvalidOperationException>(() => runtime.ReverseAsync(connection, transaction,
                new ReverseCashCapitalFundingRequestDto(created.CapitalFundingTransactionId, Guid.NewGuid(), "second reversal"),
                "integration-test",
                CancellationToken.None));

            Assert.Equal(before, await ReadCashBalanceAsync(connection, transaction, cashAccountId));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    [Fact]
    public async Task LiveDevelopmentCapitalFundingProof_IsCommittedThenReversed()
    {
        var connectionString = GetConnectionString();
        var amount = 123.45m;
        var sourceOperationId = Guid.NewGuid();
        var reversalOperationId = Guid.NewGuid();
        var reference = $"LIVE-CAPITAL-{Guid.NewGuid():N}";

        int baselineCashAccountId;
        decimal baselineCash;
        int baselineSupplierInvoices;
        int baselineSupplierPayments;

        await using (var baselineConnection = new SqlConnection(connectionString))
        {
            await baselineConnection.OpenAsync();
            await using var baselineTransaction = (SqlTransaction)await baselineConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            baselineCashAccountId = await ResolveCashAccountIdAsync(baselineConnection, baselineTransaction);
            baselineCash = await ReadCashBalanceAsync(baselineConnection, baselineTransaction, baselineCashAccountId);
            baselineSupplierInvoices = await ScalarIntAsync(baselineConnection, baselineTransaction, "SELECT COUNT(*) FROM dbo.SupplierInvoices");
            baselineSupplierPayments = await ScalarIntAsync(baselineConnection, baselineTransaction, "SELECT COUNT(*) FROM dbo.SupplierPayments");
            await baselineTransaction.RollbackAsync();
        }

        await using (var fundingConnection = new SqlConnection(connectionString))
        {
            await fundingConnection.OpenAsync();
            await using var fundingTransaction = (SqlTransaction)await fundingConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            try
            {
                var runtime = new CashCapitalFundingRuntime();
                var created = await runtime.FundAsync(fundingConnection, fundingTransaction,
                    new CreateCashCapitalFundingRequestDto(baselineCashAccountId, amount, new DateOnly(2026, 12, 5), reference,
                        "Live development capital funding proof", sourceOperationId),
                    "live-proof", CancellationToken.None);
                Assert.False(created.IsExisting);
                Assert.Equal(baselineCash + amount, await ReadCashBalanceAsync(fundingConnection, fundingTransaction, baselineCashAccountId));
                await fundingTransaction.CommitAsync();
            }
            catch
            {
                await fundingTransaction.RollbackAsync();
                throw;
            }
        }

        await using (var reversalConnection = new SqlConnection(connectionString))
        {
            await reversalConnection.OpenAsync();
            await using var reversalTransaction = (SqlTransaction)await reversalConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            try
            {
                var fundingId = await ReadFundingIdAsync(reversalConnection, reversalTransaction, sourceOperationId);
                var runtime = new CashCapitalFundingRuntime();
                var reversed = await runtime.ReverseAsync(reversalConnection, reversalTransaction,
                    new ReverseCashCapitalFundingRequestDto(fundingId, reversalOperationId, "Live development proof reversal"),
                    "live-proof", CancellationToken.None);
                Assert.False(reversed.IsExisting);
                Assert.True(reversed.ReversalAccountingEventId > 0);
                Assert.Equal(baselineCash, await ReadCashBalanceAsync(reversalConnection, reversalTransaction, baselineCashAccountId));
                await reversalTransaction.CommitAsync();
            }
            catch
            {
                await reversalTransaction.RollbackAsync();
                throw;
            }
        }

        await using (var proofConnection = new SqlConnection(connectionString))
        {
            await proofConnection.OpenAsync();
            await using var proofTransaction = (SqlTransaction)await proofConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            Assert.Equal(baselineCash, await ReadCashBalanceAsync(proofConnection, proofTransaction, baselineCashAccountId));
            Assert.Equal(baselineSupplierInvoices, await ScalarIntAsync(proofConnection, proofTransaction, "SELECT COUNT(*) FROM dbo.SupplierInvoices"));
            Assert.Equal(baselineSupplierPayments, await ScalarIntAsync(proofConnection, proofTransaction, "SELECT COUNT(*) FROM dbo.SupplierPayments"));
            Assert.Equal(1, await CountAsync(proofConnection, proofTransaction,
                "SELECT COUNT(*) FROM dbo.CapitalFundingTransactions WHERE SourceOperationId=@sourceOperationId",
                sourceOperationId));
            Assert.Equal(1, await CountAsync(proofConnection, proofTransaction,
                "SELECT COUNT(*) FROM dbo.CapitalFundingTransactions WHERE SourceOperationId=@sourceOperationId AND Status=N'Reversed'",
                sourceOperationId));
            Assert.Equal(1, await CountAsync(proofConnection, proofTransaction,
                "SELECT COUNT(*) FROM dbo.CashMovements cm INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId=cm.AccountingEventId INNER JOIN dbo.CapitalFundingTransactions cft ON cft.AccountingEventId=ae.AccountingEventId WHERE cft.SourceOperationId=@sourceOperationId AND cm.CashDirection=1",
                sourceOperationId));
            Assert.Equal(1, await CountAsync(proofConnection, proofTransaction,
                "SELECT COUNT(*) FROM dbo.CashMovements cm INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId=cm.AccountingEventId INNER JOIN dbo.CapitalFundingTransactions cft ON cft.ReversalAccountingEventId=ae.AccountingEventId WHERE cft.SourceOperationId=@sourceOperationId AND cm.CashDirection=2",
                sourceOperationId));
            await proofTransaction.RollbackAsync();
        }
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public async Task CapitalFunding_RejectsNonPositiveAmount(decimal amount)
    {
        await using var connection = new SqlConnection(GetConnectionString());
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            var runtime = new CashCapitalFundingRuntime();
            await Assert.ThrowsAsync<ArgumentOutOfRangeException>(() => runtime.FundAsync(connection, transaction,
                new CreateCashCapitalFundingRequestDto(1, amount, new DateOnly(2026, 12, 5), $"CAP-Z-{Guid.NewGuid():N}", null, Guid.NewGuid()),
                "integration-test", CancellationToken.None));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    [Fact]
    public async Task CapitalFunding_RejectsInvalidCashAccount()
    {
        await using var connection = new SqlConnection(GetConnectionString());
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            var runtime = new CashCapitalFundingRuntime();
            await Assert.ThrowsAsync<ArgumentException>(() => runtime.FundAsync(connection, transaction,
                new CreateCashCapitalFundingRequestDto(-1, 100m, new DateOnly(2026, 12, 5), $"CAP-C-{Guid.NewGuid():N}", null, Guid.NewGuid()),
                "integration-test", CancellationToken.None));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    [Fact]
    public async Task CapitalFunding_ReplayConflictIsRejected()
    {
        await using var connection = new SqlConnection(GetConnectionString());
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            var cashAccountId = await ResolveCashAccountIdAsync(connection, transaction);
            var sourceOperationId = Guid.NewGuid();
            var runtime = new CashCapitalFundingRuntime();
            var request = new CreateCashCapitalFundingRequestDto(cashAccountId, 555m, new DateOnly(2026, 12, 5), $"CAP-X-{Guid.NewGuid():N}", null, sourceOperationId);
            await runtime.FundAsync(connection, transaction, request, "integration-test", CancellationToken.None);
            await Assert.ThrowsAsync<InvalidOperationException>(() => runtime.FundAsync(connection, transaction,
                request with { Amount = 556m }, "integration-test", CancellationToken.None));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    private static async Task<long> ReadFundingIdAsync(SqlConnection connection, SqlTransaction transaction, Guid sourceOperationId)
    {
        await using var command = new SqlCommand("SELECT CapitalFundingTransactionId FROM dbo.CapitalFundingTransactions WHERE SourceOperationId=@sourceOperationId", connection, transaction);
        command.Parameters.AddWithValue("@sourceOperationId", sourceOperationId);
        var result = await command.ExecuteScalarAsync(CancellationToken.None);
        return result is null ? throw new InvalidOperationException("Live funding transaction was not found.") : Convert.ToInt64(result);
    }

    private static async Task<int> ScalarIntAsync(SqlConnection connection, SqlTransaction transaction, string sql)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> ResolveCashAccountIdAsync(SqlConnection connection, SqlTransaction transaction)
    {
        await using var command = new SqlCommand("""
            SELECT TOP (1) ca.CashAccountId
            FROM dbo.CashAccounts ca
            INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=ca.LedgerControlAccountId
            WHERE ca.IsActive=1 AND ca.CashAccountType=1 AND ca.AllowsReceipts=1
              AND ca.CurrencyCode=N'YER' AND la.AccountCode=N'1000' AND la.IsActive=1
            ORDER BY ca.CashAccountId;
            """, connection, transaction);
        var result = await command.ExecuteScalarAsync(CancellationToken.None);
        return result is null ? throw new InvalidOperationException("Approved receiving cash account is missing.") : Convert.ToInt32(result);
    }

    private static async Task<decimal> ReadCashBalanceAsync(SqlConnection connection, SqlTransaction transaction, int cashAccountId)
    {
        await using var command = new SqlCommand("SELECT COALESCE(SUM(CASE CashDirection WHEN 1 THEN Amount WHEN 2 THEN -Amount ELSE 0 END),0) FROM dbo.CashMovements WHERE CashAccountId=@cashAccountId", connection, transaction);
        command.Parameters.AddWithValue("@cashAccountId", cashAccountId);
        return Convert.ToDecimal(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, long eventId)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@eventId", eventId);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, long eventId, decimal amount)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@eventId", eventId);
        command.Parameters.Add("@amount", SqlDbType.Decimal).Precision = 18; ((SqlParameter)command.Parameters["@amount"]).Scale = 2; command.Parameters["@amount"].Value = amount;
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, long eventId, int cashAccountId, decimal amount)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@eventId", eventId);
        command.Parameters.AddWithValue("@cashAccountId", cashAccountId);
        command.Parameters.Add("@amount", SqlDbType.Decimal).Precision = 18; ((SqlParameter)command.Parameters["@amount"]).Scale = 2; command.Parameters["@amount"].Value = amount;
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, Guid sourceOperationId)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@sourceOperationId", sourceOperationId);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<decimal> ScalarDecimalAsync(SqlConnection connection, SqlTransaction transaction, string sql, long eventId)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@eventId", eventId);
        return Convert.ToDecimal(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static string GetConnectionString()
    {
        var value = Environment.GetEnvironmentVariable("Lumar__ConnectionString")
            ?? "Server=YASIN-YASIN\\SQLEXPRESS;Database=LUMAR_ERP_ES_VALIDATION_R3;Integrated Security=True;TrustServerCertificate=True;MultipleActiveResultSets=True";
        var builder = new SqlConnectionStringBuilder(value);
        if (!string.Equals(builder.InitialCatalog, "LUMAR_ERP_ES_VALIDATION_R3", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Cash capital funding tests require LUMAR_ERP_ES_VALIDATION_R3.");
        return builder.ConnectionString;
    }
}
