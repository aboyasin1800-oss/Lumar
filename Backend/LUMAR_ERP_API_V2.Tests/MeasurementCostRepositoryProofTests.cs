using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Configuration;
using LUMAR_ERP_API_V2.Controllers;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Consumption;
using LUMAR_ERP_API_V2.DTOs.Orders;
using LUMAR_ERP_API_V2.DTOs.Pricing;
using LUMAR_ERP_API_V2.ErrorHandling;
using LUMAR_ERP_API_V2.Repositories;
using LUMAR_ERP_API_V2.Services;
using LUMAR_ERP_API_V2.Utilities;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

[CollectionDefinition(nameof(MeasurementCostRepositoryProofTests), DisableParallelization = true)]
public sealed class MeasurementCostIsolatedCollection;

[Collection(nameof(MeasurementCostRepositoryProofTests))]
public sealed class MeasurementCostRepositoryProofTests
{
    [Theory]
    [InlineData(null, 401)]
    [InlineData("Sales", 403)]
    public async Task ManagementRejectsUnauthorizedRequestsBeforeAccessingRepository(string? role, int statusCode)
    {
        var controller = new MeasurementCostManagementController(null!, new TestUserContext(role));
        Assert.Equal(statusCode, Assert.IsAssignableFrom<ObjectResult>(await controller.Get(3, default)).StatusCode);
        Assert.Equal(statusCode, Assert.IsAssignableFrom<ObjectResult>(await controller.SaveSewing(3, new("version", 100), default)).StatusCode);
        Assert.Equal(statusCode, Assert.IsAssignableFrom<ObjectResult>(await controller.Publish(3, 1,
            new("version", 1, true, "proof", [new(0, 0, 40, 100, null, null)]), default)).StatusCode);
        Assert.Equal(statusCode, Assert.IsAssignableFrom<ObjectResult>(await controller.Publish(3, 1,
            new("version", 0, false, "proof", []), default)).StatusCode);
        var legacy = new PieceCostManagementController(null!, new TestUserContext(role));
        Assert.Equal(statusCode, Assert.IsAssignableFrom<ObjectResult>(await legacy.Update(3, new() { SewingCost = 100 }, default)).StatusCode);
    }

    [Fact]
    public async Task IsolatedProofPublishesQuotesAndPreservesWageTables()
    {
        var target = Environment.GetEnvironmentVariable("LUMAR_MEASUREMENT_COST_PROOF_DB");
        if (target is null)
            return;
        Assert.Matches(@"^R3_MC_T0_\d{8}_\d{6}_\d{3}$", target);
        var connectionString = new SqlConnectionStringBuilder
        {
            DataSource = @"YASIN-YASIN\SQLEXPRESS", InitialCatalog = target,
            IntegratedSecurity = true, TrustServerCertificate = true, MultipleActiveResultSets = true
        }.ConnectionString;
        var options = Options.Create(new DatabaseOptions { ConnectionString = connectionString });
        var reads = new ReadOnlySqlConnectionFactory(options);
        var writes = new OperationalSqlConnectionFactory(options);
        var repository = new MeasurementCostPricingRepository(reads, writes);
        await using var connection = new SqlConnection(connectionString);
        await connection.OpenAsync();
        Assert.Equal(target, connection.Database);

        const string connectionVariable = "Lumar__ConnectionString";
        var previousConnection = Environment.GetEnvironmentVariable(connectionVariable);
        Environment.SetEnvironmentVariable(connectionVariable, connectionString);
        try
        {
            await VerifyIsolatedProofAsync(connection, reads, writes, repository);
        }
        finally
        {
            Environment.SetEnvironmentVariable(connectionVariable, previousConnection);
        }
    }

