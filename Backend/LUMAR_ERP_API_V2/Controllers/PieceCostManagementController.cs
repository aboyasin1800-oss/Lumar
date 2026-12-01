using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.DTOs.Pricing;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Mvc;

namespace LUMAR_ERP_API_V2.Controllers;

[ApiController]
[Route("piece-cost-management")]
public sealed class PieceCostManagementController(IPieceCostManagementService service, IAuthenticatedUserContext userContext) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<IReadOnlyList<PieceCostManagementDto>>> GetAll(CancellationToken cancellationToken) =>
        Ok(await service.GetAllAsync(cancellationToken, includeVersion: true));

    [HttpPut("{productTypeId:int}")]
    [ProducesResponseType<PieceCostManagementDto>(StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status401Unauthorized)]
    [ProducesResponseType(StatusCodes.Status403Forbidden)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public Task<IActionResult> Update(
        int productTypeId,
        [FromBody] UpdatePieceCostManagementDto request,
        CancellationToken cancellationToken) =>
        PieceCostManagementAccess.WithAdministratorAsync(userContext, async actor =>
        {
            if (productTypeId <= 0)
                return BadRequest(new { message = "معرف نوع القطعة غير صالح." });

            var updated = await service.UpdateAsync(productTypeId, request, actor, cancellationToken);
            return updated is null
                ? NotFound(new { message = "نوع القطعة غير موجود أو غير نشط." })
                : Ok(updated);
        }, cancellationToken);
}