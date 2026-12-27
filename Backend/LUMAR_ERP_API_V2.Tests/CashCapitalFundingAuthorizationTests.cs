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
    [Fact]
    public async Task FundingAndReversal_MissingUser_ReturnUnauthorizedBeforeDatabase()
    {
        var controller = CreateController(new FixedUserContext(null));
        Assert.IsType<UnauthorizedResult>((await controller.FundCashCapital(ValidRequest(), CancellationToken.None)).Result);
        Assert.IsType<UnauthorizedResult>((await controller.ReverseCashCapitalFunding(ValidReversal(), CancellationToken.None)).Result);
    }

    [Theory]
    [InlineData("Admin")]
    [InlineData("Employee")]
    public async Task FundingAndReversal_MissingGrant_ReturnForbiddenBeforeDatabase(string role)
    {
        var controller = CreateController(new FixedUserContext(
            new CurrentUserDto(7, role, "User", role, true, null)), new ProtectedAreasGrantService(), "session");
        Assert.Equal(StatusCodes.Status403Forbidden, Assert.IsType<ObjectResult>((await controller.FundCashCapital(ValidRequest(), CancellationToken.None)).Result).StatusCode);
        Assert.Equal(StatusCodes.Status403Forbidden, Assert.IsType<ObjectResult>((await controller.ReverseCashCapitalFunding(ValidReversal(), CancellationToken.None)).Result).StatusCode);
    }

    [Fact]
    public async Task FundingAndReversal_EmployeeWithValidGrant_PassGateWithoutRoleCheck()
    {
        var grants = new ProtectedAreasGrantService();
        var token = grants.Issue(7, "session", TimeSpan.FromMinutes(5)).Token;
        var controller = CreateController(new FixedUserContext(new CurrentUserDto(7, "employee", "Employee", "Employee", true, null)), grants, "session", token);
        Assert.True(controller.HasCapitalFundingGrant(7));
        await Assert.ThrowsAsync<InvalidOperationException>(() => controller.FundCashCapital(ValidRequest(), CancellationToken.None));
        await Assert.ThrowsAsync<InvalidOperationException>(() => controller.ReverseCashCapitalFunding(ValidReversal(), CancellationToken.None));
    }

    [Fact]
    public async Task Grant_IsBoundToUserAndSession_AndExpiresOrRevokes()
    {
        var clock = new TestClock();
        var grants = new ProtectedAreasGrantService(clock);
        var token = grants.Issue(7, "session", TimeSpan.FromMinutes(5)).Token;
        Assert.True(grants.IsValid(7, "session", token));
        Assert.False(grants.IsValid(8, "session", token));
        Assert.False(grants.IsValid(7, "other-session", token));
        Assert.False(grants.IsValid(7, "session", ""));
        var controller = CreateController(new FixedUserContext(new CurrentUserDto(7, "employee", "Employee", "Employee", true, null)), grants, "other-session", token);
        Assert.Equal(StatusCodes.Status403Forbidden, Assert.IsType<ObjectResult>((await controller.FundCashCapital(ValidRequest(), CancellationToken.None)).Result).StatusCode);
        Assert.Equal(StatusCodes.Status403Forbidden, Assert.IsType<ObjectResult>((await controller.ReverseCashCapitalFunding(ValidReversal(), CancellationToken.None)).Result).StatusCode);
        clock.Advance(TimeSpan.FromMinutes(5));
        Assert.False(grants.IsValid(7, "session", token));
        controller = CreateController(new FixedUserContext(new CurrentUserDto(7, "employee", "Employee", "Employee", true, null)), grants, "session", token);
        Assert.Equal(StatusCodes.Status403Forbidden, Assert.IsType<ObjectResult>((await controller.FundCashCapital(ValidRequest(), CancellationToken.None)).Result).StatusCode);
        Assert.Equal(StatusCodes.Status403Forbidden, Assert.IsType<ObjectResult>((await controller.ReverseCashCapitalFunding(ValidReversal(), CancellationToken.None)).Result).StatusCode);
        token = grants.Issue(7, "session", TimeSpan.FromMinutes(5)).Token;
        grants.Revoke(7, "session");
        Assert.False(grants.IsValid(7, "session", token));
    }

    private static CreateCashCapitalFundingRequestDto ValidRequest() =>
        new(1, 100m, new DateOnly(2026, 12, 7), "AUTH-PROOF", null, Guid.NewGuid());

    private static ReverseCashCapitalFundingRequestDto ValidReversal() => new(1, Guid.NewGuid(), "test reversal");

    private static FinanceController CreateController(IAuthenticatedUserContext userContext, ProtectedAreasGrantService? grants = null, string? session = null, string? token = null)
    {
        var options = Options.Create(new DatabaseOptions());
        var controller = new FinanceController(
            null!,
            new OperationalSqlConnectionFactory(options),
            userContext,
            new CashCapitalFundingRuntime(),
            new Es7OperationalAudit(NullLogger<Es7OperationalAudit>.Instance),
            grants);
        controller.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };
        if (session is not null) controller.Request.Headers.Authorization = $"Bearer {session}";
        if (token is not null) controller.Request.Headers[ProtectedAreasGrantService.HeaderName] = token;
        return controller;
    }

    private sealed class TestClock : TimeProvider
    {
        private DateTimeOffset now = DateTimeOffset.UtcNow;
        public override DateTimeOffset GetUtcNow() => now;
        public void Advance(TimeSpan duration) => now = now.Add(duration);
    }

    private sealed class FixedUserContext(CurrentUserDto? user) : IAuthenticatedUserContext
    {
        public Task<CurrentUserDto?> GetCurrentUserAsync(CancellationToken cancellationToken = default)
            => Task.FromResult(user);
    }
}
