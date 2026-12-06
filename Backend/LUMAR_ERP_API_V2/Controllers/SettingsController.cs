using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.DTOs.Settings;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;

namespace LUMAR_ERP_API_V2.Controllers;

[ApiController]
[Route("settings")]
public sealed class SettingsController(
    ISettingsService service,
    IAuthenticatedUserContext userContext,
    ILogger<SettingsController> logger,
    DocumentHeaderImageStorageService? documentHeaderImageStorage = null) : ControllerBase
{
    internal SettingsController(ISettingsService service, IAuthenticatedUserContext userContext)
        : this(service, userContext, NullLogger<SettingsController>.Instance, null)
    {
    }

    [HttpGet]
    public async Task<ActionResult<IReadOnlyList<SystemSettingListDto>>> All(CancellationToken cancellationToken) =>
        Ok(await service.GetAllAsync(cancellationToken));

    [HttpGet("categories")]
    public async Task<ActionResult<IReadOnlyList<SettingCategoryDto>>> Categories(CancellationToken cancellationToken) =>
        Ok(await service.GetCategoriesAsync(cancellationToken));

    [HttpGet("categories/{category}")]
    public async Task<ActionResult<IReadOnlyList<SystemSettingListDto>>> Category(string category, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(category)) return BadRequest("Category must not be empty.");
        return Ok(await service.GetByCategoryAsync(category, cancellationToken));
    }

    [HttpGet("by-key/{key}")]
    public async Task<ActionResult<SystemSettingDetailsDto>> ByKey(string key, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(key)) return BadRequest("Setting key must not be empty.");
        var setting = await service.GetByKeyAsync(key, cancellationToken);
        return setting is null ? NotFound() : Ok(setting);
    }

    [HttpGet("production-routes")]
    public async Task<ActionResult<ProductionRoutesConfigDto>> ProductionRoutes(CancellationToken cancellationToken) => Ok(await service.GetProductionRoutesConfigAsync(cancellationToken));

    [HttpGet("production-routes/options")]
    public async Task<ActionResult<IReadOnlyList<string>>> ProductionRouteOptions(CancellationToken cancellationToken) => Ok(await service.GetProductionRoutePieceTypesAsync(cancellationToken));

    [HttpPut("production-routes")]
    public async Task<ActionResult<ProductionRoutesConfigDto>> UpdateProductionRoutes([FromBody] ProductionRoutesConfigDto request, CancellationToken cancellationToken)
    {
        if (request is null || request.Routes is null || request.Routes.Count == 0)
        {
            return BadRequest("يجب إرسال مسارات الإنتاج المطلوبة.");
        }

        try
        {
            return Ok(await service.UpsertProductionRoutesConfigAsync(request, cancellationToken));
        }
        catch (ArgumentException exception)
        {
            return BadRequest(exception.Message);
        }
    }

    [HttpGet("message")]
    public async Task<ActionResult<MessageSettingsDto>> MessageSettings(CancellationToken cancellationToken) =>
        Ok(await service.GetMessageSettingsAsync(cancellationToken));

    [HttpPut("message")]
    public async Task<ActionResult<MessageSettingsDto>> UpdateMessageSettings(
        [FromBody] MessageSettingsDto request,
        CancellationToken cancellationToken)
    {
        if (request is null)
        {
            return BadRequest("يجب إرسال إعدادات الرسائل المطلوبة.");
        }

        try
        {
            return Ok(await service.UpdateMessageSettingsAsync(request, cancellationToken));
        }
        catch (ArgumentException exception)
        {
            return BadRequest(exception.Message);
        }
    }

    [HttpGet("whatsapp-connection")]
    public async Task<ActionResult<WhatsAppConnectionSettingsResponseDto>> WhatsAppConnection(CancellationToken cancellationToken)
    {
        var user = await userContext.GetCurrentUserAsync(cancellationToken);
        if (user is null)
        {
            return Unauthorized();
        }

        if (!IsAdministrativeRole(user.Role))
        {
            return StatusCode(StatusCodes.Status403Forbidden, "هذه الشاشة متاحة لمسؤول النظام فقط.");
        }

        return Ok(await service.GetWhatsAppConnectionSettingsAsync(cancellationToken));
    }

    [HttpPut("whatsapp-connection")]
    public async Task<ActionResult<WhatsAppConnectionSettingsResponseDto>> UpdateWhatsAppConnection(
        [FromBody] WhatsAppConnectionSettingsUpdateDto request,
        CancellationToken cancellationToken)
    {
        var user = await userContext.GetCurrentUserAsync(cancellationToken);
        if (user is null)
        {
            return Unauthorized();
        }

        if (!IsAdministrativeRole(user.Role))
        {
            return StatusCode(StatusCodes.Status403Forbidden, "هذه الشاشة متاحة لمسؤول النظام فقط.");
        }

        if (request is null)
        {
            return BadRequest("يجب إرسال إعدادات واتساب المطلوبة.");
        }

        try
        {
            return Ok(await service.UpdateWhatsAppConnectionSettingsAsync(request, cancellationToken));
        }
        catch (ArgumentException exception)
        {
            return BadRequest(exception.Message);
        }
    }

    private static bool IsAdministrativeRole(string? role)
    {
        if (string.IsNullOrWhiteSpace(role))
        {
            return false;
        }

        var normalized = role.Trim();
        return string.Equals(normalized, "Admin", StringComparison.OrdinalIgnoreCase)
            || string.Equals(normalized, "System Administrator", StringComparison.OrdinalIgnoreCase);
    }

    [HttpPost("header-image-upload")]
    [RequestSizeLimit(10 * 1024 * 1024)]
    public async Task<ActionResult<DocumentHeaderImageUploadResult>> UploadHeaderImage(
        IFormFile? file,
        CancellationToken cancellationToken)
    {
        if (documentHeaderImageStorage is null)
            return StatusCode(StatusCodes.Status503ServiceUnavailable, "خدمة رفع صورة الرأس غير متاحة.");
        if (file is null || file.Length == 0)
            return BadRequest("يجب اختيار صورة للرأس.");

        try
        {
            var result = await documentHeaderImageStorage.SaveAsync(file, cancellationToken);
            return Ok(result);
        }
        catch (InvalidOperationException exception)
        {
            return BadRequest(exception.Message);
        }
    }

    [HttpPut("currency")]
    public async Task<IActionResult> UpdateCurrency(
        [FromBody] UpdateCurrencySettingsDto request,
        CancellationToken cancellationToken)
    {
        if (request is null || string.IsNullOrWhiteSpace(request.CurrencyName) || string.IsNullOrWhiteSpace(request.PreferredCurrency))
        {
            return BadRequest("اسم العملة واختصارها مطلوبان.");
        }

        try
        {
            var updated = await service.UpdateCurrencySettingsAsync(request.CurrencyName, request.PreferredCurrency, cancellationToken);
            return updated ? Ok(new { message = "تم تحديث إعدادات العملة." }) : NotFound("إعدادات العملة غير موجودة.");
        }
        catch (ArgumentException exception)
        {
            return BadRequest(exception.Message);
        }
    }

    [HttpPut("print-config")]
    public async Task<IActionResult> UpdatePrintSettings(
        [FromBody] Dictionary<string, string> request,
        CancellationToken cancellationToken)
    {
        if (request is null || request.Count == 0)
        {
            return BadRequest("يجب إرسال إعدادات الطباعة المطلوبة.");
        }

        try
        {
            var updated = await service.UpdatePrintSettingsAsync(request, cancellationToken);
            return updated ? Ok(new { message = "تم تحديث إعدادات الطباعة." }) : NotFound("إعدادات الطباعة غير موجودة." );
        }
        catch (ArgumentException exception)
        {
            return BadRequest(exception.Message);
        }
    }

    [HttpGet("general-cash-account")]
    public async Task<ActionResult<GeneralCashAccountSettingDto>> GeneralCashAccount(CancellationToken cancellationToken)
    {
        var setting = await service.GetGeneralCashAccountSettingAsync(cancellationToken);
        return Ok(setting);
    }

    [HttpPut("general-cash-account")]
    public async Task<ActionResult<GeneralCashAccountSettingDto>> UpdateGeneralCashAccount([FromBody] UpdateGeneralCashAccountSettingDto request, CancellationToken cancellationToken)
    {
        if (request is null)
        {
            return BadRequest("يجب إرسال القيمة المطلوبة للحساب النقدي العام.");
        }

        if (request.CashAccountId is not null && request.CashAccountId <= 0)
        {
            return BadRequest("معرف الحساب النقدي العام يجب أن يكون أكبر من صفر.");
        }

        try
        {
            var result = await service.UpsertGeneralCashAccountSettingAsync(request.CashAccountId, cancellationToken);
            return Ok(result);
        }
        catch (ArgumentException exception)
        {
            return BadRequest(exception.Message);
        }
    }

    [HttpPost("test-data-reset")]
    public async Task<ActionResult<TestDataResetExecutionResultDto>> ExecuteTestDataReset(CancellationToken cancellationToken)
    {
        var correlationId = Guid.NewGuid().ToString("N");
        var requestPath = ControllerContext?.HttpContext?.Request?.Path.Value ?? string.Empty;
        logger.LogInformation("RESET_POST_RECEIVED CORRELATION_ID={CorrelationId} PATH={Path}", correlationId, requestPath);

        var user = await userContext.GetCurrentUserAsync(cancellationToken);
        if (user is null)
        {
            logger.LogWarning("RESET_POST_REJECTED CORRELATION_ID={CorrelationId} REASON=Unauthorized", correlationId);
            return Unauthorized();
        }

        if (!IsAdministrativeRole(user.Role))
        {
            logger.LogWarning("RESET_POST_REJECTED CORRELATION_ID={CorrelationId} REASON=Forbidden Role={Role}", correlationId, user.Role);
            return StatusCode(StatusCodes.Status403Forbidden, "هذه العملية متاحة لمسؤول النظام فقط.");
        }

        var result = await service.ExecuteTestDataResetAsync(cancellationToken);
        logger.LogInformation("RESET_POST_PROCESSING CORRELATION_ID={CorrelationId} SUCCESS={Success} FAILURE_STAGE={FailureStage} FAILURE_CODE={FailureCode}", correlationId, result.Success, result.FailureStage, result.FailureCode);
        return result.Success ? Ok(result) : StatusCode(StatusCodes.Status500InternalServerError, result);
    }

    [HttpGet("test-data-reset/readiness")]
    public async Task<ActionResult<TestDataResetReadinessResultDto>> GetTestDataResetReadiness(CancellationToken cancellationToken)
    {
        var user = await userContext.GetCurrentUserAsync(cancellationToken);
        if (user is null)
        {
            return Unauthorized();
        }

        if (!IsAdministrativeRole(user.Role))
        {
            return StatusCode(StatusCodes.Status403Forbidden, "هذه العملية متاحة لمسؤول النظام فقط.");
        }

        var result = await service.GetTestDataResetReadinessAsync(cancellationToken);
        return result.Success ? Ok(result) : StatusCode(StatusCodes.Status500InternalServerError, result);
    }

    [HttpGet("{id:int}")]
    public async Task<ActionResult<SystemSettingDetailsDto>> One(int id, CancellationToken cancellationToken)
    {
        if (id <= 0) return BadRequest("Setting id must be positive.");
        var setting = await service.GetByIdAsync(id, cancellationToken);
        return setting is null ? NotFound() : Ok(setting);
    }

    [HttpPost]
    [HttpPut("{id:int}")]
    [HttpDelete("{id:int}")]
    public IActionResult Disabled() =>
        StatusCode(405, "Setting writes are restricted to the approved currency settings.");
}
