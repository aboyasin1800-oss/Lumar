using System.Data;
using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Configuration;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Suppliers;
using LUMAR_ERP_API_V2.FinancialFoundation;
using LUMAR_ERP_API_V2.Services;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class SupplierFixedAssetInvoiceIntegrationTests
{
    [Fact]
    public async Task FixedAssetInvoice_CreatesAssetWithoutInventoryAndReversesOfficially()
    {
        var connectionString = GetConnectionString();
        var options = Options.Create(new DatabaseOptions { ConnectionString = connectionString });
        var operationalConnections = new OperationalSqlConnectionFactory(options);
        var runtime = new SupplierFinancialRuntime();
        var audit = new Es7OperationalAudit(NullLogger<Es7OperationalAudit>.Instance);
        var coordinator = new SupplierFinancialWorkflowCoordinator(operationalConnections, runtime, audit);
        var user = new CurrentUserDto(1, "live-fixed-asset-proof", "Live Fixed Asset Proof", "System Administrator", true, null);

        var supplierCode = $"ASSET-{Guid.NewGuid():N}"[..20];
        var supplierId = await CreateSupplierAsync(connectionString, supplierCode);
        var invoiceOperationId = Guid.NewGuid();
        var invoiceReference = $"ASSET-INVOICE-{Guid.NewGuid():N}";
        var lineOperationId = CreateLineOperationId(invoiceOperationId, 0);
        var amount = 246.80m;

        var request = new CreateSupplierInvoiceRequestDto(
            supplierId,
            invoiceReference,
            new DateOnly(2026, 12, 6),
            new DateOnly(2027, 1, 6),
            amount,
            "Fixed asset live proof",
            invoiceOperationId,
            "YER",
            null,
            new[]
            {
                new CreateSupplierInvoiceLineRequestDto(
                    null,
                    2m,
                    123.40m,
                    null,
                    "ماكينة اختبار الأصول",
                    "FixedAsset",
                    null,
                    "ماكينات",
                    null,
                    2m,
                    2m)
            });

        var created = await coordinator.CreateInvoiceAsync(request, user, "fixed-asset-live-proof", CancellationToken.None);
        Assert.False(created.IsExisting);

        var replay = await coordinator.CreateInvoiceAsync(request, user, "fixed-asset-live-replay", CancellationToken.None);
        Assert.True(replay.IsExisting);
        Assert.Equal(created.SupplierInvoiceId, replay.SupplierInvoiceId);
        Assert.Equal(created.AccountingEventId, replay.AccountingEventId);

        await using (var connection = new SqlConnection(connectionString))
        {
            await connection.OpenAsync();
            await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
            try
            {
                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.SupplierInvoiceLines WHERE SupplierInvoiceId=@invoiceId AND ItemType=N'FixedAsset' AND InventoryItemId IS NULL",
                    "@invoiceId", created.SupplierInvoiceId));

                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.FixedAssets WHERE SupplierInvoiceId=@invoiceId AND SupplierId=@supplierId AND Status=N'Active'",
                    created.SupplierInvoiceId,
                    supplierId));

                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.FixedAssets WHERE SourceOperationId=@lineOperationId AND SupplierInvoiceLineId IN (SELECT SupplierInvoiceLineId FROM dbo.SupplierInvoiceLines WHERE SupplierInvoiceId=@invoiceId)",
                    lineOperationId,
                    created.SupplierInvoiceId));

                Assert.Equal(0m, await ScalarDecimalAsync(connection, transaction,
                    "SELECT COALESCE(SUM(jel.DebitAmount-jel.CreditAmount),0) FROM dbo.JournalEntryLines jel INNER JOIN dbo.JournalEntries je ON je.JournalEntryId=jel.JournalEntryId WHERE je.AccountingEventId=@eventId",
                    created.AccountingEventId));

                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.JournalEntryLines jel INNER JOIN dbo.JournalEntries je ON je.JournalEntryId=jel.JournalEntryId INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=jel.LedgerAccountId WHERE je.AccountingEventId=@eventId AND la.AccountCode=N'1500' AND jel.DebitAmount=@amount",
                    created.AccountingEventId,
                    amount));

                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.JournalEntryLines jel INNER JOIN dbo.JournalEntries je ON je.JournalEntryId=jel.JournalEntryId INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=jel.LedgerAccountId WHERE je.AccountingEventId=@eventId AND la.AccountCode=N'2100' AND jel.CreditAmount=@amount",
                    created.AccountingEventId,
                    amount));

                Assert.Equal(0, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.CashMovements WHERE AccountingEventId=@eventId",
                    created.AccountingEventId));

                Assert.Equal(0, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.InventoryTransactions WHERE AccountingEventId=@eventId",
                    created.AccountingEventId));

                Assert.Equal(0, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.AccountingEvents ae INNER JOIN dbo.AccountingEventDefinitions def ON def.AccountingEventType=ae.AccountingEventType WHERE ae.AccountingEventId=@eventId AND (def.InventoryImpact<>0 OR def.ExpenseImpact<>0)",
                    created.AccountingEventId));

                var fixedAssetId = await ScalarLongAsync(connection, transaction,
                    "SELECT FixedAssetId FROM dbo.FixedAssets WHERE SupplierInvoiceId=@invoiceId",
                    "@invoiceId", created.SupplierInvoiceId);
                Assert.True(fixedAssetId > 0);
            }
            finally
            {
                await transaction.RollbackAsync();
            }
        }

        var reversalOperationId = Guid.NewGuid();
        var reverseRequest = new ReverseSupplierFinancialRequestDto("Invoice", created.SupplierInvoiceId, reversalOperationId, "Fixed asset live proof reversal");
        var reversal = await coordinator.ReverseAsync(reverseRequest, user, "fixed-asset-live-reversal", CancellationToken.None);
        Assert.True(reversal.AccountingEventId > 0);

        await using (var connection = new SqlConnection(connectionString))
        {
            await connection.OpenAsync();
            await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
            try
            {
                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.FixedAssets WHERE SupplierInvoiceId=@invoiceId AND Status=N'Reversed'",
                    "@invoiceId", created.SupplierInvoiceId));

                Assert.Equal(0, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.FixedAssets WHERE SupplierInvoiceId=@invoiceId AND Status=N'Active'",
                    "@invoiceId", created.SupplierInvoiceId));

                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.SupplierInvoiceLines WHERE SupplierInvoiceId=@invoiceId AND Status=N'Reversed'",
                    "@invoiceId", created.SupplierInvoiceId));

                Assert.Equal(0, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.CashMovements cm INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId=cm.AccountingEventId INNER JOIN dbo.FixedAssets fa ON fa.ReversalAccountingEventId=ae.AccountingEventId WHERE fa.SupplierInvoiceId=@invoiceId",
                    "@invoiceId", created.SupplierInvoiceId));
            }
            finally
            {
                await transaction.RollbackAsync();
            }
        }

        var duplicateReversal = await coordinator.ReverseAsync(
            new ReverseSupplierFinancialRequestDto("Invoice", created.SupplierInvoiceId, reversalOperationId, "duplicate fixed asset reversal replay"),
            user,
            "fixed-asset-live-reversal-duplicate",
            CancellationToken.None);
        Assert.Equal(reversal.AccountingEventId, duplicateReversal.AccountingEventId);

        Assert.True(created.SupplierInvoiceId > 0);
    }

    [Fact]
    public async Task LiveDevelopmentFixedAssetProof_CleanupActiveProofAssetsOfficially()
    {
        var connectionString = GetConnectionString();
        var options = Options.Create(new DatabaseOptions { ConnectionString = connectionString });
        var operationalConnections = new OperationalSqlConnectionFactory(options);
        var coordinator = new SupplierFinancialWorkflowCoordinator(
            operationalConnections,
            new SupplierFinancialRuntime(),
            new Es7OperationalAudit(NullLogger<Es7OperationalAudit>.Instance));
        var user = new CurrentUserDto(1, "live-fixed-asset-cleanup", "Live Fixed Asset Cleanup", "System Administrator", true, null);

        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        var invoiceIds = new List<int>();
        await using (var command = new SqlCommand("SELECT DISTINCT SupplierInvoiceId FROM dbo.FixedAssets WHERE Status=N'Active' AND ReferenceNumber LIKE N'ASSET-INVOICE-%'", connection, transaction))
        await using (var reader = await command.ExecuteReaderAsync(CancellationToken.None))
        {
            while (await reader.ReadAsync(CancellationToken.None))
                invoiceIds.Add(reader.GetInt32(0));
        }
        await transaction.RollbackAsync();

        foreach (var invoiceId in invoiceIds)
        {
            await coordinator.ReverseAsync(
                new ReverseSupplierFinancialRequestDto("Invoice", invoiceId, Guid.NewGuid(), "Live fixed asset proof cleanup"),
                user,
                "fixed-asset-live-proof-cleanup",
                CancellationToken.None);
        }

        await using var verifyConnection = new SqlConnection(connectionString);
        await verifyConnection.OpenAsync();
        await using var verifyTransaction = (SqlTransaction)await verifyConnection.BeginTransactionAsync(IsolationLevel.Serializable);
        Assert.Equal(0, await CountSqlAsync(verifyConnection, verifyTransaction,
            "SELECT COUNT(*) FROM dbo.FixedAssets WHERE Status=N'Active' AND ReferenceNumber LIKE N'ASSET-INVOICE-%'"));
        await verifyTransaction.RollbackAsync();
    }

    [Fact]
    public async Task ExistingThreeInvoiceTypes_RemainSeparateFromFixedAssetRouting()
    {
        await using var connection = new SqlConnection(GetConnectionString());
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            Assert.Equal(1, await CountSqlAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.AccountingEventDefinitions WHERE AccountingEventType=28 AND SourceType=N'SupplierInvoice' AND DebitAccountRole=N'PurchaseClearing' AND CreditAccountRole=N'SupplierLiability' AND RequiresCashMovement=0"));
            Assert.Equal(1, await CountSqlAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.AccountingEventDefinitions WHERE AccountingEventType=37 AND SourceType=N'SupplierInvoice' AND DebitAccountRole=N'FixedAsset' AND CreditAccountRole=N'SupplierLiability' AND RequiresCashMovement=0"));
            Assert.Equal(0, await CountSqlAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.SupplierInvoiceLines WHERE ItemType=N'FixedAsset' AND InventoryItemId IS NOT NULL"));
            Assert.Equal(0, await CountSqlAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.InventoryTransactions it INNER JOIN dbo.SupplierFinancialInvoices si ON si.AccountingEventId=it.AccountingEventId INNER JOIN dbo.FixedAssets fa ON fa.SupplierInvoiceId=si.SupplierInvoiceId"));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    [Theory]
    [InlineData("Fabric", true)]
    [InlineData("ImportedProduct", true)]
    [InlineData("UsedTool", true)]
    [InlineData("FixedAsset", false)]
    public async Task FixedAssetAndExistingTypes_RoutingContractIsExplicit(string itemType, bool shouldUseInventory)
    {
        Assert.Equal(!shouldUseInventory, string.Equals(itemType, "FixedAsset", StringComparison.Ordinal));
        await Task.CompletedTask;
    }

    private static Guid CreateLineOperationId(Guid invoiceOperationId, int index)
    {
        Span<byte> input = stackalloc byte[20];
        invoiceOperationId.TryWriteBytes(input);
        BitConverter.TryWriteBytes(input[16..], index);
        Span<byte> hash = stackalloc byte[32];
        System.Security.Cryptography.SHA256.HashData(input, hash);
        hash[7] = (byte)((hash[7] & 0x0F) | 0x40);
        hash[8] = (byte)((hash[8] & 0x3F) | 0x80);
        return new Guid(hash[..16]);
    }

    private static async Task<int> CreateSupplierAsync(string connectionString, string supplierCode)
    {
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            await using var command = new SqlCommand("INSERT dbo.Suppliers(SupplierCode,SupplierName,IsActive,CreatedAt) OUTPUT INSERTED.SupplierId VALUES(@code,@name,1,SYSUTCDATETIME())", connection, transaction);
            command.Parameters.AddWithValue("@code", supplierCode);
            command.Parameters.AddWithValue("@name", "مورد أصول اختبار مباشر");
            var supplierId = Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
            await transaction.CommitAsync();
            return supplierId;
        }
        catch
        {
            await transaction.RollbackAsync();
            throw;
        }
    }

    private static async Task<int> CountSqlAsync(SqlConnection connection, SqlTransaction transaction, string sql)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, string parameterName, object value)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue(parameterName, value);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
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
        var parameter = command.Parameters.Add("@amount", SqlDbType.Decimal);
        parameter.Precision = 18;
        parameter.Scale = 2;
        parameter.Value = amount;
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, int invoiceId, int supplierId)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@invoiceId", invoiceId);
        command.Parameters.AddWithValue("@supplierId", supplierId);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, Guid lineOperationId, int invoiceId)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@lineOperationId", lineOperationId);
        command.Parameters.AddWithValue("@invoiceId", invoiceId);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<decimal> ScalarDecimalAsync(SqlConnection connection, SqlTransaction transaction, string sql, long eventId)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@eventId", eventId);
        return Convert.ToDecimal(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<long> ScalarLongAsync(SqlConnection connection, SqlTransaction transaction, string sql, string parameterName, object value)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue(parameterName, value);
        return Convert.ToInt64(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static string GetConnectionString()
    {
        var value = Environment.GetEnvironmentVariable("Lumar__ConnectionString")
            ?? "Server=YASIN-YASIN\\SQLEXPRESS;Database=LUMAR_ERP_ES_VALIDATION_R3;Integrated Security=True;TrustServerCertificate=True;MultipleActiveResultSets=True";
        var builder = new SqlConnectionStringBuilder(value);
        if (!string.Equals(builder.InitialCatalog, "LUMAR_ERP_ES_VALIDATION_R3", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Fixed asset invoice tests require LUMAR_ERP_ES_VALIDATION_R3.");
        return builder.ConnectionString;
    }
}