    private static async Task VerifyIsolatedProofAsync(SqlConnection connection, ReadOnlySqlConnectionFactory reads,
        OperationalSqlConnectionFactory writes, MeasurementCostPricingRepository repository)
    {
        const int productTypeId = 3;
        var administrator = new MeasurementCostManagementController(repository, new TestUserContext("Admin"));
        var settings = ReadSettings(await administrator.Get(productTypeId, default));
        Assert.Equal(0, settings.RequiredGroups);
        Assert.False(settings.Fields.Count < 2);
        var originalSewing = settings.SewingCost;
        var wagesBefore = await ReadWageSnapshotAsync(connection);
        const string actor = "Isolated measurement cost proof";
        try
        {
            settings = ReadSettings(await administrator.SaveSewing(productTypeId, new(settings.Version, originalSewing + 100), default));
            var firstField = settings.Fields[0].MeasurementFieldId;
            var secondField = settings.Fields[1].MeasurementFieldId;
            settings = ReadSettings(await administrator.Publish(productTypeId, 1, new(settings.Version, firstField, true, actor,
                [new(0, 0, 40, 100, null, null), new(0, 40, 70, 200, null, null)]), default));
            settings = await repository.PublishAsync(productTypeId, 2, new(settings.Version, secondField, true, actor,
                [new(0, 0, 30, null, 300, 400), new(0, 30, 60, null, 500, 600), new(0, 60, 70, null, 700, 800)]), actor, default);

            var quote = Assert.IsType<MeasurementOperatingCosts>(await repository.ResolveAsync(productTypeId,
                [new(firstField, 44), new(secondField, 38)], default));
            Assert.Equal(originalSewing + 100, quote.Costs.SewingCost);
            Assert.Equal(200, quote.Costs.ConsumablesCost);
            Assert.Equal(500, quote.Costs.IroningAndPackagingCost);
            Assert.Equal(600, quote.Costs.FixedOperatingCost);
            Assert.Equal(2, quote.AppliedBands.Count);
            await Assert.ThrowsAsync<MeasurementCostException>(() => repository.ResolveAsync(productTypeId, [new(firstField, 44)], default));
            await Assert.ThrowsAsync<MeasurementCostException>(() => repository.SaveSewingAsync(productTypeId, new("stale", 100), actor, default));
            Assert.Equal(wagesBefore, await ReadWageSnapshotAsync(connection));
            await VerifyOrderAndProductionAsync(connection, reads, writes, repository, settings, firstField, secondField);
        }
        finally
        {
            settings = await repository.GetSettingsAsync(productTypeId, default);
            for (var group = 1; group <= 2; group++)
                if ((settings.RequiredGroups & (1 << (group - 1))) != 0)
                    settings = ReadSettings(await administrator.Publish(productTypeId, group, new(settings.Version, 0, false, actor, []), default));
            if (settings.SewingCost != originalSewing)
                await repository.SaveSewingAsync(productTypeId, new(settings.Version, originalSewing), actor, default);
        }

        Assert.Null(await repository.ResolveAsync(productTypeId, null, default));
    }

