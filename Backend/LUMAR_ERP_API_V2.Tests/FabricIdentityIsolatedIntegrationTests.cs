using LUMAR_ERP_API_V2.Configuration;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Inventory;
using LUMAR_ERP_API_V2.DTOs.Suppliers;
using LUMAR_ERP_API_V2.FinancialFoundation;
using LUMAR_ERP_API_V2.Services;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class FabricIdentityWriteFactAttribute : FactAttribute
{
    public FabricIdentityWriteFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("LUMAR_FABRIC_IDENTITY_ISOLATED_WRITE") != "1")
            Skip = "Set LUMAR_FABRIC_IDENTITY_ISOLATED_WRITE=1 to enable isolated database writes.";
    }
}

public sealed partial class FabricConsumablesFoundationIntegrationTests
{
    private const string FabricIdentityServer = @"YASIN-YASIN\SQLEXPRESS";
    private const string FabricIdentityDatabase = "LUMAR_FABRIC_IDENTITY_R3_TEST";

    private static string ValidateFabricIdentityConnection(string connectionString)
    {
        var builder = new SqlConnectionStringBuilder(connectionString);
        if (!string.Equals(builder.DataSource, FabricIdentityServer, StringComparison.OrdinalIgnoreCase)
            || !string.Equals(builder.InitialCatalog, FabricIdentityDatabase, StringComparison.OrdinalIgnoreCase)
            || !builder.IntegratedSecurity
            || !string.IsNullOrEmpty(builder.FailoverPartner)
            || !string.IsNullOrEmpty(builder.AttachDBFilename)
            || builder.UserInstance)
        {
            throw new InvalidOperationException("Fabric identity tests require the dedicated local SQL Server and isolated database.");
        }

        return builder.ConnectionString;
    }

    private static string FabricIdentityConnection() => ValidateFabricIdentityConnection(
        new SqlConnectionStringBuilder
        {
            DataSource = FabricIdentityServer,
            InitialCatalog = FabricIdentityDatabase,
            IntegratedSecurity = true,
            TrustServerCertificate = true
        }.ConnectionString);

    [Fact]
    public void FabricIdentityIsolationGuard_RejectsOtherServersAndDatabases()
    {
        var approved = new SqlConnectionStringBuilder(FabricIdentityConnection());
        Assert.False(DatabaseStartupGuard.IsApprovedProductionDatabase(approved.ConnectionString));
        Assert.False(DatabaseStartupGuard.IsApprovedDevelopmentDatabase(approved.ConnectionString));

        foreach (var database in new[] { "LUMAR_ERP", "LUMAR_ERP_ES_VALIDATION_R3", "LUMAR_ERP_TEST_R3_ROLLS", "LUMAR_FABRIC_IDENTITY_ISOLATED_TEST", "master" })
        {
            var other = new SqlConnectionStringBuilder(approved.ConnectionString) { InitialCatalog = database };
            Assert.Throws<InvalidOperationException>(() => ValidateFabricIdentityConnection(other.ConnectionString));
        }

        var remote = new SqlConnectionStringBuilder(approved.ConnectionString) { DataSource = @"REMOTE\SQLEXPRESS" };
        Assert.Throws<InvalidOperationException>(() => ValidateFabricIdentityConnection(remote.ConnectionString));
    }

