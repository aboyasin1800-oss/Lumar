using System.Globalization;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Reflection;
using System.Text.Json;
using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Configuration;
using LUMAR_ERP_API_V2.Controllers;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Employees;
using LUMAR_ERP_API_V2.DTOs.Payroll;
using LUMAR_ERP_API_V2.DTOs.Production;
using LUMAR_ERP_API_V2.Repositories;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using Xunit;
using Xunit.Abstractions;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class EmployeeFinancialSelfReadTests(ITestOutputHelper output)
{
    private const string Route = "/employees/me/financial-transactions";
    private const string AuditConnection = "LUMAR_EMPLOYEE_SELF_READ_AUDIT_CONNECTION";
    private const string AuditEmployeeId = "LUMAR_EMPLOYEE_SELF_READ_AUDIT_EMPLOYEE_ID";
    private const string AuditDatabase = "LUMAR_ERP_ES_VALIDATION_R3";
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    [Fact]
    public async Task Self_read_requires_employee_session_and_ignores_other_employee_ids()
    {
        EmployeeSelfFinancialTransactionDto[] own =
        [
            new(30, "SalariedEmployeeDailyExpense", 50m, new DateOnly(2026, 12, 2), null, "Posted"),
            new(20, "PieceWorkerDailyExpense", 60m, new DateOnly(2026, 12, 2), "EXP-20", "Posted"),
            new(10, "Advance", 100m, new DateOnly(2026, 12, 1), "ADV-10", "Reversed")
        ];
        var readIds = new List<int>();
        var employees = Stub<IEmployeeService>((method, args) =>
        {
            Assert.Equal(nameof(IEmployeeService.GetSelfFinancialTransactionsAsync), method);
            var id = Assert.IsType<int>(args[0]);
            readIds.Add(id);
            return Task.FromResult<IReadOnlyList<EmployeeSelfFinancialTransactionDto>>(id switch
            {
                7 => own,
                9 => [new(99, "Advance", 999m, new DateOnly(2026, 12, 2), "OTHER-EMPLOYEE", "Posted")],
                _ => []
            });
        });

        await using var app = await StartHostAsync(employees, 7);
        using var client = new HttpClient { BaseAddress = new Uri(Assert.Single(app.Urls)) };
        foreach (var (bearer, status) in new (string?, HttpStatusCode)[]
        {
            (null, HttpStatusCode.Unauthorized), ("invalid-fixture", HttpStatusCode.Unauthorized),
            ("fixture-admin", HttpStatusCode.Forbidden), ("fixture-unmapped", HttpStatusCode.Forbidden)
        })
        {
            client.DefaultRequestHeaders.Authorization = bearer is null ? null : new AuthenticationHeaderValue("Bearer", bearer);
            using var rejected = await client.GetAsync(Route);
            Assert.Equal(status, rejected.StatusCode);
        }
        Assert.Empty(readIds);

        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", "fixture-employee");
        using var response = await client.GetAsync(Route + "?employeeId=9");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.True(response.Headers.CacheControl?.NoStore == true);
        var json = await response.Content.ReadAsStringAsync();
        Assert.Equal(own.AsEnumerable(), JsonSerializer.Deserialize<EmployeeSelfFinancialTransactionDto[]>(json, JsonOptions)!);
        using var document = JsonDocument.Parse(json);
        Assert.Equal(new[] { "amount", "effectiveDate", "employeeLedgerEntryId", "entryType", "referenceNumber", "status" },
            document.RootElement[0].EnumerateObject().Select(property => property.Name).OrderBy(name => name, StringComparer.Ordinal));
        using var otherEmployee = await client.GetAsync("/employees/9/ledger");
        Assert.Equal(HttpStatusCode.Forbidden, otherEmployee.StatusCode);

        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", "fixture-empty");
        Assert.Empty(await ReadAsync<EmployeeSelfFinancialTransactionDto[]>(client, Route));
        Assert.Equal(new[] { 7, 11 }, readIds);
    }

    [R3ReadAudit]
    public async Task R3_ledger_read_matches_official_sources_and_does_not_change_finances()
    {
        var connectionString = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable(AuditConnection));
        Assert.Equal(@"YASIN-YASIN\SQLEXPRESS", connectionString.DataSource, ignoreCase: true);
        Assert.Equal(AuditDatabase, connectionString.InitialCatalog);
        var employeeId = int.Parse(Environment.GetEnvironmentVariable(AuditEmployeeId)!, CultureInfo.InvariantCulture);
        Assert.True(employeeId > 0);
        var readOnly = new ReadOnlySqlConnectionFactory(Options.Create(new DatabaseOptions { ConnectionString = connectionString.ConnectionString }));
        await using var connection = readOnly.Create();
        await connection.OpenAsync();
        await using var guard = new SqlCommand("SELECT DB_NAME()", connection);
        Assert.Equal(AuditDatabase, await guard.ExecuteScalarAsync());

        await VerifyQuerySelectionAndOrderAsync(connection);
        var expected = await ReadOfficialTransactionsAsync(connection, employeeId);
        Assert.NotEmpty(expected);
        var before = await ReadFinancialStateAsync(connection, employeeId);
        var employees = new EmployeeService(new EmployeeRepository(readOnly, UnconfiguredOperationalFactory()));
        await using var app = await StartHostAsync(employees, employeeId);
        using var client = new HttpClient { BaseAddress = new Uri(Assert.Single(app.Urls)) };
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", "fixture-employee");
        var summary = await ReadAsync<EmployeeSelfFinancialSummaryDto>(client, "/employees/me/financial-summary");
        Assert.Equal(employeeId, summary.EmployeeId);
        var draws = await ReadAsync<EmployeeDrawDto[]>(client, "/employees/me/draws");
        var settlements = await ReadAsync<PayrollSettlementDto[]>(client, "/employees/me/settlements");
        var production = await ReadAsync<TrackingEventDto[]>(client, "/employees/me/production");
        var wages = await ReadAsync<PieceWageRecordDto[]>(client, "/employees/me/piece-wages");

        var actual = await ReadAsync<EmployeeSelfFinancialTransactionDto[]>(client, Route);
        Assert.Equal(expected.AsEnumerable(), actual);
        Assert.Equal(expected.AsEnumerable(), await ReadAsync<EmployeeSelfFinancialTransactionDto[]>(client, Route));
        Assert.Equal(summary, await ReadAsync<EmployeeSelfFinancialSummaryDto>(client, "/employees/me/financial-summary"));
        Assert.Equal(draws.AsEnumerable(), await ReadAsync<EmployeeDrawDto[]>(client, "/employees/me/draws"));
        Assert.Equal(settlements.AsEnumerable(), await ReadAsync<PayrollSettlementDto[]>(client, "/employees/me/settlements"));
        Assert.Equal(production.AsEnumerable(), await ReadAsync<TrackingEventDto[]>(client, "/employees/me/production"));
        Assert.Equal(wages.AsEnumerable(), await ReadAsync<PieceWageRecordDto[]>(client, "/employees/me/piece-wages"));
        Assert.Equal(before, await ReadFinancialStateAsync(connection, employeeId));

        output.WriteLine($"Deductions={summary.DeductionsAmount}; RemainingWages={summary.RemainingWages}; FinancialStateBeforeEqualsAfter=True; State={before}");
        output.WriteLine(JsonSerializer.Serialize(actual.Select(row => row with
        {
            EmployeeLedgerEntryId = 0,
            ReferenceNumber = row.ReferenceNumber is null ? null : "REDACTED"
        }), JsonOptions));
    }

    private static async Task VerifyQuerySelectionAndOrderAsync(SqlConnection connection)
    {
        const string fixture = """
            WITH FixtureLedger (EmployeeLedgerEntryId, EmployeeId, EntryType, Amount, EffectiveDate, ReferenceNumber, Status, BalanceEffect) AS (
                SELECT ledgerId, employeeId, entryType, amount, CONVERT(date, operationDay), referenceNumber, status, balanceEffect
                FROM (VALUES
                    (10, 7, N'Advance', 100.00, '20261201', N'ADV-10', N'Reversed', -100.00),
                    (20, 7, N'PieceWorkerDailyExpense', 60.00, '20261202', N'EXP-20', N'Posted', -60.00),
                    (30, 7, N'SalariedEmployeeDailyExpense', 50.00, '20261202', NULL, N'Posted', 0.00),
                    (40, 9, N'Advance', 999.00, '20261203', N'OTHER', N'Posted', -999.00),
                    (50, 7, N'EmployeePayment', 20.00, '20261203', N'PAY', N'Posted', -20.00),
                    (60, 7, N'Reversal', 100.00, '20261203', N'REV', N'Posted', 100.00)
                ) AS rows(ledgerId, employeeId, entryType, amount, operationDay, referenceNumber, status, balanceEffect)
            )
            """;
        await using var command = new SqlCommand(fixture + "\n" + EmployeeRepository.SelfFinancialTransactionsSql.Replace("dbo.EmployeeLedgerEntries", "FixtureLedger", StringComparison.Ordinal), connection);
        command.Parameters.AddWithValue("@id", 7);
        var rows = new List<(int Id, string Type, decimal Amount)>();
        await using var reader = await command.ExecuteReaderAsync();
        while (await reader.ReadAsync()) rows.Add((reader.GetInt32(0), reader.GetString(1), reader.GetDecimal(2)));
        Assert.Equal(new[] { (30, "SalariedEmployeeDailyExpense", 50m), (20, "PieceWorkerDailyExpense", 60m), (10, "Advance", 100m) }, rows);
    }

    private static async Task<EmployeeSelfFinancialTransactionDto[]> ReadOfficialTransactionsAsync(SqlConnection connection, int employeeId)
    {
        const string sql = """
            SELECT ledger.EmployeeLedgerEntryId, ledger.EntryType, COALESCE(advance.Amount, expense.Amount),
                   COALESCE(advance.AdvanceDate, expense.ExpenseDate), ledger.ReferenceNumber, ledger.Status
            FROM dbo.EmployeeLedgerEntries AS ledger
            LEFT JOIN dbo.EmployeeAdvances AS advance ON ledger.EntryType = N'Advance' AND advance.EmployeeAdvanceId = ledger.SourceId AND advance.EmployeeId = ledger.EmployeeId
            LEFT JOIN dbo.EmployeeDailyExpenses AS expense ON ledger.EntryType IN (N'PieceWorkerDailyExpense', N'SalariedEmployeeDailyExpense') AND expense.EmployeeDailyExpenseId = ledger.SourceId AND expense.EmployeeId = ledger.EmployeeId
            WHERE ledger.EmployeeId = @id AND ledger.SourceType = N'EmployeeAccrualSource'
              AND (advance.EmployeeAdvanceId IS NOT NULL OR expense.EmployeeDailyExpenseId IS NOT NULL)
            ORDER BY COALESCE(advance.AdvanceDate, expense.ExpenseDate) DESC, ledger.EmployeeLedgerEntryId DESC;
            """;
        await using var command = new SqlCommand(sql, connection);
        command.Parameters.AddWithValue("@id", employeeId);
        var rows = new List<EmployeeSelfFinancialTransactionDto>();
        await using var reader = await command.ExecuteReaderAsync();
        while (await reader.ReadAsync())
            rows.Add(new(reader.GetInt64(0), reader.GetString(1), reader.GetDecimal(2), DateOnly.FromDateTime(reader.GetDateTime(3)), reader.IsDBNull(4) ? null : reader.GetString(4), reader.GetString(5)));
        return rows.ToArray();
    }

    private static async Task<(long Ledger, long AccountingEvents, long CashMovements, decimal Balance)> ReadFinancialStateAsync(SqlConnection connection, int employeeId)
    {
        const string sql = """
            WITH OwnEntries AS (SELECT EmployeeLedgerEntryId, BalanceEffect, Status FROM dbo.EmployeeLedgerEntries WHERE EmployeeId = @id),
            OwnEvents AS (SELECT event.AccountingEventId FROM dbo.AccountingEvents AS event JOIN OwnEntries AS ledger ON ledger.EmployeeLedgerEntryId = event.SourceId WHERE event.SourceType = N'EmployeeLedgerEntry')
            SELECT (SELECT COUNT_BIG(*) FROM OwnEntries), (SELECT COUNT_BIG(*) FROM OwnEvents),
                   (SELECT COUNT_BIG(*) FROM dbo.CashMovements AS movement JOIN OwnEvents AS event ON event.AccountingEventId = movement.AccountingEventId),
                   (SELECT COALESCE(SUM(BalanceEffect), 0) FROM OwnEntries WHERE Status = N'Posted');
            """;
        await using var command = new SqlCommand(sql, connection);
        command.Parameters.AddWithValue("@id", employeeId);
        await using var reader = await command.ExecuteReaderAsync();
        Assert.True(await reader.ReadAsync());
        return (reader.GetInt64(0), reader.GetInt64(1), reader.GetInt64(2), reader.GetDecimal(3));
    }

    private static async Task<WebApplication> StartHostAsync(IEmployeeService employees, int employeeId)
    {
        var builder = WebApplication.CreateSlimBuilder();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        builder.Logging.ClearProviders();
        builder.Services.AddControllers().AddApplicationPart(typeof(EmployeesController).Assembly);
        builder.Services.AddHttpContextAccessor();
        builder.Services.AddSingleton(employees);
        builder.Services.AddSingleton(UnconfiguredOperationalFactory());
        builder.Services.AddScoped<IAuthenticatedUserContext, AuthenticatedUserContext>();
        builder.Services.AddSingleton(Stub<IAuthService>((method, args) =>
        {
            Assert.Equal(nameof(IAuthService.GetCurrentUserAsync), method);
            return Task.FromResult<CurrentUserDto?>((string?)args[0] switch
            {
                "fixture-employee" => new(101, "fixture", "Fixture", "Employee", true, null, "Employee", null, employeeId, null),
                "fixture-empty" => new(102, "empty", "Empty", "Employee", true, null, "Employee", null, 11, null),
                "fixture-unmapped" => new(103, "unmapped", "Unmapped", "Employee", true, null, "Employee", null, null, null),
                "fixture-admin" => new(104, "admin", "Admin", "Admin", true, null, "Admin", null, null, null),
                _ => null
            });
        }));
        var app = builder.Build();
        app.MapControllers();
        await app.StartAsync();
        return app;
    }

    private static OperationalSqlConnectionFactory UnconfiguredOperationalFactory() => new(Options.Create(new DatabaseOptions()));

    private static async Task<T> ReadAsync<T>(HttpClient client, string path) where T : class
    {
        using var response = await client.GetAsync(path);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        return Assert.IsType<T>(await response.Content.ReadFromJsonAsync<T>());
    }

    private static T Stub<T>(Func<string, object?[], object> handler) where T : class
    {
        var stub = DispatchProxy.Create<T, StrictProxy>();
        ((StrictProxy)(object)stub).Handler = handler;
        return stub;
    }

    public class StrictProxy : DispatchProxy
    {
        public Func<string, object?[], object> Handler { get; set; } = null!;

        protected override object Invoke(MethodInfo? targetMethod, object?[]? args) => Handler(targetMethod!.Name, args ?? []);
    }

    public sealed class R3ReadAuditAttribute : FactAttribute
    {
        public R3ReadAuditAttribute()
        {
            if (string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable(AuditConnection)) || string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable(AuditEmployeeId)))
                Skip = "An explicitly identified employee and an R3 read-only audit connection are required.";
        }
    }
}