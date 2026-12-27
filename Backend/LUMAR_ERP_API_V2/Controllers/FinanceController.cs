using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Finance;
using LUMAR_ERP_API_V2.FinancialFoundation;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Mvc;
using System.Net.Http.Headers;

namespace LUMAR_ERP_API_V2.Controllers;

[ApiController]
[Route("finance")]
public sealed class FinanceController(
    IFinanceService finance,
    OperationalSqlConnectionFactory operationalConnections,
    IAuthenticatedUserContext userContext,
    CashCapitalFundingRuntime cashCapitalFundingRuntime,
    Es7OperationalAudit audit,
    ProtectedAreasGrantService? protectedAreasGrants = null) : ControllerBase
{
    [HttpGet("transactions")] public async Task<ActionResult<IReadOnlyList<FinancialTransactionDto>>> GetTransactions(CancellationToken ct) => Ok(await finance.GetTransactionsAsync(ct));
    [HttpGet("journal-entries")] public async Task<ActionResult<IReadOnlyList<JournalEntryDto>>> GetJournals(CancellationToken ct) => Ok(await finance.GetJournalEntriesAsync(ct));
    [HttpGet("journal-entries/{id:int}")] public async Task<ActionResult<JournalEntryDto>> GetJournal(int id, CancellationToken ct) { if (id <= 0) return BadRequest("Journal entry id must be positive."); var item = await finance.GetJournalEntryAsync(id, ct); return item is null ? NotFound() : Ok(item); }
    [HttpGet("journal-entries/{id:int}/lines")] public async Task<ActionResult<IReadOnlyList<JournalEntryLineDto>>> GetJournalLines(int id, CancellationToken ct) { if (id <= 0) return BadRequest("Journal entry id must be positive."); if (await finance.GetJournalEntryAsync(id, ct) is null) return NotFound(); return Ok(await finance.GetJournalLinesAsync(id, ct)); }
    [HttpGet("ledger-accounts")] public async Task<ActionResult<IReadOnlyList<LedgerAccountDto>>> GetLedgerAccounts(CancellationToken ct) => Ok(await finance.GetLedgerAccountsAsync(ct));
    [HttpGet("ledger-accounts/{id:int}")] public async Task<ActionResult<LedgerAccountDto>> GetLedgerAccountDetails(int id, CancellationToken ct) { if (id <= 0) return BadRequest("Ledger account id must be positive."); var item = await finance.GetLedgerAccountAsync(id, ct); return item is null ? NotFound() : Ok(item); }
    [HttpGet("ledger-accounts/{id:int}/lines")] public async Task<ActionResult<IReadOnlyList<JournalEntryLineDto>>> GetLedgerAccountLines(int id, CancellationToken ct) { if (id <= 0) return BadRequest("Ledger account id must be positive."); if (await finance.GetLedgerAccountAsync(id, ct) is null) return NotFound(); return Ok(await finance.GetLedgerAccountLinesAsync(id, ct)); }
    [HttpGet("cash-accounts")] public async Task<ActionResult<IReadOnlyList<CashAccountDto>>> GetCashAccounts(CancellationToken ct) => Ok(await finance.GetCashAccountsAsync(ct));
    [HttpGet("cash-movements")] public async Task<ActionResult<IReadOnlyList<CashMovementDto>>> GetCashMovements(CancellationToken ct) => Ok(await finance.GetCashMovementsAsync(ct));
    [HttpGet("enterprise-expenses")]
    public async Task<ActionResult<IReadOnlyList<EnterpriseExpenseSummaryDto>>> GetEnterpriseExpenses([FromQuery] int? year, [FromQuery] int? month, CancellationToken ct)
        => Ok(await finance.GetEnterpriseExpensesAsync(year, month, ct));

    [HttpPost("enterprise-expenses")]
    public async Task<ActionResult<EnterpriseExpenseBatchResultDto>> CreateEnterpriseExpenses([FromBody] CreateEnterpriseExpenseBatchDto request, CancellationToken ct)
    {
        var user = await userContext.GetCurrentUserAsync(ct);
        if (user is null) return Unauthorized();
        if (!IsSystemAdministrator(user.Role)) return StatusCode(StatusCodes.Status403Forbidden, "مصروفات المنشأة مقيدة بصلاحية مسؤول النظام.");
        if (request.CashAccountId <= 0 || request.BatchOperationId == Guid.Empty || request.Lines is not { Count: > 0 })
            return BadRequest("بيانات مصروفات المنشأة غير مكتملة.");

        await using var connection = operationalConnections.Create();
        await connection.OpenAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            var runtime = new EnterpriseExpenseRuntime();
            var result = await runtime.CreateBatchAsync(connection, (Microsoft.Data.SqlClient.SqlTransaction)transaction, request, user.Username ?? "system", ct);
            await transaction.CommitAsync(ct);
            audit.Record(user, "EnterpriseExpense.CreateBatch", request.BatchOperationId, result.Expenses.Count, ControllerContext.HttpContext?.TraceIdentifier ?? "unbound");
            return StatusCode(StatusCodes.Status201Created, result);
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    [HttpPut("enterprise-expenses/{id:long}")]
    public async Task<ActionResult> EditEnterpriseExpense(long id, [FromBody] EditEnterpriseExpenseDto request, CancellationToken ct)
    {
        var user = await userContext.GetCurrentUserAsync(ct);
        if (user is null) return Unauthorized();
        if (!IsSystemAdministrator(user.Role)) return StatusCode(StatusCodes.Status403Forbidden, "تعديل مصروفات المنشأة مقيد بصلاحية مسؤول النظام.");

        await using var connection = operationalConnections.Create();
        await connection.OpenAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            await EnterpriseExpenseRuntime.EditAsync(connection, (Microsoft.Data.SqlClient.SqlTransaction)transaction, id, request, user.Username ?? "system", ct);
            await transaction.CommitAsync(ct);
            audit.Record(user, "EnterpriseExpense.Edit", Guid.NewGuid(), id, ControllerContext.HttpContext?.TraceIdentifier ?? "unbound");
            return Ok();
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    [HttpPost("enterprise-expenses/{id:long}/reverse")]
    public async Task<ActionResult> ReverseEnterpriseExpense(long id, [FromBody] ReverseEnterpriseExpenseDto request, CancellationToken ct)
    {
        var user = await userContext.GetCurrentUserAsync(ct);
        if (user is null) return Unauthorized();
        if (!IsSystemAdministrator(user.Role)) return StatusCode(StatusCodes.Status403Forbidden, "عكس مصروفات المنشأة مقيد بصلاحية مسؤول النظام.");

        await using var connection = operationalConnections.Create();
        await connection.OpenAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            await EnterpriseExpenseRuntime.ReverseAsync(connection, (Microsoft.Data.SqlClient.SqlTransaction)transaction, id, request, user.Username ?? "system", ct);
            await transaction.CommitAsync(ct);
            audit.Record(user, "EnterpriseExpense.Reverse", request.SourceOperationId, id, ControllerContext.HttpContext?.TraceIdentifier ?? "unbound");
            return Ok();
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    [HttpGet("fixed-assets")]
    public async Task<ActionResult<IReadOnlyList<FixedAssetDto>>> GetFixedAssets(CancellationToken ct) => Ok(await finance.GetFixedAssetsAsync(ct));
    [HttpGet("customers/{id:int}/ledger")] public async Task<ActionResult<IReadOnlyList<CustomerLedgerEntryDto>>> GetCustomerLedger(int id, CancellationToken ct) { if (id <= 0) return BadRequest("Customer id must be positive."); return Ok(await finance.GetCustomerLedgerAsync(id, ct)); }
    [HttpGet("suppliers/{id:int}/ledger")] public async Task<ActionResult<IReadOnlyList<SupplierLedgerEntryDto>>> GetSupplierLedger(int id, CancellationToken ct) { if (id <= 0) return BadRequest("Supplier id must be positive."); return Ok(await finance.GetSupplierLedgerAsync(id, ct)); }
    [HttpGet("supplier-payments")] public async Task<ActionResult<IReadOnlyList<SupplierPaymentDto>>> GetSupplierPayments(CancellationToken ct) => Ok(await finance.GetSupplierPaymentsAsync(ct));
    [HttpGet("supplier-invoices")] public async Task<ActionResult<IReadOnlyList<SupplierInvoiceDto>>> GetSupplierInvoices(CancellationToken ct) => Ok(await finance.GetSupplierInvoicesAsync(ct));
    [HttpGet("reconciliation")] public async Task<ActionResult<FinancialReconciliationDto>> GetReconciliation(CancellationToken ct) => Ok(await finance.GetReconciliationAsync(ct));
    [HttpGet("dashboard")] public async Task<ActionResult<FinancialDashboardDto>> GetDashboard(CancellationToken ct) => Ok(await finance.GetDashboardAsync(ct));
    [HttpGet("cash-reconciliation")] public async Task<ActionResult<CashReconciliationDto>> GetCashReconciliation(CancellationToken ct) => Ok(await finance.GetCashReconciliationAsync(ct));
    [HttpGet("statements")] public async Task<ActionResult<FinancialStatementsDto>> GetStatements(CancellationToken ct) => Ok(await finance.GetFinancialStatementsAsync(ct));
    [HttpPost("cash-capital-funding")]
    public async Task<ActionResult<CashCapitalFundingResultDto>> FundCashCapital([FromBody] CreateCashCapitalFundingRequestDto request, CancellationToken ct)
    {
        if (request.CashAccountId <= 0 || request.Amount <= 0 || request.FundingDate == default || string.IsNullOrWhiteSpace(request.ReferenceNumber) || request.SourceOperationId == Guid.Empty)
            return BadRequest("بيانات تمويل رأس المال النقدي غير مكتملة.");

        var user = await userContext.GetCurrentUserAsync(ct);
        if (user is null)
            return Unauthorized();
        if (!HasCapitalFundingGrant(user.UserId))
            return StatusCode(StatusCodes.Status403Forbidden, "يلزم تفويض المناطق الحساسة لتمويل الصندوق.");

        await using var connection = operationalConnections.Create();
        await connection.OpenAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            var result = await cashCapitalFundingRuntime.FundAsync(connection, (Microsoft.Data.SqlClient.SqlTransaction)transaction, request, user.Username ?? "system", ct);
            await transaction.CommitAsync(ct);
            audit.Record(user, "CashCapitalFunding.Create", request.SourceOperationId, result.CapitalFundingTransactionId, ControllerContext.HttpContext?.TraceIdentifier ?? "unbound");
            return StatusCode(StatusCodes.Status201Created, result);
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    [HttpPost("cash-capital-funding/reverse")]
    public async Task<ActionResult<ReverseCashCapitalFundingResultDto>> ReverseCashCapitalFunding([FromBody] ReverseCashCapitalFundingRequestDto request, CancellationToken ct)
    {
        if (request.CapitalFundingTransactionId <= 0 || request.SourceOperationId == Guid.Empty || string.IsNullOrWhiteSpace(request.Reason))
            return BadRequest("بيانات عكس تمويل رأس المال غير مكتملة.");

        var user = await userContext.GetCurrentUserAsync(ct);
        if (user is null)
            return Unauthorized();
        if (!HasCapitalFundingGrant(user.UserId))
            return StatusCode(StatusCodes.Status403Forbidden, "يلزم تفويض المناطق الحساسة لعكس تمويل الصندوق.");

        await using var connection = operationalConnections.Create();
        await connection.OpenAsync(ct);
        await using var transaction = await connection.BeginTransactionAsync(ct);
        try
        {
            var result = await cashCapitalFundingRuntime.ReverseAsync(connection, (Microsoft.Data.SqlClient.SqlTransaction)transaction, request, user.Username ?? "system", ct);
            await transaction.CommitAsync(ct);
            audit.Record(user, "CashCapitalFunding.Reverse", request.SourceOperationId, result.CapitalFundingTransactionId, ControllerContext.HttpContext?.TraceIdentifier ?? "unbound");
            return Ok(result);
        }
        catch
        {
            await transaction.RollbackAsync(ct);
            throw;
        }
    }

    [HttpPost] [HttpPut("{id:int}")] [HttpDelete("{id:int}")] [ProducesResponseType(StatusCodes.Status405MethodNotAllowed)] public IActionResult WriteDisabled() => StatusCode(StatusCodes.Status405MethodNotAllowed, "Finance writes are disabled outside approved financial operations.");

    internal bool HasCapitalFundingGrant(int userId)
    {
        var request = ControllerContext.HttpContext?.Request;
        return protectedAreasGrants is not null
            && request is not null
            && AuthenticationHeaderValue.TryParse(request.Headers.Authorization.ToString(), out var authorization)
            && string.Equals(authorization.Scheme, "Bearer", StringComparison.OrdinalIgnoreCase)
            && !string.IsNullOrWhiteSpace(authorization.Parameter)
            && protectedAreasGrants.IsValid(userId, authorization.Parameter, request.Headers[ProtectedAreasGrantService.HeaderName].ToString());
    }

    private static bool IsSystemAdministrator(string? role)
    {
        var normalized = string.Join(' ', (role ?? string.Empty).Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries));
        return string.Equals(normalized, "System Administrator", StringComparison.OrdinalIgnoreCase);
    }
}