    private static async Task VerifyOrderAndProductionAsync(SqlConnection connection, ReadOnlySqlConnectionFactory reads,
        OperationalSqlConnectionFactory writes, MeasurementCostPricingRepository repository, MeasurementCostSettings settings,
        int firstField, int secondField)
    {
        const int productType = 3;
        const string fabric = "FA0002";
        const string pieceType = "كوت";
        var legacyCutoff = Assert.IsType<int>(await ScalarAsync("SELECT MAX(PieceID) FROM dbo.Pieces", 0));
        const string historicalPricesSql = """
            SELECT HASHBYTES('SHA2_256',(SELECT * FROM dbo.TailoringPieceSaleValues
                WHERE PieceID<=@key ORDER BY PieceID FOR JSON PATH, INCLUDE_NULL_VALUES));
            """;
        var historicalPrices = await ScalarAsync(historicalPricesSql, legacyCutoff);
        var startingStock = await AvailableStockAsync();
        var profits = new PricingProfitSettingsService(new PricingProfitSettingsRepository(writes));
        var legacyCosts = new PieceCostManagementService(new PieceCostManagementRepository(reads, writes));
        var pricing = new PricingEngineService(new InventoryService(new InventoryRepository(reads, writes)),
            legacyCosts, profits, repository);
        var consumption = new ConsumptionRulesRepository(reads, writes, NullLogger<ConsumptionRulesRepository>.Instance);
        var orders = new OrderRepository(reads, writes, consumption, pricing);
        var production = new ProductionRepository(reads, writes, new ProductionProductTypeIdentityResolver());
        var host = WebApplication.CreateBuilder(new WebApplicationOptions { EnvironmentName = "Testing" });
        host.WebHost.UseUrls("http://127.0.0.1:0");
        host.Logging.ClearProviders();
        host.Services.AddControllers(options => options.Filters.Add<GlobalApiErrorResultFilter>()).AddApplicationPart(typeof(OrdersController).Assembly);
        host.Services.AddSingleton(repository);
        host.Services.AddSingleton<IPricingEngineService>(pricing);
        host.Services.AddSingleton<IPieceCostManagementService>(legacyCosts);
        host.Services.AddSingleton<IOrderService>(new OrderService(orders, null!, null!));
        host.Services.AddHttpContextAccessor();
        host.Services.AddScoped<IAuthenticatedUserContext, ProofHttpUserContext>();
        await using var app = host.Build();
        app.MapControllers();
        await app.StartAsync();
        using var http = new HttpClient { BaseAddress = new Uri(app.Urls.Single()), Timeout = TimeSpan.FromSeconds(45) };

        const string legacyListPath = "/piece-cost-management";
        const string legacyPath = legacyListPath + "/3";
        const string managementPath = legacyPath + "/measurement-costs";
        const string auditCountSql = "SELECT COUNT(*) FROM dbo.PricingAuditLogs WHERE EntityType=N'ProductType' AND EntityId=@key";
        var auditBefore = await ScalarAsync(auditCountSql, "3");
        var displayedCosts = await ReadLegacyCostsAsync();
        Assert.False(string.IsNullOrWhiteSpace(displayedCosts.Version));
        Assert.Equal(settings.SewingCost, displayedCosts.SewingCost);
        var attemptedSave = LegacyUpdate(displayedCosts, 1, 25);
        var originalState = await ReadLegacyWriteStateAsync();
        foreach (var role in new[] { null, "Sales" })
        {
            http.DefaultRequestHeaders.Authorization = role is null ? null : new AuthenticationHeaderValue("Bearer", role);
            var expected = role is null ? HttpStatusCode.Unauthorized : HttpStatusCode.Forbidden;
            using var read = await http.GetAsync(managementPath);
            using var sewing = await http.PutAsJsonAsync(managementPath + "/sewing", new SaveSewingCost(settings.Version, settings.SewingCost + 1));
            using var publish = await http.PutAsJsonAsync(managementPath + "/groups/1", new PublishMeasurementCostGroup(settings.Version,
                firstField, true, "Measurement proof", [new(0, 0, 40, 100, null, null)]));
            using var disable = await http.PutAsJsonAsync(managementPath + "/groups/1", new PublishMeasurementCostGroup(settings.Version, 0, false, "Measurement proof", []));
            using var legacy = await http.PutAsJsonAsync(legacyPath, attemptedSave);
            Assert.All(new[] { read, sewing, publish, disable, legacy }, response => Assert.Equal(expected, response.StatusCode));
            Assert.Equal(originalState, await ReadLegacyWriteStateAsync());
        }
        http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", "Admin");
        var adminSettings = await http.GetFromJsonAsync<MeasurementCostSettings>(managementPath);
        Assert.Equal(settings.Version, adminSettings!.Version);
        using (var unversioned = await http.PutAsJsonAsync(legacyPath, LegacyUpdate(displayedCosts with { Version = null }, 1, 25)))
            Assert.Equal(HttpStatusCode.BadRequest, unversioned.StatusCode);
        Assert.Equal(originalState, await ReadLegacyWriteStateAsync());
        Assert.Equal(auditBefore, await ScalarAsync(auditCountSql, "3"));
        var officialFields = await http.GetFromJsonAsync<MeasurementCostField[]>($"/pricing-engine/tailoring-measurements/{productType}");
        Assert.Equal(new[] { firstField, secondField }.Order(), officialFields!.Select(field => field.MeasurementFieldId).Order());
        var sizes = new Dictionary<string, string> { ["chest"] = "42", ["length"] = "44", ["sleeve"] = "22" };
        var fabricEvaluation = await consumption.EvaluateAsync(new EvaluateConsumptionRequestDto(productType,
            new Dictionary<string, decimal> { ["chest"] = 42, ["length"] = 44, ["sleeve"] = 22 }), default);
        Assert.NotNull(fabricEvaluation);
        Assert.Equal(78m, fabricEvaluation.Value);
        var firstInput = new OfficialPricingMeasurement[] { new(firstField, 44), new(secondField, 38) };
        var secondInput = new OfficialPricingMeasurement[] { new(firstField, 22), new(secondField, 25) };
        var stale = await QuoteAsync(firstInput);
        Assert.True(stale.IsReady, string.Join(" ", stale.Reasons));
        var staleAddition = await QuoteAsync(secondInput);
        Assert.True(staleAddition.IsReady, string.Join(" ", staleAddition.Reasons));
        var missing = await QuoteAsync([new(firstField, 44)]);
        Assert.False(missing.IsReady);
        Assert.Null(missing.FinalPriceTotal);
        Assert.NotEmpty(missing.Reasons);
        var boundary = await QuoteAsync([new(firstField, 40), new(secondField, 30)]);
        Assert.True(boundary.IsReady);
        Assert.Equal((200m, 500m, 600m), (boundary.ConsumablesCost!.Value, boundary.IroningAndPackagingCost!.Value, boundary.FixedOperatingCost!.Value));
        Assert.False((await QuoteAsync([new(firstField, 70), new(secondField, 30)])).IsReady);

        var run = Guid.NewGuid().ToString("N")[..12];
        var customer = (int)(await ScalarAsync("""
            INSERT dbo.Customers(CustomerCode,CustomerName,PhoneNumber,TotalPoints,TotalPieces,TotalDebts,IsActive)
            OUTPUT INSERTED.CustomerID VALUES(@key,N'Measurement cost proof',@key,0,0,0,1);
            """, $"MC{run}"))!;
        using var saveSewing = await http.PutAsJsonAsync(managementPath + "/sewing", new SaveSewingCost(settings.Version, settings.SewingCost + 1));
        Assert.Equal(HttpStatusCode.OK, saveSewing.StatusCode);
        var updatedSettings = (await saveSewing.Content.ReadFromJsonAsync<MeasurementCostSettings>())!;
        var newerState = await ReadLegacyWriteStateAsync();
        using (var staleLegacy = await http.PutAsJsonAsync(legacyPath, attemptedSave))
            Assert.Equal(HttpStatusCode.BadRequest, staleLegacy.StatusCode);
        Assert.Equal(newerState, await ReadLegacyWriteStateAsync());

        var freshCosts = await ReadLegacyCostsAsync();
        Assert.NotEqual(displayedCosts.Version, freshCosts.Version);
        Assert.Equal(updatedSettings.SewingCost, freshCosts.SewingCost);
        using var saveLegacy = await http.PutAsJsonAsync(legacyPath, LegacyUpdate(freshCosts, 1));
        Assert.Equal(HttpStatusCode.OK, saveLegacy.StatusCode);
        var savedCosts = (await saveLegacy.Content.ReadFromJsonAsync<PieceCostManagementDto>())!;
        Assert.NotEqual(freshCosts.Version, savedCosts.Version);
        Assert.Equal(freshCosts with { SewingCost = freshCosts.SewingCost + 1, Version = savedCosts.Version }, savedCosts);
        Assert.Equal(savedCosts, await ReadLegacyCostsAsync());
        var afterLegacy = (await http.GetFromJsonAsync<MeasurementCostSettings>(managementPath))!;
        Assert.Equal(savedCosts.SewingCost, afterLegacy.SewingCost);
        Assert.Equal(updatedSettings.RequiredGroups, afterLegacy.RequiredGroups);
        Assert.NotEqual(updatedSettings.Version, afterLegacy.Version);
        var savedState = await ReadLegacyWriteStateAsync();
        using (var staleSewing = await http.PutAsJsonAsync(managementPath + "/sewing", new SaveSewingCost(updatedSettings.Version, settings.SewingCost)))
            Assert.Equal(HttpStatusCode.BadRequest, staleSewing.StatusCode);
        Assert.Equal(savedState, await ReadLegacyWriteStateAsync());

        var wagesBefore = await ReadWageSnapshotAsync(connection);
        var orderReference = $"MC-PROOF-{run}";
        await AssertStaleAsync(await http.PostAsJsonAsync("/orders", Create(stale)));
        Assert.Equal(0, await ScalarAsync("SELECT COUNT(*) FROM dbo.Orders WHERE SaleReference=@key", orderReference));
        Assert.Equal(startingStock, await AvailableStockAsync());

        var first = await QuoteAsync(firstInput);
        var second = await QuoteAsync(secondInput);
        Assert.True(first.IsReady, string.Join(" ", first.Reasons));
        Assert.True(second.IsReady, string.Join(" ", second.Reasons));
        Assert.Equal(savedCosts.SewingCost, first.SewingCost);
        Assert.Equal(first.SewingCost, second.SewingCost);
        Assert.Equal((200m, 500m, 600m), (first.ConsumablesCost!.Value, first.IroningAndPackagingCost!.Value, first.FixedOperatingCost!.Value));
        Assert.Equal((100m, 300m, 400m), (second.ConsumablesCost!.Value, second.IroningAndPackagingCost!.Value, second.FixedOperatingCost!.Value));
        Assert.Equal(first.FabricCostTotal, second.FabricCostTotal);
        var officialProfits = await profits.GetAsync(default);
        foreach (var quote in new[] { first, second })
        {
            Assert.Equal(officialProfits.ProductTypeProfitPercentages.GetValueOrDefault(productType), quote.PieceProfitPercentage);
            Assert.Equal(officialProfits.GlobalProfitPercentage, quote.GlobalProfitPercentage);
            Assert.Equal(quote.FabricCostPerPiece, quote.FabricCostTotal);
            Assert.Equal(quote.FabricCostPerPiece + quote.OperationalCostPerPiece, quote.FullCostPerPiece);
        }
        Assert.NotEqual(first.FinalPriceTotal, second.FinalPriceTotal);
        using var createResponse = await http.PostAsJsonAsync("/orders", Create(first));
        Assert.Equal(HttpStatusCode.Created, createResponse.StatusCode);
        var created = await createResponse.Content.ReadFromJsonAsync<OrderDetailsDto>();
        Assert.NotNull(created);
        var orderPath = $"/orders/{created.OrderId}";
        Assert.Equal(Money(first.FinalPriceTotal!.Value), (await http.GetFromJsonAsync<OrderDetailsDto>(orderPath))!.TotalAmount);
        var editPath = orderPath + "/tailoring-edit";
        var before = (await http.GetFromJsonAsync<TailoringOrderEditSnapshot>(editPath))!;
        var originalPiece = Assert.Single(before.Pieces);
        var originalSnapshot = await AssertSnapshotAsync(originalPiece.PieceId, first);
        var firstConsumption = await AssertFabricPostingAsync(originalPiece.OrderItemId);
        Assert.Equal(startingStock - firstConsumption, await AvailableStockAsync());
        var addition = new TailoringNewPiece
        {
            AddOperationId = Guid.NewGuid(), ProductTypeId = productType, FabricCode = fabric,
            Measurements = sizes, OfficialMeasurements = secondInput, MeasurementCostQuoteVersion = staleAddition.MeasurementCostQuoteVersion
        };
        var edit = new TailoringOrderEditRequest { EditOperationId = Guid.NewGuid(), ExpectedVersion = before.Version, AddedPieces = [addition] };
        await AssertStaleAsync(await http.PostAsJsonAsync(editPath, edit));
        Assert.Single((await http.GetFromJsonAsync<TailoringOrderEditSnapshot>(editPath))!.Pieces);
        Assert.Equal(startingStock - firstConsumption, await AvailableStockAsync());
        using var addResponse = await http.PostAsJsonAsync(editPath, edit with
        {
            AddedPieces = [addition with { MeasurementCostQuoteVersion = second.MeasurementCostQuoteVersion }]
        });
        Assert.Equal(HttpStatusCode.OK, addResponse.StatusCode);
        var added = (await addResponse.Content.ReadFromJsonAsync<TailoringOrderEditSnapshot>())!;
        var addedId = added.AddedPieceIds[addition.AddOperationId];
        Assert.Equal(Money(first.FinalPriceTotal!.Value) + Money(second.FinalPriceTotal!.Value), added.Order.TotalAmount);
        Assert.Equal(originalSnapshot, await AssertSnapshotAsync(originalPiece.PieceId, first));
        await AssertSnapshotAsync(addedId, second);
        var addedPiece = Assert.Single(added.Pieces, piece => piece.PieceId == addedId);
        var secondConsumption = await AssertFabricPostingAsync(addedPiece.OrderItemId);
        Assert.Equal(firstConsumption, secondConsumption);
        Assert.Equal(startingStock - firstConsumption - secondConsumption, await AvailableStockAsync());
        Assert.Equal(wagesBefore, await ReadWageSnapshotAsync(connection));

        var employee = Assert.IsType<int>(await ScalarAsync("""
            SELECT TOP(1) a.EmployeeId FROM dbo.EmployeePieceRateAssignments a
            JOIN dbo.Employees e ON e.EmployeeID=a.EmployeeId WHERE e.IsActive=1 AND a.IsActive=1
                AND a.PieceType=@key AND a.Stage='Cutting' AND (a.EffectiveFrom IS NULL OR a.EffectiveFrom<=SYSUTCDATETIME())
                AND (a.EffectiveTo IS NULL OR a.EffectiveTo>=SYSUTCDATETIME()) ORDER BY a.EffectiveFrom DESC,a.EmployeePieceRateAssignmentId DESC;
            """, pieceType));
        var expectedRate = Assert.IsType<decimal>(await ScalarAsync("""
            SELECT r.WageRate+a.Rate FROM dbo.PieceWageRates r CROSS APPLY
                (SELECT TOP(1) a.Rate FROM dbo.EmployeePieceRateAssignments a WHERE a.EmployeeId=@employee AND a.PieceType=r.PieceType
                    AND a.Stage=r.Stage AND a.IsActive=1 AND (a.EffectiveFrom IS NULL OR a.EffectiveFrom<=SYSUTCDATETIME())
                    AND (a.EffectiveTo IS NULL OR a.EffectiveTo>=SYSUTCDATETIME()) ORDER BY a.EffectiveFrom DESC,a.EmployeePieceRateAssignmentId DESC) a
            WHERE r.PieceType=@key AND r.Stage='Cutting' AND r.IsActive=1;
            """, pieceType, employee));
        var route = ProductionTrackingEngine.GetRoute(productType);
        Assert.Contains("Cutting", route);
        foreach (var pieceId in new[] { originalPiece.PieceId, addedId })
        {
            foreach (var previousStage in route.TakeWhile(stage => stage != "Cutting"))
            {
                var transition = await production.AdvancePieceStageAsync(new(pieceId, null, pieceType, previousStage,
                    EmployeeScannerRequestGuard.MobileEmployeeScannerCode, employee.ToString(System.Globalization.CultureInfo.InvariantCulture), orderReference, productType), default);
                Assert.NotNull(transition);
                Assert.True(transition.Updated, transition.Message);
            }
            Assert.Equal(0, await ScalarAsync("SELECT COUNT(*) FROM dbo.PieceWageRecords WHERE PieceID=@key", pieceId));
            var stage = await production.AdvancePieceStageAsync(new(pieceId, null, pieceType, "Cutting",
                EmployeeScannerRequestGuard.MobileEmployeeScannerCode, employee.ToString(System.Globalization.CultureInfo.InvariantCulture), orderReference, productType), default);
            Assert.NotNull(stage);
            Assert.True(stage.Updated, stage.Message);
            Assert.Equal(1, await ScalarAsync("""
                SELECT COUNT(*) FROM dbo.PieceWageRecords w JOIN dbo.TrackingEvents e ON e.TrackingEventID=w.TrackingEventID AND e.PieceID=w.PieceID
                WHERE w.PieceID=@key AND w.EmployeeId=@employee AND w.Stage='Cutting' AND w.Quantity=1
                    AND w.WageRate=@rate AND w.TotalWage=@rate AND w.Status='PendingPayroll' AND w.PayrollRecordId IS NULL AND w.PayrollPeriodId IS NULL;
                """, pieceId, employee, expectedRate));
            Assert.Equal(1, await ScalarAsync("SELECT COUNT(*) FROM dbo.PieceWageRecords WHERE PieceID=@key", pieceId));
        }
        Assert.Equal(wagesBefore, await ReadWageSnapshotAsync(connection, created.OrderId));
        Assert.Equal(historicalPrices, await ScalarAsync(historicalPricesSql, legacyCutoff));
        Assert.Equal(startingStock - firstConsumption - secondConsumption, await AvailableStockAsync());

        async Task<PieceCostManagementDto> ReadLegacyCostsAsync() => Assert.Single(
            (await http.GetFromJsonAsync<PieceCostManagementDto[]>(legacyListPath))!, item => item.ProductTypeId == productType);

        Task<object?> ReadLegacyWriteStateAsync() => ScalarAsync("""
            SELECT CONVERT(varchar(64), HASHBYTES('SHA2_256', (
            SELECT (SELECT * FROM dbo.PricingCostMatrices WHERE ProductTypeId=@key ORDER BY CostMatrixId FOR JSON PATH, INCLUDE_NULL_VALUES) AS Matrices,
                   (SELECT item.* FROM dbo.PricingCostMatrixItems item JOIN dbo.PricingCostMatrices matrix ON matrix.CostMatrixId=item.CostMatrixId
                WHERE matrix.ProductTypeId=@key ORDER BY item.CostMatrixId,item.CostItemId FOR JSON PATH, INCLUDE_NULL_VALUES) AS MatrixItems,
               (SELECT * FROM dbo.PricingCostItems ORDER BY CostItemId FOR JSON PATH, INCLUDE_NULL_VALUES) AS CostItems,
                   (SELECT * FROM dbo.System_Settings WHERE SettingName LIKE N'MonthlyFixedCost%' OR SettingName LIKE N'Pricing.MeasurementCost.RequiredGroups.%'
                ORDER BY SettingName FOR JSON PATH, INCLUDE_NULL_VALUES) AS Settings,
                   (SELECT * FROM dbo.PricingAuditLogs WHERE EntityType=N'ProductType' AND EntityId=CONVERT(nvarchar(30),@key)
                ORDER BY PerformedAt,Action FOR JSON PATH, INCLUDE_NULL_VALUES) AS AuditLog
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)), 2);
            """, productType);

        static UpdatePieceCostManagementDto LegacyUpdate(PieceCostManagementDto costs, decimal sewingDelta, decimal otherDelta = 0) => new()
        {
            ExpectedVersion = costs.Version,
            SewingCost = costs.SewingCost + sewingDelta,
            ConsumablesCost = costs.ConsumablesCost + otherDelta,
            IroningAndPackagingCost = costs.IroningAndPackagingCost + otherDelta,
            FixedOperatingCost = costs.FixedOperatingCost + otherDelta,
            MonthlyRent = costs.MonthlyRent + otherDelta,
            MonthlySalaries = costs.MonthlySalaries + otherDelta,
            MonthlyElectricity = costs.MonthlyElectricity + otherDelta,
            MonthlyWater = costs.MonthlyWater + otherDelta,
            MonthlyInternet = costs.MonthlyInternet + otherDelta,
            MonthlyDepreciation = costs.MonthlyDepreciation + otherDelta
        };

        async Task<decimal> AvailableStockAsync() => Assert.IsType<decimal>(await ScalarAsync("""
            SELECT f.AvailableQuantity FROM dbo.InventoryItemFoundation f JOIN dbo.InventoryItems i ON i.InventoryItemID=f.InventoryItemId
            WHERE i.ItemCode=@key AND f.UnitId=1;
            """, fabric));

        async Task<decimal> AssertFabricPostingAsync(int orderItemId)
        {
            Assert.Equal(1, await ScalarAsync("SELECT COUNT(*) FROM dbo.FabricConsumptionSources WHERE OrderItemId=@key", orderItemId));
            var quantity = Assert.IsType<decimal>(await ScalarAsync("""
                SELECT source.ConsumedQuantity FROM dbo.FabricConsumptionSources source
                JOIN dbo.InventoryTransactions movement ON movement.TransactionID=source.InventoryTransactionId
                JOIN dbo.AccountingEvents eventRow ON eventRow.AccountingEventId=source.AccountingEventId
                WHERE source.OrderItemId=@key AND source.UnitId=1 AND movement.TransactionType=N'FabricInventoryConsumed'
                    AND movement.Quantity=source.ConsumedQuantity AND movement.TotalCostImpact=-source.OperationalAmount
                    AND source.PostingAmount=ROUND(source.OperationalAmount,2);
                """, orderItemId));
            Assert.Equal(decimal.Round(fabricEvaluation.Value / 36m, 6, MidpointRounding.AwayFromZero), quantity);
            return quantity;
        }

        static decimal Money(decimal value) => decimal.Round(value, 2, MidpointRounding.AwayFromZero);

        async Task<PricingEngineResponseDto> QuoteAsync(IReadOnlyList<OfficialPricingMeasurement> measurements)
        {
            using var result = await http.PostAsJsonAsync("/pricing-engine/calculate?tailoring=true", new PricingEngineRequestDto
            {
                ProductTypeId = productType, FabricCode = fabric, Consumption = fabricEvaluation.Value,
                ConsumptionUnit = fabricEvaluation.Unit, OfficialMeasurements = measurements
            });
            Assert.Equal(HttpStatusCode.OK, result.StatusCode);
            return (await result.Content.ReadFromJsonAsync<PricingEngineResponseDto>())!;
        }

        static async Task AssertStaleAsync(HttpResponseMessage response)
        {
            using (response)
            {
                Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
                var error = await response.Content.ReadFromJsonAsync<JsonElement>();
                Assert.Equal(MeasurementCostQuoteStaleException.ErrorCode, error.GetProperty("code").GetString());
                Assert.Contains("حدّث السعر", error.GetProperty("message").GetString());
            }
        }

        CreateOrderDto Create(PricingEngineResponseDto quote) => new()
        {
            CustomerId = customer, RequestReference = orderReference, Items = [new()
            {
                ProductTypeId = productType, PieceType = pieceType, FabricCode = fabric,
                OfficialMeasurements = firstInput, MeasurementCostQuoteVersion = quote.MeasurementCostQuoteVersion,
                MeasurementSnapshot = System.Text.Json.JsonSerializer.Serialize(sizes)
            }]
        };

        async Task<string> AssertSnapshotAsync(int pieceId, PricingEngineResponseDto quote)
        {
            var json = Assert.IsType<string>(await ScalarAsync("""
                SELECT OriginalPricingSnapshot FROM dbo.TailoringPieceSaleValues
                WHERE PieceID=@key AND OriginalPricingSnapshot=ApprovedPricingSnapshot AND OriginalSalePrice=ApprovedSalePrice;
                """, pieceId));
            var stored = Assert.IsType<PricingEngineResponseDto>(System.Text.Json.JsonSerializer.Deserialize<PricingEngineResponseDto>(json));
            Assert.Equal(quote.MeasurementCostQuoteVersion, stored.MeasurementCostQuoteVersion);
            Assert.Equal(quote.AppliedMeasurementCostBands, stored.AppliedMeasurementCostBands);
            Assert.Equal(quote.FinalPriceTotal, stored.FinalPriceTotal);
            return json;
        }

        async Task<object?> ScalarAsync(string sql, object key, int? employeeId = null, decimal? rate = null)
        {
            await using var command = new SqlCommand(sql, connection);
            command.Parameters.AddWithValue("@key", key);
            if (employeeId is not null) command.Parameters.AddWithValue("@employee", employeeId.Value);
            if (rate is not null) command.Parameters.AddWithValue("@rate", rate.Value);
            return await command.ExecuteScalarAsync();
        }
    }