    [FabricIdentityWriteFact]
    public async Task FabricIdentitySeedFoundation_CreatesSyntheticReferenceDataOnly()
    {
        Assert.Equal("1", Environment.GetEnvironmentVariable("LUMAR_FABRIC_IDENTITY_ISOLATED_WRITE"));
        await using var connection = new SqlConnection(FabricIdentityConnection());
        await connection.OpenAsync();
        await using var verify = new SqlCommand(@"
            SELECT @@SERVERNAME, DB_NAME(),
                (SELECT COALESCE(SUM(p.row_count), 0)
                 FROM sys.dm_db_partition_stats p
                 INNER JOIN sys.tables t ON t.object_id = p.object_id
                 WHERE p.index_id IN (0, 1) AND t.is_ms_shipped = 0);", connection);
        await using (var reader = await verify.ExecuteReaderAsync())
        {
            Assert.True(await reader.ReadAsync());
            Assert.Equal(FabricIdentityServer, reader.GetString(0), ignoreCase: true);
            Assert.Equal(FabricIdentityDatabase, reader.GetString(1), ignoreCase: true);
            Assert.Equal(0L, reader.GetInt64(2));
        }

        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(System.Data.IsolationLevel.Serializable);
        await SeedInventoryCatalogsAsync(connection, transaction);
        await using (var command = new SqlCommand(@"
            INSERT INTO dbo.LedgerAccounts (AccountCode, AccountName, AccountType, IsActive, CreatedAt, UpdatedAt)
            VALUES (N'1101', N'Test Fabric Inventory', N'Asset', 1, SYSUTCDATETIME(), SYSUTCDATETIME()),
                   (N'1120', N'Test Purchase Clearing', N'Asset', 1, SYSUTCDATETIME(), SYSUTCDATETIME()),
                   (N'2100', N'Test Supplier Liability', N'Liability', 1, SYSUTCDATETIME(), SYSUTCDATETIME());
            INSERT INTO dbo.Suppliers (SupplierCode, SupplierName, IsActive, CreatedAt)
            VALUES (N'FABRIC-IDENTITY-TEST', N'Isolated Fabric Test Supplier', 1, SYSUTCDATETIME());", connection, transaction))
        {
            await command.ExecuteNonQueryAsync();
        }
        await transaction.CommitAsync();
    }

    [FabricIdentityWriteFact]
    public async Task FabricIdentityOfficialInvoice_CreatesFirstInvoiceAndFourLines()
    {
        Assert.Equal("1", Environment.GetEnvironmentVariable("LUMAR_FABRIC_IDENTITY_ISOLATED_WRITE"));
        var connectionString = FabricIdentityConnection();
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        await using var verify = new SqlCommand(@"
            SELECT @@SERVERNAME, DB_NAME(),
                (SELECT COUNT(*) FROM dbo.Suppliers WHERE SupplierCode=N'FABRIC-IDENTITY-TEST'),
                (SELECT COUNT(*) FROM dbo.SupplierInvoices),
                (SELECT COUNT(*) FROM dbo.FabricRolls),
                (SELECT SupplierId FROM dbo.Suppliers WHERE SupplierCode=N'FABRIC-IDENTITY-TEST');", connection);
        int supplierId;
        await using (var reader = await verify.ExecuteReaderAsync())
        {
            Assert.True(await reader.ReadAsync());
            Assert.Equal(FabricIdentityServer, reader.GetString(0), ignoreCase: true);
            Assert.Equal(FabricIdentityDatabase, reader.GetString(1), ignoreCase: true);
            Assert.Equal(1, reader.GetInt32(2));
            Assert.Equal(0, reader.GetInt32(3));
            Assert.Equal(0, reader.GetInt32(4));
            supplierId = reader.GetInt32(5);
        }

        var options = Options.Create(new DatabaseOptions { ConnectionString = connectionString });
        var coordinator = new SupplierFinancialWorkflowCoordinator(
            new OperationalSqlConnectionFactory(options),
            new SupplierFinancialRuntime(),
            new Es7OperationalAudit(NullLogger<Es7OperationalAudit>.Instance));
        var lines = new[] { 6, 6, 6, 5 }
            .Select((count, index) => new CreateSupplierInvoiceLineRequestDto(null, count, 10m, count, $"Isolated fabric group {index + 1}", "Fabric"))
            .ToArray();
        var request = new CreateSupplierInvoiceRequestDto(supplierId, "FABRIC-IDENTITY-INV-1",
            new DateOnly(2026, 1, 1), new DateOnly(2026, 2, 1), 230m, "Synthetic identity test",
            Guid.Parse("e5b21301-59e4-4d05-b001-000000000001"), Lines: lines);
        var result = await coordinator.CreateInvoiceAsync(request,
            new CurrentUserDto(1, "fabric-identity-test", "Fabric identity test", "Admin", true, null),
            "fabric-identity-test", CancellationToken.None);
        Assert.True(result.SupplierInvoiceId > 0);
        Assert.Equal(4, await CountAsync(connectionString,
            "SELECT COUNT(*) FROM dbo.SupplierInvoiceLines WHERE SupplierInvoiceId=@id", ("@id", result.SupplierInvoiceId)));
        output.WriteLine($"First invoice ID: {result.SupplierInvoiceId}; event ID: {result.AccountingEventId}");
    }

    [FabricIdentityWriteFact]
    public async Task FabricIdentityFirstReceipt_StoresAllRollsAndReplaysWithoutDuplication()
    {
        Assert.Equal("1", Environment.GetEnvironmentVariable("LUMAR_FABRIC_IDENTITY_ISOLATED_WRITE"));
        var connectionString = FabricIdentityConnection();
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        var lines = new List<(int LineId, int SupplierId, decimal Quantity, decimal UnitCost, int RollCount, string Description)>();
        await using (var command = new SqlCommand(@"
            SELECT @@SERVERNAME, DB_NAME(), sil.SupplierInvoiceLineId, si.SupplierId,
                   sil.Quantity, sil.UnitCost, sil.RollCount, sil.ItemDescription
            FROM dbo.SupplierInvoiceLines sil
            JOIN dbo.SupplierInvoices si ON si.SupplierInvoiceId=sil.SupplierInvoiceId
            WHERE si.InvoiceNumber=N'FABRIC-IDENTITY-INV-1' AND sil.Status=N'Posted'
            ORDER BY sil.SupplierInvoiceLineId;", connection))
        await using (var reader = await command.ExecuteReaderAsync())
        {
            while (await reader.ReadAsync())
            {
                Assert.Equal(FabricIdentityServer, reader.GetString(0), ignoreCase: true);
                Assert.Equal(FabricIdentityDatabase, reader.GetString(1), ignoreCase: true);
                lines.Add((Convert.ToInt32(reader.GetValue(2)), reader.GetInt32(3), reader.GetDecimal(4),
                    reader.GetDecimal(5), reader.GetInt32(6), reader.GetString(7)));
            }
        }
        Assert.NotEmpty(lines);
        Assert.All(lines, line => Assert.Equal(lines[0].SupplierId, line.SupplierId));

        var repository = CreateRepository(connectionString);
        var receiptRequest = new CreateGoodsReceiptDto
        {
            SupplierId = lines[0].SupplierId,
            ReceiptNumber = "FABRIC-IDENTITY-RECEIPT-1",
            CreatedBy = "fabric-identity-test",
            SourceOperationId = Guid.Parse("e5b21301-59e4-4d05-b002-000000000001"),
            Items = lines.Select(line => new CreateGoodsReceiptItemDto
            {
                SupplierInvoiceLineId = line.LineId,
                ItemDescription = line.Description,
                ItemType = "Fabric",
                Quantity = line.Quantity,
                UnitCost = line.UnitCost,
                RollCount = line.RollCount
            }).ToArray()
        };
        var receipt = await repository.CreateGoodsReceiptAsync(receiptRequest, CancellationToken.None);
        var receiptReplay = await repository.CreateGoodsReceiptAsync(receiptRequest, CancellationToken.None);
        Assert.Equal(receipt.GoodsReceiptId, receiptReplay.GoodsReceiptId);
        Assert.True(receiptReplay.IsExisting);

        var receiptItems = new Dictionary<int, int>();
        await using (var command = new SqlCommand(@"
            SELECT GoodsReceiptItemId, SupplierInvoiceLineId FROM dbo.GoodsReceiptItems
            WHERE GoodsReceiptId=@receipt ORDER BY GoodsReceiptItemId;", connection))
        {
            command.Parameters.AddWithValue("@receipt", receipt.GoodsReceiptId);
            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
                receiptItems.Add(Convert.ToInt32(reader.GetValue(1)), reader.GetInt32(0));
        }
        Assert.Equal(lines.Count, receiptItems.Count);

        var allocatedRolls = 0;
        for (var index = 0; index < lines.Count; index++)
        {
            var line = lines[index];
            var request = new ReceiveFabricInventoryDto
            {
                GoodsReceiptItemId = receiptItems[line.LineId],
                ItemCode = "FABRIC-IDENTITY-REQUEST",
                FabricTypeCode = "FABRIC-IDENTITY-TEST",
                ColorValue = "WHITE",
                FabricWidth = 58m,
                UnitId = 1,
                OpposingLedgerAccountCode = "1120",
                SourceOperationId = Guid.Parse($"e5b21301-59e4-4d05-b003-{index + 1:000000000000}"),
                Rolls = Enumerable.Range(1, line.RollCount).Select(roll => new ReceiveFabricInventoryRollDto
                {
                    FabricCode = $"TEST-REQUEST-{index + 1}-{roll}",
                    ColorValue = "WHITE",
                    Quantity = line.Quantity / line.RollCount
                }).ToArray()
            };
            var stored = await repository.ReceiveFabricInventoryAsync(request, CancellationToken.None);
            Assert.NotNull(stored);
            Assert.Equal($"FA{allocatedRolls + 1:D4}", stored.ItemCode);
            Assert.Equal(line.Quantity, stored.Quantity);
            var beforeReplay = await FabricIdentitySnapshotAsync(connection);
            var replay = await repository.ReceiveFabricInventoryAsync(request, CancellationToken.None);
            Assert.NotNull(replay);
            Assert.True(replay.IsExisting);
            Assert.Equal(line.Quantity, replay.Quantity);
            Assert.Equal(beforeReplay, await FabricIdentitySnapshotAsync(connection));
            allocatedRolls += line.RollCount;
        }

        var codes = await QueryStringListAsync(connectionString,
                        @"SELECT r.RollCode FROM dbo.FabricRolls r
                            JOIN dbo.InventoryReceiptLines rl ON rl.FabricRollId=r.FabricRollId
                            JOIN dbo.InventoryReceiptPostings rp ON rp.InventoryReceiptPostingId=rl.InventoryReceiptPostingId
                            JOIN dbo.GoodsReceiptItems gri ON gri.GoodsReceiptItemId=rp.GoodsReceiptItemId
                            WHERE gri.GoodsReceiptId=@receipt ORDER BY r.FabricRollId", ("@receipt", receipt.GoodsReceiptId));
        Assert.Equal(Enumerable.Range(1, allocatedRolls).Select(number => $"FA{number:D4}"), codes);
        var catalogs = await QueryStringListAsync(connectionString,
                        @"SELECT DISTINCT i.Barcode FROM dbo.InventoryItems i
                            JOIN dbo.InventoryReceiptLines rl ON rl.InventoryItemId=i.InventoryItemId
                            JOIN dbo.InventoryReceiptPostings rp ON rp.InventoryReceiptPostingId=rl.InventoryReceiptPostingId
                            JOIN dbo.GoodsReceiptItems gri ON gri.GoodsReceiptItemId=rp.GoodsReceiptItemId
                            WHERE gri.GoodsReceiptId=@receipt AND i.Barcode IS NOT NULL ORDER BY i.Barcode", ("@receipt", receipt.GoodsReceiptId));
        Assert.Equal(Enumerable.Range(1, lines.Count).Select(number => $"CAT{number:D4}"), catalogs);
        Assert.Equal(0, await CountAsync(connectionString,
            "SELECT COUNT(*) FROM dbo.FabricRolls r JOIN dbo.InventoryItems i ON i.InventoryItemID=r.InventoryItemId WHERE r.RollCode<>i.ItemCode"));
        output.WriteLine($"Receipt ID: {receipt.GoodsReceiptId}; rolls: {string.Join(", ", codes)}; catalogs: {string.Join(", ", catalogs)}");
    }

    private static async Task<int[]> FabricIdentitySnapshotAsync(SqlConnection connection)
    {
        await using var command = new SqlCommand(@"
            SELECT (SELECT COUNT(*) FROM dbo.SupplierInvoices),
                     (SELECT COUNT(*) FROM dbo.SupplierInvoiceLines),
                   (SELECT COUNT(*) FROM dbo.GoodsReceipts),
                     (SELECT COUNT(*) FROM dbo.GoodsReceiptItems),
                   (SELECT COUNT(*) FROM dbo.InventoryItems),
                   (SELECT COUNT(*) FROM dbo.FabricRolls),
                   (SELECT COUNT(*) FROM dbo.InventoryTransactions),
                   (SELECT COUNT(*) FROM dbo.InventoryReceiptPostings),
                     (SELECT COUNT(*) FROM dbo.InventoryReceiptLines),
                   (SELECT COUNT(*) FROM dbo.GoodsReceiptItemStorageAllocations),
                   (SELECT COUNT(*) FROM dbo.AccountingEvents),
                     (SELECT COUNT(*) FROM dbo.FinancialTransactions),
                   (SELECT COUNT(*) FROM dbo.JournalEntries),
                   (SELECT COUNT(*) FROM dbo.JournalEntryLines);", connection);
        await using var reader = await command.ExecuteReaderAsync();
        Assert.True(await reader.ReadAsync());
        return Enumerable.Range(0, reader.FieldCount).Select(reader.GetInt32).ToArray();
    }

    [FabricIdentityWriteFact]
    public async Task FabricIdentitySecondReceipt_ContinuesSequenceAndRollsBackConflictingBatch()
    {
        Assert.Equal("1", Environment.GetEnvironmentVariable("LUMAR_FABRIC_IDENTITY_ISOLATED_WRITE"));
        var connectionString = FabricIdentityConnection();
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        int supplierId;
        int firstRollCount;
        int firstCatalogCount;
        await using (var command = new SqlCommand(@"
            SELECT @@SERVERNAME, DB_NAME(), si.SupplierId, SUM(sil.RollCount), COUNT(*)
            FROM dbo.SupplierInvoices si JOIN dbo.SupplierInvoiceLines sil ON sil.SupplierInvoiceId=si.SupplierInvoiceId
            WHERE si.InvoiceNumber=N'FABRIC-IDENTITY-INV-1'
            GROUP BY si.SupplierId;", connection))
        await using (var reader = await command.ExecuteReaderAsync())
        {
            Assert.True(await reader.ReadAsync());
            Assert.Equal(FabricIdentityServer, reader.GetString(0), ignoreCase: true);
            Assert.Equal(FabricIdentityDatabase, reader.GetString(1), ignoreCase: true);
            supplierId = reader.GetInt32(2);
            firstRollCount = reader.GetInt32(3);
            firstCatalogCount = reader.GetInt32(4);
        }
        Assert.Equal(firstRollCount, await CountAsync(connectionString,
            @"SELECT COUNT(*) FROM dbo.FabricRolls r
              JOIN dbo.InventoryReceiptLines rl ON rl.FabricRollId=r.FabricRollId
              JOIN dbo.InventoryReceiptPostings rp ON rp.InventoryReceiptPostingId=rl.InventoryReceiptPostingId
              JOIN dbo.GoodsReceiptItems gri ON gri.GoodsReceiptItemId=rp.GoodsReceiptItemId
              JOIN dbo.SupplierInvoiceLines sil ON sil.SupplierInvoiceLineId=gri.SupplierInvoiceLineId
              JOIN dbo.SupplierInvoices si ON si.SupplierInvoiceId=sil.SupplierInvoiceId
              WHERE si.InvoiceNumber=N'FABRIC-IDENTITY-INV-1'"));

        var counts = new[] { 1, 3, 2 };
        var invoiceLines = counts.Select((count, index) => new CreateSupplierInvoiceLineRequestDto(
            null, count, 10m, count, $"Second isolated fabric group {index + 1}", "Fabric")).ToArray();
        var invoiceRequest = new CreateSupplierInvoiceRequestDto(supplierId, "FABRIC-IDENTITY-INV-2",
            new DateOnly(2026, 1, 2), new DateOnly(2026, 2, 2), invoiceLines.Sum(line => line.Quantity * line.UnitCost),
            "Synthetic identity test", Guid.Parse("e5b21301-59e4-4d05-b001-000000000002"), Lines: invoiceLines);
        var coordinator = new SupplierFinancialWorkflowCoordinator(
            new OperationalSqlConnectionFactory(Options.Create(new DatabaseOptions { ConnectionString = connectionString })),
            new SupplierFinancialRuntime(), new Es7OperationalAudit(NullLogger<Es7OperationalAudit>.Instance));
        var user = new CurrentUserDto(1, "fabric-identity-test", "Fabric identity test", "Admin", true, null);
        var invoice = await coordinator.CreateInvoiceAsync(invoiceRequest, user, "fabric-identity-test", CancellationToken.None);
        var beforeInvoiceReplay = await FabricIdentitySnapshotAsync(connection);
        var totalsBeforeInvoiceReplay = await FabricIdentityTotalsAsync(connection);
        var invoiceReplay = await coordinator.CreateInvoiceAsync(invoiceRequest, user, "fabric-identity-test", CancellationToken.None);
        Assert.True(invoiceReplay.IsExisting);
        Assert.Equal(invoice.SupplierInvoiceId, invoiceReplay.SupplierInvoiceId);
        Assert.Equal(beforeInvoiceReplay, await FabricIdentitySnapshotAsync(connection));
        Assert.Equal(totalsBeforeInvoiceReplay, await FabricIdentityTotalsAsync(connection));

        var lines = new List<(int LineId, decimal Quantity, decimal UnitCost, int RollCount, string Description)>();
        await using (var command = new SqlCommand(@"
            SELECT SupplierInvoiceLineId,Quantity,UnitCost,RollCount,ItemDescription
            FROM dbo.SupplierInvoiceLines WHERE SupplierInvoiceId=@invoice ORDER BY SupplierInvoiceLineId;", connection))
        {
            command.Parameters.AddWithValue("@invoice", invoice.SupplierInvoiceId);
            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
                lines.Add((Convert.ToInt32(reader.GetValue(0)), reader.GetDecimal(1), reader.GetDecimal(2), reader.GetInt32(3), reader.GetString(4)));
        }
        Assert.Equal(counts.Length, lines.Count);
        var repository = CreateRepository(connectionString);
        var receiptRequest = new CreateGoodsReceiptDto
        {
            SupplierId = supplierId,
            ReceiptNumber = "FABRIC-IDENTITY-RECEIPT-2",
            CreatedBy = "fabric-identity-test",
            SourceOperationId = Guid.Parse("e5b21301-59e4-4d05-b002-000000000002"),
            Items = lines.Select(line => new CreateGoodsReceiptItemDto
            {
                SupplierInvoiceLineId = line.LineId, ItemDescription = line.Description, ItemType = "Fabric",
                Quantity = line.Quantity, UnitCost = line.UnitCost, RollCount = line.RollCount
            }).ToArray()
        };
        var receipt = await repository.CreateGoodsReceiptAsync(receiptRequest, CancellationToken.None);
        var beforeReceiptReplay = await FabricIdentitySnapshotAsync(connection);
        var receiptReplay = await repository.CreateGoodsReceiptAsync(receiptRequest, CancellationToken.None);
        Assert.True(receiptReplay.IsExisting);
        Assert.Equal(receipt.GoodsReceiptId, receiptReplay.GoodsReceiptId);
        Assert.Equal(beforeReceiptReplay, await FabricIdentitySnapshotAsync(connection));
        var receiptItems = new Dictionary<int, int>();
        await using (var command = new SqlCommand("SELECT GoodsReceiptItemId,SupplierInvoiceLineId FROM dbo.GoodsReceiptItems WHERE GoodsReceiptId=@receipt", connection))
        {
            command.Parameters.AddWithValue("@receipt", receipt.GoodsReceiptId);
            await using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync()) receiptItems.Add(Convert.ToInt32(reader.GetValue(1)), reader.GetInt32(0));
        }

        var priorCode = await ReadStringAsync(connectionString, "SELECT MIN(RollCode) FROM dbo.FabricRolls");
        Assert.NotNull(priorCode);
        var allocated = firstRollCount;
        for (var index = 0; index < lines.Count; index++)
        {
            var line = lines[index];
            ReceiveFabricInventoryDto Request(bool conflicting) => new()
            {
                GoodsReceiptItemId = receiptItems[line.LineId], ItemCode = "FABRIC-IDENTITY-REQUEST",
                FabricTypeCode = "FABRIC-IDENTITY-TEST", ColorValue = "WHITE", FabricWidth = 58m,
                UnitId = 1, OpposingLedgerAccountCode = "1120",
                SourceOperationId = Guid.Parse($"e5b21301-59e4-4d05-{(conflicting ? "b005" : "b004")}-{index + 1:000000000000}"),
                Rolls = Enumerable.Range(1, line.RollCount).Select(roll => new ReceiveFabricInventoryRollDto
                {
                    FabricCode = conflicting && roll == line.RollCount ? priorCode : $"TEST-SECOND-{index + 1}-{roll}",
                    ColorValue = "WHITE", Quantity = line.Quantity / line.RollCount
                }).ToArray()
            };
            if (index == lines.Count - 1)
            {
                var beforeFailure = await FabricIdentitySnapshotAsync(connection);
                var totalsBeforeFailure = await FabricIdentityTotalsAsync(connection);
                var exception = await Assert.ThrowsAsync<InvalidOperationException>(
                    () => repository.ReceiveFabricInventoryAsync(Request(true), CancellationToken.None));
                Assert.Contains("already belongs to a different goods receipt item", exception.Message);
                Assert.Equal(beforeFailure, await FabricIdentitySnapshotAsync(connection));
                Assert.Equal(totalsBeforeFailure, await FabricIdentityTotalsAsync(connection));
            }
            var request = Request(false);
            var stored = await repository.ReceiveFabricInventoryAsync(request, CancellationToken.None);
            Assert.NotNull(stored);
            Assert.Equal($"FA{allocated + 1:D4}", stored.ItemCode);
            var beforeReplay = await FabricIdentitySnapshotAsync(connection);
            var totalsBeforeReplay = await FabricIdentityTotalsAsync(connection);
            var replay = await repository.ReceiveFabricInventoryAsync(request, CancellationToken.None);
            Assert.NotNull(replay);
            Assert.True(replay.IsExisting);
            Assert.Equal(beforeReplay, await FabricIdentitySnapshotAsync(connection));
            Assert.Equal(totalsBeforeReplay, await FabricIdentityTotalsAsync(connection));
            allocated += line.RollCount;
        }

        var codes = await QueryStringListAsync(connectionString, "SELECT RollCode FROM dbo.FabricRolls ORDER BY FabricRollId");
        Assert.Equal(Enumerable.Range(1, allocated).Select(number => $"FA{number:D4}"), codes);
        var catalogs = await QueryStringListAsync(connectionString, "SELECT DISTINCT Barcode FROM dbo.InventoryItems WHERE Barcode IS NOT NULL ORDER BY Barcode");
        Assert.Equal(Enumerable.Range(1, firstCatalogCount + lines.Count).Select(number => $"CAT{number:D4}"), catalogs);
        Assert.Equal(0, await CountAsync(connectionString,
            "SELECT COUNT(*) FROM dbo.FabricRolls r JOIN dbo.InventoryItems i ON i.InventoryItemID=r.InventoryItemId WHERE r.RollCode<>i.ItemCode"));
        var totals = await FabricIdentityTotalsAsync(connection);
        Assert.Equal(totals.InvoiceAmount * 2m, totals.Debit);
        Assert.Equal(totals.Debit, totals.Credit);
        Assert.Equal(totals.InvoiceAmount, await ReadDecimalAsync(connectionString,
            "SELECT COALESCE(SUM(j.DebitAmount-j.CreditAmount),0) FROM dbo.JournalEntryLines j JOIN dbo.LedgerAccounts a ON a.LedgerAccountId=j.LedgerAccountId WHERE a.AccountCode=N'1101'"));
        Assert.Equal(totals.InvoiceAmount, await ReadDecimalAsync(connectionString,
            "SELECT COALESCE(SUM(j.CreditAmount-j.DebitAmount),0) FROM dbo.JournalEntryLines j JOIN dbo.LedgerAccounts a ON a.LedgerAccountId=j.LedgerAccountId WHERE a.AccountCode=N'2100'"));
        Assert.Equal(0m, await ReadDecimalAsync(connectionString,
            "SELECT COALESCE(SUM(j.DebitAmount-j.CreditAmount),0) FROM dbo.JournalEntryLines j JOIN dbo.LedgerAccounts a ON a.LedgerAccountId=j.LedgerAccountId WHERE a.AccountCode=N'1120'"));
        output.WriteLine($"Second invoice ID: {invoice.SupplierInvoiceId}; receipt ID: {receipt.GoodsReceiptId}; rolls: {string.Join(", ", codes.Skip(firstRollCount))}; catalogs: {string.Join(", ", catalogs.Skip(firstCatalogCount))}");
    }

    private static async Task<(decimal InvoiceAmount, decimal Debit, decimal Credit, decimal Events)> FabricIdentityTotalsAsync(SqlConnection connection)
    {
        await using var command = new SqlCommand(@"
            SELECT (SELECT COALESCE(SUM(TotalAmount),0) FROM dbo.SupplierInvoices),
                   (SELECT COALESCE(SUM(DebitAmount),0) FROM dbo.JournalEntryLines),
                   (SELECT COALESCE(SUM(CreditAmount),0) FROM dbo.JournalEntryLines),
                   (SELECT COALESCE(SUM(PostingAmount),0) FROM dbo.AccountingEvents);", connection);
        await using var reader = await command.ExecuteReaderAsync();
        Assert.True(await reader.ReadAsync());
        return (reader.GetDecimal(0), reader.GetDecimal(1), reader.GetDecimal(2), reader.GetDecimal(3));
    }
}