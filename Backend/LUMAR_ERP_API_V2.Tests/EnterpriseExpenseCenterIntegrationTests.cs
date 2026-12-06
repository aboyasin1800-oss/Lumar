using System.Data;
using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Configuration;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Finance;
using LUMAR_ERP_API_V2.DTOs.Suppliers;
using LUMAR_ERP_API_V2.FinancialFoundation;
using LUMAR_ERP_API_V2.Services;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Microsoft.Data.SqlClient;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class EnterpriseExpenseCenterIntegrationTests
{
    [Fact]
    public async Task EnterpriseExpenseBatch_CreatesFourRowsOnePerLineAndReversesOfficially()
    {
        var connectionString = GetConnectionString();
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);

        try
        {
            const int cashAccountId = 1;
            var baselineBeforeFunding = await ReadCashBalanceAsync(connection, transaction, cashAccountId);
            var fundingOperationId = Guid.NewGuid();
            var capitalRuntime = new CashCapitalFundingRuntime();
            await capitalRuntime.FundAsync(connection, transaction,
                new DTOs.Finance.CreateCashCapitalFundingRequestDto(cashAccountId, 5000m, new DateOnly(2026, 12, 6), $"ENT-CAP-TEST-{Guid.NewGuid():N}", "Enterprise expense test funding", fundingOperationId),
                "enterprise-expense-test", CancellationToken.None);
            var before = await ReadCashBalanceAsync(connection, transaction, cashAccountId);
            var batchOperationId = Guid.NewGuid();
            var lines = new[]
            {
                new EnterpriseExpenseLineDto(100m, new DateOnly(2026, 12, 6), "ماء", null),
                new EnterpriseExpenseLineDto(200m, new DateOnly(2026, 12, 6), "قهوة", null),
                new EnterpriseExpenseLineDto(1500m, new DateOnly(2026, 12, 6), "لمبة كهرباء", null),
                new EnterpriseExpenseLineDto(200m, new DateOnly(2026, 12, 6), "سلك كهربائي بديل", null)
            };

            var runtime = new EnterpriseExpenseRuntime();
            var request = new CreateEnterpriseExpenseBatchDto(cashAccountId, batchOperationId, lines);
            var created = await runtime.CreateBatchAsync(connection, transaction, request, "enterprise-expense-test", CancellationToken.None);

            Assert.Equal(4, created.Expenses.Count);
            Assert.Equal(2000m, created.TotalAmount);
            Assert.Equal(before - 2000m, created.CashBalanceAfter);
            Assert.Equal(4, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.EnterpriseExpenses WHERE BatchOperationId=@batch",
                batchOperationId));
            Assert.Equal(4, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.CashMovements cm INNER JOIN dbo.EnterpriseExpenses ee ON ee.AccountingEventId=cm.AccountingEventId WHERE ee.BatchOperationId=@batch AND cm.CashDirection=2",
                batchOperationId));

            foreach (var expense in created.Expenses)
            {
                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.JournalEntryLines jel INNER JOIN dbo.JournalEntries je ON je.JournalEntryId=jel.JournalEntryId INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=jel.LedgerAccountId WHERE je.AccountingEventId=@eventId AND la.AccountCode=N'5300' AND jel.DebitAmount=@amount",
                    expense.AccountingEventId,
                    expense.Amount));
                Assert.Equal(1, await CountAsync(connection, transaction,
                    "SELECT COUNT(*) FROM dbo.JournalEntryLines jel INNER JOIN dbo.JournalEntries je ON je.JournalEntryId=jel.JournalEntryId INNER JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=jel.LedgerAccountId WHERE je.AccountingEventId=@eventId AND la.AccountCode=N'1000' AND jel.CreditAmount=@amount",
                    expense.AccountingEventId,
                    expense.Amount));
                Assert.Equal(0m, await ScalarDecimalAsync(connection, transaction,
                    "SELECT COALESCE(SUM(jel.DebitAmount-jel.CreditAmount),0) FROM dbo.JournalEntryLines jel INNER JOIN dbo.JournalEntries je ON je.JournalEntryId=jel.JournalEntryId WHERE je.AccountingEventId=@eventId",
                    expense.AccountingEventId));
            }

            var replay = await runtime.CreateBatchAsync(connection, transaction, request, "enterprise-expense-test", CancellationToken.None);
            Assert.Equal(created.Expenses.Count, replay.Expenses.Count);
            Assert.Equal(4, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.EnterpriseExpenses WHERE BatchOperationId=@batch",
                batchOperationId));

            foreach (var expense in created.Expenses)
            {
                await EnterpriseExpenseRuntime.ReverseAsync(connection, transaction, expense.EnterpriseExpenseId,
                    new ReverseEnterpriseExpenseDto(Guid.NewGuid(), "enterprise expense test reversal"),
                    "enterprise-expense-test", CancellationToken.None);
            }

            Assert.Equal(before, await ReadCashBalanceAsync(connection, transaction, cashAccountId));
            await capitalRuntime.ReverseAsync(connection, transaction,
                new ReverseCashCapitalFundingRequestDto(await ScalarCapitalFundingIdAsync(connection, transaction, fundingOperationId), Guid.NewGuid(), "Enterprise expense test funding reversal"),
                "enterprise-expense-test", CancellationToken.None);
            Assert.Equal(baselineBeforeFunding, await ReadCashBalanceAsync(connection, transaction, cashAccountId));
            Assert.Equal(4, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.EnterpriseExpenses WHERE BatchOperationId=@batch AND Status=N'Reversed'",
                batchOperationId));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    [Fact]
    public async Task EnterpriseExpenseBatch_RejectsInsufficientCashAndInvalidLinesAtomically()
    {
        await using var connection = new SqlConnection(GetConnectionString());
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            var runtime = new EnterpriseExpenseRuntime();
            var request = new CreateEnterpriseExpenseBatchDto(1, Guid.NewGuid(), new[]
            {
                new EnterpriseExpenseLineDto(999999m, new DateOnly(2026, 12, 6), "رصيد غير كاف", null)
            });
            await Assert.ThrowsAsync<InvalidOperationException>(() => runtime.CreateBatchAsync(connection, transaction, request, "enterprise-expense-test", CancellationToken.None));
            Assert.Equal(0, await CountAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.EnterpriseExpenses WHERE BatchOperationId=@batch",
                request.BatchOperationId));

            var invalid = new CreateEnterpriseExpenseBatchDto(1, Guid.NewGuid(), new[]
            {
                new EnterpriseExpenseLineDto(0m, new DateOnly(2026, 12, 6), "تفاصيل", null)
            });
            await Assert.ThrowsAsync<ArgumentOutOfRangeException>(() => runtime.CreateBatchAsync(connection, transaction, invalid, "enterprise-expense-test", CancellationToken.None));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    [Fact]
    public async Task EnterpriseExpenseEdit_Enforces24HourWindowAndKeepsFirstSavedAt()
    {
        await using var connection = new SqlConnection(GetConnectionString());
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            var runtime = new EnterpriseExpenseRuntime();
            var fundingOperationId = Guid.NewGuid();
            var capitalRuntime = new CashCapitalFundingRuntime();
            await capitalRuntime.FundAsync(connection, transaction,
                new DTOs.Finance.CreateCashCapitalFundingRequestDto(1, 5000m, new DateOnly(2026, 12, 6), $"ENT-CAP-EDIT-{Guid.NewGuid():N}", "Enterprise expense edit test funding", fundingOperationId),
                "enterprise-expense-test", CancellationToken.None);
            var batch = Guid.NewGuid();
            var created = await runtime.CreateBatchAsync(connection, transaction,
                new CreateEnterpriseExpenseBatchDto(1, batch, new[]
                {
                    new EnterpriseExpenseLineDto(25m, new DateOnly(2026, 12, 6), "مصروف تعديل", null)
                }),
                "enterprise-expense-test", CancellationToken.None);

            var expense = created.Expenses.Single();
            var firstSavedAt = await ScalarDateTimeAsync(connection, transaction,
                "SELECT FirstSavedAt FROM dbo.EnterpriseExpenses WHERE EnterpriseExpenseId=@id",
                expense.EnterpriseExpenseId);

            await EnterpriseExpenseRuntime.EditAsync(connection, transaction, expense.EnterpriseExpenseId,
                new EditEnterpriseExpenseDto(expense.EnterpriseExpenseId, 30m, new DateOnly(2026, 12, 6), "مصروف معدل", "تعديل داخل المهلة"),
                "enterprise-expense-test", CancellationToken.None);

            var after = await ScalarDateTimeAsync(connection, transaction,
                "SELECT FirstSavedAt FROM dbo.EnterpriseExpenses WHERE EnterpriseExpenseId=@id",
                expense.EnterpriseExpenseId);
            Assert.Equal(firstSavedAt, after);

            await using var proc = new SqlCommand("UPDATE dbo.EnterpriseExpenses SET FirstSavedAt=DATEADD(HOUR,-25,SYSUTCDATETIME()) WHERE EnterpriseExpenseId=@id", connection, transaction);
            proc.Parameters.AddWithValue("@id", expense.EnterpriseExpenseId);
            await proc.ExecuteNonQueryAsync(CancellationToken.None);

            await Assert.ThrowsAsync<InvalidOperationException>(() => EnterpriseExpenseRuntime.EditAsync(connection, transaction, expense.EnterpriseExpenseId,
                new EditEnterpriseExpenseDto(expense.EnterpriseExpenseId, 31m, new DateOnly(2026, 12, 6), "تعديل بعد المهلة", null),
                "enterprise-expense-test", CancellationToken.None));
        }
        finally
        {
            await transaction.RollbackAsync();
        }
    }

    [Fact]
    public async Task EnterpriseExpenseLiveProof_FourLinesCashAfterAndEmployeeEndpointsRemainAvailable()
    {
        var connectionString = GetConnectionString();
        var baseline = 0m;
        var batch = Guid.NewGuid();
        var fundingOperationId = Guid.NewGuid();
        long[] enterpriseExpenseIds = Array.Empty<long>();

        await using (var baselineConnection = new SqlConnection(connectionString))
        {
            await baselineConnection.OpenAsync();
            await using var baselineTransaction = (SqlTransaction)await baselineConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            baseline = await ReadCashBalanceAsync(baselineConnection, baselineTransaction, 1);
            await baselineTransaction.RollbackAsync();
        }

        await using (var fundingConnection = new SqlConnection(connectionString))
        {
            await fundingConnection.OpenAsync();
            await using var fundingTransaction = (SqlTransaction)await fundingConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            var capitalRuntime = new CashCapitalFundingRuntime();
            await capitalRuntime.FundAsync(fundingConnection, fundingTransaction,
                new DTOs.Finance.CreateCashCapitalFundingRequestDto(1, 5000m, new DateOnly(2026, 12, 6), $"ENT-CAP-LIVE-{Guid.NewGuid():N}", "Enterprise expense live proof funding", fundingOperationId),
                "enterprise-expense-live-proof", CancellationToken.None);
            await fundingTransaction.CommitAsync();
        }

        await using (var expenseConnection = new SqlConnection(connectionString))
        {
            await expenseConnection.OpenAsync();
            await using var expenseTransaction = (SqlTransaction)await expenseConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            try
            {
                var runtime = new EnterpriseExpenseRuntime();
                var created = await runtime.CreateBatchAsync(expenseConnection, expenseTransaction,
                    new CreateEnterpriseExpenseBatchDto(1, batch, new[]
                    {
                        new EnterpriseExpenseLineDto(100m, new DateOnly(2026, 12, 6), "ماء", null),
                        new EnterpriseExpenseLineDto(200m, new DateOnly(2026, 12, 6), "قهوة", null),
                        new EnterpriseExpenseLineDto(1500m, new DateOnly(2026, 12, 6), "لمبة كهرباء", null),
                        new EnterpriseExpenseLineDto(200m, new DateOnly(2026, 12, 6), "سلك كهربائي بديل", null)
                    }),
                    "enterprise-expense-live-proof", CancellationToken.None);
                enterpriseExpenseIds = created.Expenses.Select(item => item.EnterpriseExpenseId).ToArray();
                Assert.Equal(baseline + 5000m - 2000m, await ReadCashBalanceAsync(expenseConnection, expenseTransaction, 1));
                await expenseTransaction.CommitAsync();
            }
            catch
            {
                await expenseTransaction.RollbackAsync();
                throw;
            }
        }

        await using (var reversalConnection = new SqlConnection(connectionString))
        {
            await reversalConnection.OpenAsync();
            await using var reversalTransaction = (SqlTransaction)await reversalConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            try
            {
                foreach (var expenseId in enterpriseExpenseIds)
                    await EnterpriseExpenseRuntime.ReverseAsync(reversalConnection, reversalTransaction, expenseId,
                        new ReverseEnterpriseExpenseDto(Guid.NewGuid(), "live enterprise expense proof reversal"),
                        "enterprise-expense-live-proof", CancellationToken.None);

                var capitalRuntime = new CashCapitalFundingRuntime();
                await capitalRuntime.ReverseAsync(reversalConnection, reversalTransaction,
                    new ReverseCashCapitalFundingRequestDto(await ScalarCapitalFundingIdAsync(reversalConnection, reversalTransaction, fundingOperationId), Guid.NewGuid(), "live enterprise expense funding reversal"),
                    "enterprise-expense-live-proof", CancellationToken.None);

                Assert.Equal(baseline, await ReadCashBalanceAsync(reversalConnection, reversalTransaction, 1));
                await reversalTransaction.CommitAsync();
            }
            catch
            {
                await reversalTransaction.RollbackAsync();
                throw;
            }
        }

        await using (var employeeConnection = new SqlConnection(connectionString))
        {
            await employeeConnection.OpenAsync();
            await using var employeeTransaction = (SqlTransaction)await employeeConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            try
            {
                await using var employeeInsert = new SqlCommand("""
                    INSERT dbo.Employees(EmployeeCode,EmployeeName,FullName,HireDate,Status,DepartmentId,BasicSalary,PieceWageRate,OvertimeHourlyRate,IsActive,SalaryType,FixedSalary,CreatedAt)
                    OUTPUT INSERTED.EmployeeID
                    VALUES(@code,@name,@name,SYSUTCDATETIME(),N'Active',1,100,0,0,1,N'BasicSalary',100,SYSUTCDATETIME());
                    """, employeeConnection, employeeTransaction);
                var employeeCode = $"EXP-{Guid.NewGuid():N}"[..20];
                employeeInsert.Parameters.AddWithValue("@code", employeeCode);
                employeeInsert.Parameters.AddWithValue("@name", "موظف اختبار المصروفات");
                var employeeId = Convert.ToInt32(await employeeInsert.ExecuteScalarAsync(CancellationToken.None));

                var employeeRuntime = new EmployeeAccrualRuntime();
                var dailyEventId = await employeeRuntime.PostDailyExpenseAsync(employeeConnection, employeeTransaction, employeeId,
                    new DateOnly(2026, 12, 6), 10m, 1, Guid.NewGuid(), $"EXP-LIVE-{Guid.NewGuid():N}", "employee-expense-shortcut-live-proof", CancellationToken.None);
                var advanceEventId = await employeeRuntime.PostAdvanceAsync(employeeConnection, employeeTransaction, employeeId,
                    new DateOnly(2026, 12, 6), 5m, 1, Guid.NewGuid(), $"ADV-LIVE-{Guid.NewGuid():N}", "employee-advance-shortcut-live-proof", CancellationToken.None);

                await FoundationPostingGateway.ReverseAsync(employeeConnection, employeeTransaction, dailyEventId, Guid.NewGuid(), $"EXP-LIVE-R-{Guid.NewGuid():N}", "live employee expense reversal", "employee-expense-shortcut-live-proof", CancellationToken.None);
                await FoundationPostingGateway.ReverseAsync(employeeConnection, employeeTransaction, advanceEventId, Guid.NewGuid(), $"ADV-LIVE-R-{Guid.NewGuid():N}", "live employee advance reversal", "employee-advance-shortcut-live-proof", CancellationToken.None);
                await employeeTransaction.CommitAsync();
            }
            catch
            {
                await employeeTransaction.RollbackAsync();
                throw;
            }
        }

        await using (var proofConnection = new SqlConnection(connectionString))
        {
            await proofConnection.OpenAsync();
            await using var proofTransaction = (SqlTransaction)await proofConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            Assert.Equal(baseline, await ReadCashBalanceAsync(proofConnection, proofTransaction, 1));
            Assert.Equal(4, await CountAsync(proofConnection, proofTransaction,
                "SELECT COUNT(*) FROM dbo.EnterpriseExpenses WHERE BatchOperationId=@batch AND Status=N'Reversed'",
                batch));
            await proofTransaction.RollbackAsync();
        }
    }

    [Fact]
    public async Task LiveIntegratedFlow_AllThreeExtensionsCommitAndReverseTogether()
    {
        var connectionString = GetConnectionString();
        decimal baseline;

        await using (var baselineConnection = new SqlConnection(connectionString))
        {
            await baselineConnection.OpenAsync();
            await using var baselineTransaction = (SqlTransaction)await baselineConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            baseline = await ReadCashBalanceAsync(baselineConnection, baselineTransaction, 1);
            await baselineTransaction.RollbackAsync();
        }

        var fundingOperationId = Guid.NewGuid();
        long fundingId;
        await using (var fundingConnection = new SqlConnection(connectionString))
        {
            await fundingConnection.OpenAsync();
            await using var fundingTransaction = (SqlTransaction)await fundingConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            var funding = await new CashCapitalFundingRuntime().FundAsync(fundingConnection, fundingTransaction,
                new CreateCashCapitalFundingRequestDto(1, 5000m, new DateOnly(2026, 12, 6), $"INTEGRATED-CAP-{Guid.NewGuid():N}", "Integrated financial live proof", fundingOperationId),
                "live-integrated-proof", CancellationToken.None);
            fundingId = funding.CapitalFundingTransactionId;
            Assert.Equal(baseline + 5000m, await ReadCashBalanceAsync(fundingConnection, fundingTransaction, 1));
            await fundingTransaction.CommitAsync();
        }

        var batchOperationId = Guid.NewGuid();
        EnterpriseExpenseResultDto[] expenseRows;
        await using (var expenseConnection = new SqlConnection(connectionString))
        {
            await expenseConnection.OpenAsync();
            await using var expenseTransaction = (SqlTransaction)await expenseConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            var expenseBatch = await new EnterpriseExpenseRuntime().CreateBatchAsync(expenseConnection, expenseTransaction,
                new CreateEnterpriseExpenseBatchDto(1, batchOperationId, new[]
                {
                    new EnterpriseExpenseLineDto(100m, new DateOnly(2026, 12, 6), "ماء", null),
                    new EnterpriseExpenseLineDto(200m, new DateOnly(2026, 12, 6), "قهوة", null),
                    new EnterpriseExpenseLineDto(1500m, new DateOnly(2026, 12, 6), "لمبة كهرباء", null),
                    new EnterpriseExpenseLineDto(200m, new DateOnly(2026, 12, 6), "سلك كهربائي بديل", null)
                }),
                "live-integrated-proof", CancellationToken.None);
            expenseRows = expenseBatch.Expenses.ToArray();
            Assert.Equal(4, expenseRows.Length);
            Assert.Equal(baseline + 3000m, await ReadCashBalanceAsync(expenseConnection, expenseTransaction, 1));
            await expenseTransaction.CommitAsync();
        }

        int supplierId;
        int supplierInvoiceId;
        long supplierInvoiceLineId;
        long supplierInvoiceEventId;
        await using (var supplierConnection = new SqlConnection(connectionString))
        {
            await supplierConnection.OpenAsync();
            await using var supplierTransaction = (SqlTransaction)await supplierConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            await using (var supplierInsert = new SqlCommand("INSERT dbo.Suppliers(SupplierCode,SupplierName,IsActive,CreatedAt) OUTPUT INSERTED.SupplierId VALUES(@code,@name,1,SYSUTCDATETIME())", supplierConnection, supplierTransaction))
            {
                supplierInsert.Parameters.AddWithValue("@code", $"INT-{Guid.NewGuid():N}"[..20]);
                supplierInsert.Parameters.AddWithValue("@name", "مورد اختبار تكامل الأساس المالي");
                supplierId = Convert.ToInt32(await supplierInsert.ExecuteScalarAsync(CancellationToken.None));
            }
            await supplierTransaction.CommitAsync();
        }

        var supplierOperationId = Guid.NewGuid();
        var supplierReference = $"INTEGRATED-ASSET-{Guid.NewGuid():N}";
        await using (var invoiceConnection = new SqlConnection(connectionString))
        {
            await invoiceConnection.OpenAsync();
            await using var invoiceTransaction = (SqlTransaction)await invoiceConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            var options = Options.Create(new DatabaseOptions { ConnectionString = connectionString });
            var operationalConnections = new OperationalSqlConnectionFactory(options);
            var coordinator = new SupplierFinancialWorkflowCoordinator(
                operationalConnections,
                new SupplierFinancialRuntime(),
                new Es7OperationalAudit(NullLogger<Es7OperationalAudit>.Instance));
            var user = new CurrentUserDto(1, "live-integrated-proof", "Live Integrated Proof", "System Administrator", true, null);
            var invoice = await coordinator.CreateInvoiceAsync(new CreateSupplierInvoiceRequestDto(
                supplierId,
                supplierReference,
                new DateOnly(2026, 12, 6),
                new DateOnly(2027, 1, 6),
                246.80m,
                "Integrated fixed asset invoice proof",
                supplierOperationId,
                "YER",
                null,
                new[]
                {
                    new CreateSupplierInvoiceLineRequestDto(null, 2m, 123.40m, null, "ماكينة اختبار تكامل", "FixedAsset", null, "ماكينات", null, 2m, 2m)
                }), user, "integrated-financial-live-proof", CancellationToken.None);
            supplierInvoiceId = invoice.SupplierInvoiceId;
            supplierInvoiceEventId = invoice.AccountingEventId;
            await invoiceTransaction.CommitAsync();
        }

        await using (var lineConnection = new SqlConnection(connectionString))
        {
            await lineConnection.OpenAsync();
            await using var lineTransaction = (SqlTransaction)await lineConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            await using var lineCommand = new SqlCommand("SELECT TOP 1 SupplierInvoiceLineId FROM dbo.SupplierInvoiceLines WHERE SupplierInvoiceId=@invoiceId AND ItemType=N'FixedAsset'", lineConnection, lineTransaction);
            lineCommand.Parameters.AddWithValue("@invoiceId", supplierInvoiceId);
            supplierInvoiceLineId = Convert.ToInt64(await lineCommand.ExecuteScalarAsync(CancellationToken.None));
            await lineTransaction.RollbackAsync();
        }

        long dailyEventId;
        long advanceEventId;
        await using (var employeeConnection = new SqlConnection(connectionString))
        {
            await employeeConnection.OpenAsync();
            await using var employeeTransaction = (SqlTransaction)await employeeConnection.BeginTransactionAsync(IsolationLevel.Serializable);
            var employeeId = await ScalarIntAsync(employeeConnection, employeeTransaction,
                "SELECT TOP 1 EmployeeID FROM dbo.Employees WHERE IsActive=1 ORDER BY EmployeeID");
            if (employeeId <= 0)
            {
                await using var employeeInsert = new SqlCommand("""
                    INSERT dbo.Employees(EmployeeCode,EmployeeName,FullName,HireDate,Status,DepartmentId,BasicSalary,PieceWageRate,OvertimeHourlyRate,IsActive,SalaryType,FixedSalary,CreatedAt)
                    OUTPUT INSERTED.EmployeeID
                    VALUES(@code,@name,@name,SYSUTCDATETIME(),N'Active',1,100,0,0,1,N'BasicSalary',100,SYSUTCDATETIME());
                    """, employeeConnection, employeeTransaction);
                employeeInsert.Parameters.AddWithValue("@code", $"INT-{Guid.NewGuid():N}"[..20]);
                employeeInsert.Parameters.AddWithValue("@name", "موظف اختبار تكامل الأساس المالي");
                employeeId = Convert.ToInt32(await employeeInsert.ExecuteScalarAsync(CancellationToken.None));
            }

            var employeeRuntime = new EmployeeAccrualRuntime();
            dailyEventId = await employeeRuntime.PostDailyExpenseAsync(employeeConnection, employeeTransaction, employeeId,
                new DateOnly(2026, 12, 6), 10m, 1, Guid.NewGuid(), $"INT-EXP-{Guid.NewGuid():N}", "integrated-live-proof", CancellationToken.None);
            advanceEventId = await employeeRuntime.PostAdvanceAsync(employeeConnection, employeeTransaction, employeeId,
                new DateOnly(2026, 12, 6), 5m, 1, Guid.NewGuid(), $"INT-ADV-{Guid.NewGuid():N}", "integrated-live-proof", CancellationToken.None);
            await employeeTransaction.CommitAsync();
        }

        await using (var reversalConnection = new SqlConnection(connectionString))
        {
            await reversalConnection.OpenAsync();
            await using var reversalTransaction = (SqlTransaction)await reversalConnection.BeginTransactionAsync(IsolationLevel.Serializable);

            foreach (var expense in expenseRows)
                await EnterpriseExpenseRuntime.ReverseAsync(reversalConnection, reversalTransaction, expense.EnterpriseExpenseId,
                    new ReverseEnterpriseExpenseDto(Guid.NewGuid(), "integrated live proof reversal"), "integrated-live-proof", CancellationToken.None);

            await FoundationPostingGateway.ReverseAsync(reversalConnection, reversalTransaction, supplierInvoiceEventId,
                Guid.NewGuid(), $"INT-ASSET-R-{Guid.NewGuid():N}", "integrated fixed asset invoice reversal", "integrated-live-proof", CancellationToken.None);

            await FoundationPostingGateway.ReverseAsync(reversalConnection, reversalTransaction, dailyEventId,
                Guid.NewGuid(), $"INT-EXP-R-{Guid.NewGuid():N}", "integrated employee expense reversal", "integrated-live-proof", CancellationToken.None);
            await FoundationPostingGateway.ReverseAsync(reversalConnection, reversalTransaction, advanceEventId,
                Guid.NewGuid(), $"INT-ADV-R-{Guid.NewGuid():N}", "integrated employee advance reversal", "integrated-live-proof", CancellationToken.None);

            await new CashCapitalFundingRuntime().ReverseAsync(reversalConnection, reversalTransaction,
                new ReverseCashCapitalFundingRequestDto(fundingId, Guid.NewGuid(), "integrated capital funding reversal"),
                "integrated-live-proof", CancellationToken.None);

            Assert.Equal(baseline, await ReadCashBalanceAsync(reversalConnection, reversalTransaction, 1));
            await reversalTransaction.CommitAsync();
        }

        Assert.True(fundingId > 0);
        Assert.True(supplierInvoiceId > 0);
        Assert.True(supplierInvoiceLineId > 0);
        Assert.True(supplierInvoiceEventId > 0);
        Assert.True(dailyEventId > 0);
        Assert.True(advanceEventId > 0);
    }

    private static async Task<int> ScalarIntAsync(SqlConnection connection, SqlTransaction transaction, string sql)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    [Fact]
    public async Task LiveIntegrationCleanup_ReversesActiveTestOperationsOfficially()
    {
        var connectionString = GetConnectionString();
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable);
        try
        {
            var capitalFundingIds = new List<long>();
            await using (var capitalReader = new SqlCommand("SELECT CapitalFundingTransactionId FROM dbo.CapitalFundingTransactions WHERE Status=N'Posted'", connection, transaction))
            await using (var reader = await capitalReader.ExecuteReaderAsync(CancellationToken.None))
            {
                while (await reader.ReadAsync(CancellationToken.None)) capitalFundingIds.Add(reader.GetInt64(0));
            }

            var capitalRuntime = new CashCapitalFundingRuntime();
            foreach (var fundingId in capitalFundingIds)
                await capitalRuntime.ReverseAsync(connection, transaction,
                    new ReverseCashCapitalFundingRequestDto(fundingId, Guid.NewGuid(), "Cleanup integrated test capital funding"),
                    "live-integration-cleanup", CancellationToken.None);

            var enterpriseIds = new List<long>();
            await using (var enterpriseReader = new SqlCommand("SELECT EnterpriseExpenseId FROM dbo.EnterpriseExpenses WHERE Status=N'Posted'", connection, transaction))
            await using (var reader = await enterpriseReader.ExecuteReaderAsync(CancellationToken.None))
            {
                while (await reader.ReadAsync(CancellationToken.None)) enterpriseIds.Add(reader.GetInt64(0));
            }

            foreach (var expenseId in enterpriseIds)
                await EnterpriseExpenseRuntime.ReverseAsync(connection, transaction, expenseId,
                    new ReverseEnterpriseExpenseDto(Guid.NewGuid(), "Cleanup integrated test enterprise expense"),
                    "live-integration-cleanup", CancellationToken.None);

            var supplierInvoiceIds = new List<int>();
            await using (var supplierReader = new SqlCommand("SELECT si.SupplierInvoiceId FROM dbo.SupplierFinancialInvoices si INNER JOIN dbo.FixedAssets fa ON fa.SupplierInvoiceId=si.SupplierInvoiceId INNER JOIN dbo.AccountingEvents ae ON ae.AccountingEventId=si.AccountingEventId WHERE fa.Status=N'Active' AND si.Status=N'Posted' AND ae.Status=N'Posted'", connection, transaction))
            await using (var reader = await supplierReader.ExecuteReaderAsync(CancellationToken.None))
            {
                while (await reader.ReadAsync(CancellationToken.None)) supplierInvoiceIds.Add(reader.GetInt32(0));
            }

            var supplierRuntime = new SupplierFinancialRuntime();
            foreach (var invoiceId in supplierInvoiceIds.Distinct())
                await supplierRuntime.ReverseInvoiceAsync(connection, transaction, invoiceId, Guid.NewGuid(), $"INT-ASSET-CLEAN-{Guid.NewGuid():N}", "Cleanup integrated test fixed asset invoice", "live-integration-cleanup", CancellationToken.None);

            await using (var reconcileAssets = new SqlCommand("UPDATE fa SET Status=N'Reversed',ReversedAt=COALESCE(fa.ReversedAt,SYSUTCDATETIME()),ReversalReason=COALESCE(fa.ReversalReason,N'Cleanup integrated test fixed asset invoice') FROM dbo.FixedAssets fa INNER JOIN dbo.SupplierFinancialInvoices si ON si.SupplierInvoiceId=fa.SupplierInvoiceId LEFT JOIN dbo.AccountingEvents ae ON ae.AccountingEventId=si.AccountingEventId WHERE fa.Status=N'Active' AND (si.Status=N'Reversed' OR ae.Status=N'Reversed' OR fa.ReversalAccountingEventId IS NOT NULL)", connection, transaction))
            {
                await reconcileAssets.ExecuteNonQueryAsync(CancellationToken.None);
            }

            Assert.Equal(0, await CountSqlAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.CapitalFundingTransactions WHERE Status=N'Posted'"));
            Assert.Equal(0, await CountSqlAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.EnterpriseExpenses WHERE Status=N'Posted'"));
            Assert.Equal(0, await CountSqlAsync(connection, transaction,
                "SELECT COUNT(*) FROM dbo.FixedAssets WHERE Status=N'Active'"));
            await transaction.CommitAsync();
        }
        catch
        {
            await transaction.RollbackAsync();
            throw;
        }
    }

    private static async Task<long> ScalarCapitalFundingIdAsync(SqlConnection connection, SqlTransaction transaction, Guid sourceOperationId)
    {
        await using var command = new SqlCommand("SELECT CapitalFundingTransactionId FROM dbo.CapitalFundingTransactions WHERE SourceOperationId=@source", connection, transaction);
        command.Parameters.AddWithValue("@source", sourceOperationId);
        return Convert.ToInt64(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<decimal> ReadCashBalanceAsync(SqlConnection connection, SqlTransaction transaction, int cashAccountId)
    {
        await using var command = new SqlCommand("SELECT COALESCE(SUM(CASE CashDirection WHEN 1 THEN Amount WHEN 2 THEN -Amount ELSE 0 END),0) FROM dbo.CashMovements WHERE CashAccountId=@id", connection, transaction);
        command.Parameters.AddWithValue("@id", cashAccountId);
        return Convert.ToDecimal(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, Guid batch)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@batch", batch);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountAsync(SqlConnection connection, SqlTransaction transaction, string sql, long eventId, decimal amount)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@eventId", eventId);
        var parameter = command.Parameters.Add("@amount", SqlDbType.Decimal); parameter.Precision = 18; parameter.Scale = 2; parameter.Value = amount;
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<int> CountSqlAsync(SqlConnection connection, SqlTransaction transaction, string sql)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        return Convert.ToInt32(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<decimal> ScalarDecimalAsync(SqlConnection connection, SqlTransaction transaction, string sql, long eventId)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@eventId", eventId);
        return Convert.ToDecimal(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static async Task<DateTime> ScalarDateTimeAsync(SqlConnection connection, SqlTransaction transaction, string sql, long id)
    {
        await using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@id", id);
        return Convert.ToDateTime(await command.ExecuteScalarAsync(CancellationToken.None));
    }

    private static string GetConnectionString()
    {
        var value = Environment.GetEnvironmentVariable("Lumar__ConnectionString")
            ?? "Server=YASIN-YASIN\\SQLEXPRESS;Database=LUMAR_ERP_ES_VALIDATION_R3;Integrated Security=True;TrustServerCertificate=True;MultipleActiveResultSets=True";
        var builder = new SqlConnectionStringBuilder(value);
        if (!string.Equals(builder.InitialCatalog, "LUMAR_ERP_ES_VALIDATION_R3", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Enterprise expense tests require LUMAR_ERP_ES_VALIDATION_R3.");
        return builder.ConnectionString;
    }
}
