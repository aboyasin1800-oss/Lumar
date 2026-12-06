using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Suppliers;
using LUMAR_ERP_API_V2.FinancialFoundation;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.Data.SqlClient;
using Microsoft.AspNetCore.Mvc;

namespace LUMAR_ERP_API_V2.Controllers;

[ApiController]
[Route("purchasing/operations")]
public sealed class SupplierFinancialOperationsController(
    ISupplierFinancialWorkflowCoordinator coordinator,
    IAuthenticatedUserContext userContext,
    Es7OperationalTestMode? testMode = null) : ControllerBase
{
    [HttpPost("invoices")]
    public async Task<ActionResult<SupplierFinancialInvoiceResult>> CreateInvoice(CreateSupplierInvoiceRequestDto request, CancellationToken cancellationToken)
    {
        if (request.SupplierId <= 0 || string.IsNullOrWhiteSpace(request.InvoiceNumber) || request.Amount <= 0 || request.SourceOperationId == Guid.Empty || request.InvoiceDate > request.DueDate || request.Lines is not { Count: > 0 })
            return BadRequest(new { message = "بيانات فاتورة المورد غير مكتملة." });

        if (request.Lines.Any(line =>
                (line.InventoryItemId is null && string.IsNullOrWhiteSpace(line.ItemDescription))
                || line.Quantity <= 0
                || line.UnitCost <= 0
                || !IsSupportedInvoiceItemType(line.ItemType)))
            return BadRequest(new { message = "بيانات سطر فاتورة المورد غير مكتملة." });

        if (request.Lines.Any(line => string.Equals(line.ItemType, "Fabric", StringComparison.OrdinalIgnoreCase) && (line.RollCount is null || line.RollCount <= 0)))
            return BadRequest(new { message = "للأصناف القماشية يجب إدخال عدد اللفات لكل بند بشكل صحيح." });

        var linesTotal = request.Lines.Sum(line => decimal.Round(line.Quantity * line.UnitCost, 6, MidpointRounding.AwayFromZero));
        if (linesTotal != request.Amount) return BadRequest(new { message = "إجمالي أسطر الفاتورة يجب أن يساوي قيمة الفاتورة." });
        var auth = await AuthorizeAsync(Es7Permission.PurchasingInvoice, cancellationToken);
        if (auth.Error is not null) return auth.Error;
        return StatusCode(StatusCodes.Status201Created, await coordinator.CreateInvoiceAsync(request, auth.User!, CorrelationId, cancellationToken));
    }

    [HttpPost("payments")]
    public async Task<ActionResult<SupplierFinancialPaymentResult>> CreatePayment(CreateSupplierPaymentRequestDto request, CancellationToken cancellationToken)
    {
        if (request.SupplierId <= 0 || request.Amount <= 0 || request.CashAccountId <= 0 || request.SourceOperationId == Guid.Empty || string.IsNullOrWhiteSpace(request.PaymentMethod) || string.IsNullOrWhiteSpace(request.ReferenceNumber))
            return BadRequest("Supplier payment data is incomplete.");
        var auth = await AuthorizeAsync(Es7Permission.FinanceSupplierPay, cancellationToken);
        if (auth.Error is not null) return auth.Error;
        try
        {
            return StatusCode(StatusCodes.Status201Created, await coordinator.CreatePaymentAsync(request, auth.User!, CorrelationId, cancellationToken));
        }
        catch (SqlException exception) when (exception.Number == 51923)
        {
            return UnprocessableEntity();
        }
    }

    [HttpPost("allocations")]
    public async Task<ActionResult<SupplierFinancialAllocationResult>> CreateAllocation(AllocateSupplierPaymentRequestDto request, CancellationToken cancellationToken)
    {
        if (request.SupplierPaymentId <= 0 || request.SupplierInvoiceId <= 0 || request.Amount <= 0 || request.SourceOperationId == Guid.Empty || string.IsNullOrWhiteSpace(request.ReferenceNumber))
            return BadRequest("Supplier payment allocation data is incomplete.");
        var auth = await AuthorizeAsync(Es7Permission.PurchasingAllocate, cancellationToken);
        if (auth.Error is not null) return auth.Error;
        return StatusCode(StatusCodes.Status201Created, await coordinator.AllocateAsync(request, auth.User!, CorrelationId, cancellationToken));
    }

    [HttpPost("reversals")]
    public async Task<ActionResult<SupplierFinancialReversalWorkflowResult>> Reverse(ReverseSupplierFinancialRequestDto request, CancellationToken cancellationToken)
    {
        if (request.DocumentId <= 0 || request.SourceOperationId == Guid.Empty || string.IsNullOrWhiteSpace(request.DocumentType) || string.IsNullOrWhiteSpace(request.Reason))
            return BadRequest("Supplier financial reversal data is incomplete.");
        var auth = await AuthorizeAsync(Es7Permission.FinanceSupplierReverse, cancellationToken);
        if (auth.Error is not null) return auth.Error;
        return Ok(await coordinator.ReverseAsync(request, auth.User!, CorrelationId, cancellationToken));
    }

    private async Task<(CurrentUserDto? User, ActionResult? Error)> AuthorizeAsync(string permission, CancellationToken cancellationToken)
    {
        var user = await userContext.GetCurrentUserAsync(cancellationToken);
        if (user is null) return (null, Unauthorized());
        return Es7OperationalAuthorization.HasPermission(user, permission, testMode, ControllerContext.HttpContext?.Request)
            ? (user, null)
            : (null, StatusCode(StatusCodes.Status403Forbidden));
    }

    private string CorrelationId => ControllerContext.HttpContext?.TraceIdentifier ?? "unbound";

    private static bool IsSupportedInvoiceItemType(string? value) => value?.Trim() is "Fabric" or "UsedTool" or "ImportedProduct" or "FixedAsset" or "Legacy";
}