    private static MeasurementCostSettings ReadSettings(IActionResult result) =>
        Assert.IsType<MeasurementCostSettings>(Assert.IsType<OkObjectResult>(result).Value);

    private sealed class TestUserContext(string? role) : IAuthenticatedUserContext
    {
        public Task<CurrentUserDto?> GetCurrentUserAsync(CancellationToken cancellationToken = default) =>
            Task.FromResult<CurrentUserDto?>(role is null ? null : new(7, "measurement-proof", "Measurement proof", role, true, null));
    }

    private sealed class ProofHttpUserContext(IHttpContextAccessor accessor) : IAuthenticatedUserContext
    {
        public Task<CurrentUserDto?> GetCurrentUserAsync(CancellationToken cancellationToken = default)
        {
            var header = accessor.HttpContext?.Request.Headers.Authorization.ToString();
            var role = AuthenticationHeaderValue.TryParse(header, out var authorization) && authorization.Scheme == "Bearer"
                ? authorization.Parameter : null;
            return new TestUserContext(role).GetCurrentUserAsync(cancellationToken);
        }
    }

    private static async Task<string?> ReadWageSnapshotAsync(SqlConnection connection, int excludedOrderId = 0)
    {
        using var command = new SqlCommand("""
            SELECT (SELECT * FROM dbo.PieceWageRates ORDER BY PieceWageRateId FOR JSON PATH, INCLUDE_NULL_VALUES) Rates,
                   (SELECT * FROM dbo.EmployeePieceRateAssignments ORDER BY EmployeePieceRateAssignmentId FOR JSON PATH, INCLUDE_NULL_VALUES) Assignments,
                   (SELECT * FROM dbo.PieceWageRecords WHERE OrderID<>@orderId OR OrderID IS NULL ORDER BY PieceWageRecordId FOR JSON PATH, INCLUDE_NULL_VALUES) Records
            FOR JSON PATH, INCLUDE_NULL_VALUES;
            """, connection);
        command.Parameters.AddWithValue("@orderId", excludedOrderId);
        await using var reader = await command.ExecuteReaderAsync();
        var chunks = new System.Text.StringBuilder();
        while (await reader.ReadAsync())
            chunks.Append(reader.GetString(0));
        return chunks.ToString();
    }
}