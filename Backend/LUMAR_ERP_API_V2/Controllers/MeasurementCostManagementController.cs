using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Repositories;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Mvc;

namespace LUMAR_ERP_API_V2.Controllers;

[ApiController]
[Route("piece-cost-management/{productTypeId:int}/measurement-costs")]
public sealed class MeasurementCostManagementController(MeasurementCostPricingRepository repository,
    IAuthenticatedUserContext userContext) : ControllerBase
{
    [HttpGet]
    public Task<IActionResult> Get(int productTypeId, CancellationToken ct) =>
        WithAdministratorAsync(_ => repository.GetSettingsAsync(productTypeId, ct), ct);

    [HttpPut("sewing")]
    public Task<IActionResult> SaveSewing(int productTypeId, SaveSewingCost request, CancellationToken ct) =>
        WithAdministratorAsync(actor => repository.SaveSewingAsync(productTypeId, request, actor, ct), ct);

    [HttpPut("groups/{groupNumber:int}")]
    public Task<IActionResult> Publish(int productTypeId, int groupNumber, PublishMeasurementCostGroup request, CancellationToken ct) =>
        WithAdministratorAsync(actor => repository.PublishAsync(productTypeId, groupNumber, request, actor, ct), ct);

    private Task<IActionResult> WithAdministratorAsync(Func<string, Task<MeasurementCostSettings>> operation, CancellationToken ct) =>
        PieceCostManagementAccess.WithAdministratorAsync(userContext, async actor => Ok(await operation(actor)), ct);
}

internal static class PieceCostManagementAccess
{
    internal static async Task<IActionResult> WithAdministratorAsync(IAuthenticatedUserContext userContext,
        Func<string, Task<IActionResult>> operation, CancellationToken ct)
    {
        var user = await userContext.GetCurrentUserAsync(ct);
        if (user is null)
            return new UnauthorizedObjectResult(new { message = "سجّل الدخول لإدارة تكاليف القطعة." });
        if (!string.Equals(user.Role?.Trim(), "Admin", StringComparison.OrdinalIgnoreCase) &&
            !string.Equals(user.Role?.Trim(), "System Administrator", StringComparison.OrdinalIgnoreCase))
            return new ObjectResult(new { message = "تتطلب إدارة تكاليف القطعة صلاحية مسؤول النظام." })
                { StatusCode = StatusCodes.Status403Forbidden };
        try
        {
            return await operation(user.UserId.ToString(System.Globalization.CultureInfo.InvariantCulture));
        }
        catch (MeasurementCostException exception)
        {
            return new BadRequestObjectResult(new { message = exception.Message });
        }
    }
}