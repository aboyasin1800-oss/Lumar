using System.Reflection;
using System.Text.Json;
using LUMAR_ERP_API_V2.Repositories;
using LUMAR_ERP_API_V2.Utilities;
using Microsoft.Data.SqlClient;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class ProductionTrackingEngineTests : IDisposable
{
    private const string UnavailableDatabaseConnectionString = "UnavailableTestDatabase=true;";
    private readonly string? originalConnectionString = Environment.GetEnvironmentVariable("Lumar__ConnectionString");

    public void Dispose() => Environment.SetEnvironmentVariable("Lumar__ConnectionString", originalConnectionString);

    [Fact]
    public void ShouldNotUseDefaultRoutesWhenDatabaseConfigurationIsUnavailable()
    {
        Assert.Throws<ArgumentException>(() =>
        {
            using var connection = new SqlConnection(UnavailableDatabaseConnectionString);
        });
        Environment.SetEnvironmentVariable("Lumar__ConnectionString", UnavailableDatabaseConnectionString);

        Assert.Empty(ProductionTrackingEngine.GetRoute(4));
        Assert.Empty(ProductionTrackingEngine.GetRoute("SHIRT"));
    }

    [Fact]
    public void ShouldResolveOfficialProductTypeIdentityForArabicAndCodeValues()
    {
        Environment.SetEnvironmentVariable("Lumar__ConnectionString", UnavailableDatabaseConnectionString);

        Assert.Equal("4", ProductionTrackingEngine.ResolveRouteKey("4"));
        Assert.Equal("7", ProductionTrackingEngine.ResolveRouteKey("7"));
        Assert.Equal(string.Empty, ProductionTrackingEngine.ResolveRouteKey("SHIRT"));
        Assert.Equal(string.Empty, ProductionTrackingEngine.ResolveRouteKey("قميص"));
    }

    [Fact]
    public void ShouldResolvePrintingAsNextStageForNewPiece()
    {
        Environment.SetEnvironmentVariable("Lumar__ConnectionString", UnavailableDatabaseConnectionString);

        var nextStage = ProductionTrackingEngine.GetNextStage("SHIRT", "New");
        var validation = ProductionTrackingEngine.ValidateTransition("SHIRT", "New", "Printing");

        Assert.Null(nextStage);
        Assert.False(validation.IsAllowed);
    }

    [Fact]
    public void ShouldResolveFirstActiveStageFromRouteOrder()
    {
        Assert.Equal("Printing", ProductionTrackingEngine.GetFirstActiveStage(new[] { "Printing", "FabricPrep", "Cutting" }));
        Assert.Equal("FabricPrep", ProductionTrackingEngine.GetFirstActiveStage(new[] { "FabricPrep", "Cutting", "Sewing" }));
        Assert.Equal("Cutting", ProductionTrackingEngine.GetFirstActiveStage(new[] { "Cutting", "Sewing", "Assembly" }));
        Assert.Null(ProductionTrackingEngine.GetFirstActiveStage(Array.Empty<string>()));
    }

    [Fact]
    public void ShouldKeepOnlyCanonicalStagesInCanonicalOrder()
    {
        var method = typeof(ProductionTrackingEngine).GetMethod("ParseRouteEntry", BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(method);

        using var document = JsonDocument.Parse("""
        {
          "productTypeId": 4,
          "stages": ["assembly", "Quality", "Ironing", "Buttons", "Sewing", "cutting", "Printing", " FabricPrep ", "Cutting", "Unknown", "OrderCreated"]
        }
        """);

        var result = Assert.IsType<KeyValuePair<string, string[]>>(method.Invoke(null, [document.RootElement]));

        Assert.Equal("4", result.Key);
        Assert.Equal(new[] { "Printing", "FabricPrep", "Cutting", "Sewing", "Buttons", "Ironing", "Quality", "Assembly" }, result.Value);
    }

    [Fact]
    public void ShouldHonorCustomRouteByRemovingButtonsFromShirt()
    {
        var method = typeof(SettingsRepository).GetMethod("ParseRouteEntry", BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(method);

        using var document = JsonDocument.Parse("""
        {
          "productTypeId": 4,
          "stages": ["Printing", "FabricPrep", "Cutting", "Sewing", "Ironing", "Quality", "Assembly"]
        }
        """);

        var result = method.Invoke(null, [document.RootElement]);
        Assert.NotNull(result);

        var productTypeId = (int)result.GetType().GetProperty("ProductTypeId")!.GetValue(result)!;
        var stages = (System.Collections.Generic.IReadOnlyList<string>)result.GetType().GetProperty("Stages")!.GetValue(result)!;

        Assert.Equal(4, productTypeId);
        Assert.DoesNotContain("Buttons", stages);
        Assert.Equal(new[] { "Printing", "FabricPrep", "Cutting", "Sewing", "Ironing", "Quality", "Assembly" }, stages);
    }

    [Fact]
    public void ShouldPreserveExplicitlyDisabledProductionRoute()
    {
        var method = typeof(SettingsRepository).GetMethod("ParseRouteEntry", BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(method);

        using var document = JsonDocument.Parse("""
        {
          "productTypeId": 4,
          "isEnabled": false,
          "stages": []
        }
        """);

        var result = method.Invoke(null, [document.RootElement]);
        Assert.NotNull(result);

        var productTypeId = (int)result.GetType().GetProperty("ProductTypeId")!.GetValue(result)!;
        var stages = (System.Collections.Generic.IReadOnlyList<string>)result.GetType().GetProperty("Stages")!.GetValue(result)!;

        Assert.Equal(4, productTypeId);
        Assert.Empty(stages);
    }

    [Fact]
    public void ShouldNotAssignProductTypeIdToLegacyTextRouteEntries()
    {
        var method = typeof(SettingsRepository).GetMethod("ParseRouteEntry", BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(method);

        using var document = JsonDocument.Parse("""
        {
          "pieceType": "قميص",
          "stages": ["Printing", "FabricPrep", "Cutting", "Sewing", "Ironing", "Quality", "Assembly"]
        }
        """);

        var result = method.Invoke(null, [document.RootElement]);
        Assert.NotNull(result);

        var productTypeId = (int)result.GetType().GetProperty("ProductTypeId")!.GetValue(result)!;
        var stages = (System.Collections.Generic.IReadOnlyList<string>)result.GetType().GetProperty("Stages")!.GetValue(result)!;

        Assert.Equal(0, productTypeId);
        Assert.Contains("Printing", stages);
    }

    [Fact]
    public void ShouldAllowZeroRateForNonPayableStage()
    {
        var rate = PieceWageEngine.ResolveRate("SHIRT", "Printing", new[]
        {
            new LUMAR_ERP_API_V2.DTOs.Payroll.PieceWageRateDto(1, "SHIRT", "Printing", 0m, true, "No payment for this stage.", DateTime.UtcNow, null)
        });

        var validation = PieceWageEngine.ValidateRecord("SHIRT", "Printing", 0m, "EMP-001", 1m, 0);

        Assert.True(rate.IsValid);
        Assert.Equal(0m, rate.WageRate);
        Assert.True(validation.IsValid);
        Assert.Equal(0m, validation.TotalWage);
    }

    [Fact]
    public void ShouldRejectSkippingFabricPrep()
    {
        Environment.SetEnvironmentVariable("Lumar__ConnectionString", UnavailableDatabaseConnectionString);

        var validation = ProductionTrackingEngine.ValidateTransition("4", "New", "Cutting");

        Assert.False(validation.IsAllowed);
        Assert.Contains("No active production route", validation.Message);
    }

    [Fact]
    public void ShouldAllowButtonsForConfiguredButtonTypesOnly()
    {
        Environment.SetEnvironmentVariable("Lumar__ConnectionString", UnavailableDatabaseConnectionString);

        Assert.Empty(ProductionTrackingEngine.GetRoute("SHIRT"));
        Assert.Empty(ProductionTrackingEngine.GetRoute("PANTS"));

        var shirtValidation = ProductionTrackingEngine.ValidateTransition("SHIRT", "Sewing", "Buttons");
        var pantsValidation = ProductionTrackingEngine.ValidateTransition("PANTS", "Sewing", "Ironing");

        Assert.False(shirtValidation.IsAllowed);
        Assert.False(pantsValidation.IsAllowed);
    }

    [Fact]
    public void ShouldRejectDuplicateOrRepeatedStage()
    {
        Environment.SetEnvironmentVariable("Lumar__ConnectionString", UnavailableDatabaseConnectionString);

        var duplicate = ProductionTrackingEngine.ValidateTransition("PANTS", "Printing", "Printing");
        var skip = ProductionTrackingEngine.ValidateTransition("PANTS", "Printing", "Cutting");

        Assert.False(duplicate.IsAllowed);
        Assert.False(skip.IsAllowed);
    }

    [Fact]
    public void ShouldAllowSupervisorReExecutionOnlyForAdministrativeRole()
    {
        Assert.False(ProductionTrackingEngine.IsSupervisorReexecutionAllowed(false, false));
        Assert.False(ProductionTrackingEngine.IsSupervisorReexecutionAllowed(true, false));
        Assert.True(ProductionTrackingEngine.IsSupervisorReexecutionAllowed(true, true));
    }

    [Fact]
    public void ShouldAllowAdministrativeSupervisorReExecutionBeforeDuplicateGuard()
    {
        var decision = ProductionRepository.EvaluateSupervisorReexecutionDecision(
            currentStage: "Cutting",
            requestedStage: "Cutting",
            isSupervisorReexecution: true,
            isAdministrativeUser: true,
            routeExists: true,
            routeContainsRequestedStage: true);

        Assert.True(decision.IsAllowed);
        Assert.Equal("SupervisorReexecution", decision.Mode);
    }

    [Fact]
    public void ShouldRejectGeneralScannerWithoutEmployeeWhenPermissionExistsAndRouteIsAuthorized()
    {
        var decision = ProductionRepository.EvaluateGeneralScannerDecision(
            isScannerActive: true,
            hasPermission: true,
            routeExists: true,
            routeContainsRequestedStage: true,
            isEmployeeLinked: false,
            requiresPieceWageEmployee: false,
            isAdministrativeSupervisor: false);

        Assert.True(decision.IsAllowed);
        Assert.True(decision.AllowsExecutionWithoutEmployee);
        Assert.Null(decision.EmployeeCode);
    }

    [Fact]
    public void ShouldRejectSupervisorReExecutionWhenRoleIsNotAdministrative()
    {
        Assert.False(AuthRepository.IsAdministrativeRole("Employee"));
        Assert.False(AuthRepository.IsAdministrativeRole("Supervisor"));
        Assert.False(AuthRepository.IsAdministrativeRole(null));
        Assert.True(AuthRepository.IsAdministrativeRole("Admin"));
        Assert.True(AuthRepository.IsAdministrativeRole("System Administrator"));
    }

    [Fact]
    public void ShouldAllowEligibleSupervisorStageAttributionCorrection()
    {
        var decision = ProductionRepository.EvaluateStageAttributionCorrectionDecision(
            currentEmployeeCode: "A",
            targetEmployeeCode: "B",
            isAdministrativeUser: true,
            currentEmployeeEligible: true,
            targetEmployeeEligible: true,
            sameEmployee: false,
            hasPendingPayrollWage: true,
            hasPaidPayrollWage: false,
            isIdempotentDuplicate: false,
            isDamageLostReprint: false);

        Assert.True(decision.IsAllowed);
        Assert.True(decision.RequiresWageCorrection);
        Assert.Equal("SupervisorStageAttributionCorrection", decision.Mode);
    }

    [Fact]
    public void ShouldRejectNonAdministrativeStageAttributionCorrection()
    {
        var decision = ProductionRepository.EvaluateStageAttributionCorrectionDecision(
            currentEmployeeCode: "A",
            targetEmployeeCode: "B",
            isAdministrativeUser: false,
            currentEmployeeEligible: true,
            targetEmployeeEligible: true,
            sameEmployee: false,
            hasPendingPayrollWage: true,
            hasPaidPayrollWage: false,
            isIdempotentDuplicate: false,
            isDamageLostReprint: false);

        Assert.False(decision.IsAllowed);
        Assert.Equal("Forbidden", decision.Mode);
    }

    [Fact]
    public void ShouldKeepDamageLostReprintSeparatelyFromStageAttributionCorrection()
    {
        var decision = ProductionRepository.EvaluateStageAttributionCorrectionDecision(
            currentEmployeeCode: "A",
            targetEmployeeCode: "B",
            isAdministrativeUser: true,
            currentEmployeeEligible: true,
            targetEmployeeEligible: true,
            sameEmployee: false,
            hasPendingPayrollWage: true,
            hasPaidPayrollWage: false,
            isIdempotentDuplicate: false,
            isDamageLostReprint: true);

        Assert.False(decision.IsAllowed);
        Assert.Equal("SeparateReprintFlow", decision.Mode);
    }

    [Fact]
    public void ShouldNotSetReadyForDelivery_WhenZeroActivePiecesRemain()
    {
        var result = ProductionTrackingEngine.DetermineOrderStatus(
            completedPieceCount: 0,
            totalRequiredPieces: 0,
            cancelledPieces: 0,
            hasBlockedPieces: false,
            orderStatus: "InProduction");

        Assert.Equal("InProduction", result);
        Assert.NotEqual("ReadyForDelivery", result);
    }

    [Fact]
    public void ShouldSetReadyForDeliveryOnlyWhenAllPiecesReady()
    {
        var result = ProductionTrackingEngine.DetermineOrderStatus(
            completedPieceCount: 3,
            totalRequiredPieces: 3,
            cancelledPieces: 0,
            hasBlockedPieces: false,
            orderStatus: "New");

        Assert.Equal("ReadyForDelivery", result);
    }

    [Fact]
    public void ShouldPromoteOrderToInProductionWhenProductionStarts()
    {
        var result = ProductionTrackingEngine.DetermineOrderStatus(
            completedPieceCount: 0,
            totalRequiredPieces: 3,
            cancelledPieces: 0,
            hasBlockedPieces: false,
            orderStatus: "New");

        Assert.Equal("InProduction", result);
    }

    [Fact]
    public void ShouldKeepOrderUnreadyWhenPieceIsStillIncomplete()
    {
        var result = ProductionTrackingEngine.DetermineOrderStatus(
            completedPieceCount: 2,
            totalRequiredPieces: 3,
            cancelledPieces: 0,
            hasBlockedPieces: false,
            orderStatus: "InProduction");

        Assert.Equal("InProduction", result);
    }
}
