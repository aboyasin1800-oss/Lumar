using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Configuration;
using LUMAR_ERP_API_V2.Controllers;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Finance;
using LUMAR_ERP_API_V2.FinancialFoundation;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class CashCapitalFundingAuthorizationTests
{
    [Theory]
    [InlineData("Admin")]
    [InlineData("System Administrator")]
    public void CapitalFunding_AllowsOnlyApprovedAdministrativeRoles(string role)
    {
        Assert.True(FinanceController.CanFundCapital(role));
    }

    [Theory]
    [InlineData("Customer")]
    [InlineData("Employee")]
    [InlineData("Owner")]
    [InlineData("Authorized Financial Manager")]
    [InlineData("Supplier")]
    [InlineData("")]
    [InlineData(null)]
    public void CapitalFunding_RejectsUnapprovedRoles(string? role)
    {
        Assert.False(FinanceController.CanFundCapital(role));
    }

    [Fact]
    public async Task CapitalFunding_MissingUser_ReturnsUnauthorizedBeforeDatabaseOrFundingEngine()
    {
        var controller = CreateController(new FixedUserContext(null));
        var request = ValidRequest();

        var result = await controller.FundCashCapital(request, CancellationToken.None);

        Assert.IsType<UnauthorizedResult>(result.Result);
    }

    [Theory]
    [InlineData("Customer")]
    [InlineData("Employee")]
    [InlineData("Owner")]
    [InlineData("Authorized Financial Manager")]
    [InlineData("Supplier")]
    public async Task CapitalFunding_UnapprovedUser_Returns403BeforeDatabaseOrFundingEngine(string role)
    {
        var controller = CreateController(new FixedUserContext(
            new CurrentUserDto(7, role, "Unapproved User", role, true, null)));

        var result = await controller.FundCashCapital(ValidRequest(), CancellationToken.None);

        var forbidden = Assert.IsType<ObjectResult>(result.Result);
        Assert.Equal(StatusCodes.Status403Forbidden, forbidden.StatusCode);
    }

    [Theory]
    [InlineData("Admin")]
    [InlineData("System Administrator")]
    public void CapitalFunding_AdminRolesPassControllerAuthorizationGate(string role)
    {
        Assert.True(FinanceController.CanFundCapital(role));
    }

    private static CreateCashCapitalFundingRequestDto ValidRequest() =>
        new(1, 100m, new DateOnly(2026, 12, 7), "AUTH-PROOF", null, Guid.NewGuid());

    private static FinanceController CreateController(IAuthenticatedUserContext userContext)
    {
        var options = Options.Create(new DatabaseOptions());
        return new FinanceController(
            null!,
            new OperationalSqlConnectionFactory(options),
            userContext,
            new CashCapitalFundingRuntime(),
            new Es7OperationalAudit(NullLogger<Es7OperationalAudit>.Instance));
    }

    private sealed class FixedUserContext(CurrentUserDto? user) : IAuthenticatedUserContext
    {
        public Task<CurrentUserDto?> GetCurrentUserAsync(CancellationToken cancellationToken = default)
            => Task.FromResult(user);
    }
}
