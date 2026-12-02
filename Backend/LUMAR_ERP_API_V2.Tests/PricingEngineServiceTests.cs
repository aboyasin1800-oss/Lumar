using System.Reflection;
using LUMAR_ERP_API_V2.DTOs.Inventory;
using LUMAR_ERP_API_V2.DTOs.Pricing;
using LUMAR_ERP_API_V2.Repositories;
using LUMAR_ERP_API_V2.Services;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class PricingEngineServiceTests
{
    private const int ReferenceProductTypeId = 7;
    private const string ReferenceFabricCode = "FA0001";
    private const string GlobalProfitKey = "Pricing.GlobalProfitPercentage";
    private const string PieceProfitKey = "Pricing.ProductType.7.ProfitPercentage";

    [Fact]
    public async Task Reference_cost_is_unchanged_when_official_profit_settings_change()
    {
        var settings = new InMemoryProfitSettings();
        settings.Values["Pricing.ProductType.10.ProfitPercentage"] = 50m;
        var inventory = DispatchProxy.Create<IInventoryService, ReferenceFabricReadProxy>();
        var service = CreateService(settings, inventory);
        var request = CreateReferenceRequest("  fa0001  ");

        AssertReferenceQuote(await service.CalculateAsync(request, CancellationToken.None), 0m, 0m, 2001.1111095m);

        settings.Values[PieceProfitKey] = 20m;
        settings.Values[GlobalProfitKey] = 35m;
        AssertReferenceQuote(await service.CalculateAsync(request, CancellationToken.None), 20m, 35m, 3241.79999739m);

        settings.Values[PieceProfitKey] = 0m;
        AssertReferenceQuote(await service.CalculateAsync(request, CancellationToken.None), 0m, 35m, 2701.499997825m);
        Assert.Equal(new[] { "fa0001", "fa0001", "fa0001" }, ((ReferenceFabricReadProxy)inventory).RequestedCodes);
    }

    [Theory]
    [InlineData(-1, 0)]
    [InlineData(0, -1)]
    public async Task Negative_official_profit_settings_do_not_produce_a_sale_price(
        int pieceProfitPercentage, int globalProfitPercentage)
    {
        var settings = new InMemoryProfitSettings();
        settings.Values[PieceProfitKey] = pieceProfitPercentage;
        settings.Values[GlobalProfitKey] = globalProfitPercentage;

        var quote = await CreateService(settings).CalculateAsync(CreateReferenceRequest(), CancellationToken.None);

        Assert.False(quote.IsReady);
        Assert.NotEmpty(quote.Reasons);
        Assert.Null(quote.FinalPricePerPiece);
    }

    [Theory]
    [InlineData("missing")]
    [InlineData("ambiguous")]
    [InlineData("missing_price")]
    public async Task Unusable_fabric_does_not_produce_a_sale_price(string failure)
    {
        var inventory = DispatchProxy.Create<IInventoryService, ReferenceFabricReadProxy>();
        var proxy = (ReferenceFabricReadProxy)inventory;
        proxy.Fabric = failure == "missing_price" ? proxy.Fabric! with { PricePerInch = null } : null;
        proxy.IsAmbiguous = failure == "ambiguous";
        var service = CreateService(new InMemoryProfitSettings(), inventory);

        var quote = await service.CalculateAsync(CreateReferenceRequest(), CancellationToken.None);

        Assert.False(quote.IsReady);
        Assert.Single(quote.Reasons);
        Assert.Null(quote.FinalPricePerPiece);
        Assert.Equal(ReferenceFabricCode, Assert.Single(proxy.RequestedCodes));
    }

    [Fact]
    public async Task Blank_fabric_code_returns_without_opening_a_connection()
    {
        var repository = new InventoryRepository(null!, null!);

        var match = await repository.GetFabricByCodeAsync(" \t ", CancellationToken.None);

        Assert.Null(match.Fabric);
        Assert.False(match.IsAmbiguous);
    }

    private static void AssertReferenceQuote(
        PricingEngineResponseDto quote, decimal pieceProfitPercentage, decimal globalProfitPercentage, decimal salePrice)
    {
        Assert.True(quote.IsReady, string.Join(" ", quote.Reasons));
        Assert.Equal(1115m, quote.OperationalCostPerPiece);
        Assert.Equal(886.1111095m, quote.FabricCostPerPiece);
        Assert.Equal(2001.1111095m, quote.FullCostPerPiece);
        Assert.Equal(pieceProfitPercentage, quote.PieceProfitPercentage);
        Assert.Equal(globalProfitPercentage, quote.GlobalProfitPercentage);
        Assert.Equal(salePrice, quote.FinalPricePerPiece);
    }

    private static PricingEngineRequestDto CreateReferenceRequest(string fabricCode = ReferenceFabricCode) => new()
    {
        ProductTypeId = ReferenceProductTypeId,
        FabricCode = fabricCode,
        Consumption = 29m,
        ConsumptionUnit = "Inch"
    };

    private static PricingEngineService CreateService(InMemoryProfitSettings settings, IInventoryService? inventory = null) => new(
        inventory ?? DispatchProxy.Create<IInventoryService, ReferenceFabricReadProxy>(),
        new ReferencePieceCosts(),
        new PricingProfitSettingsService(settings));

    private sealed class InMemoryProfitSettings : IPricingProfitSettingsRepository
    {
        public Dictionary<string, decimal> Values { get; } = new();

        public Task<IReadOnlyDictionary<string, decimal>> GetAsync(CancellationToken cancellationToken) =>
            Task.FromResult<IReadOnlyDictionary<string, decimal>>(Values);

        public Task SetGlobalAsync(decimal value, CancellationToken cancellationToken) => throw new NotSupportedException();
        public Task SetProductTypeAsync(int productTypeId, decimal value, CancellationToken cancellationToken) =>
            throw new NotSupportedException();
    }

    private sealed class ReferencePieceCosts : IPieceCostManagementService
    {
        public Task<IReadOnlyList<PieceCostManagementDto>> GetAllAsync(
            CancellationToken cancellationToken, bool includeVersion = false) =>
            Task.FromResult<IReadOnlyList<PieceCostManagementDto>>([
                new(ReferenceProductTypeId, "PANTS", "Pants", 620m, 70m, 75m, 350m, 0m, 0m, 0m, 0m, 0m, 0m)
            ]);

        public Task<PieceCostManagementDto?> UpdateAsync(
            int productTypeId, UpdatePieceCostManagementDto request, string actor, CancellationToken cancellationToken) =>
            throw new NotSupportedException();
    }

    public class ReferenceFabricReadProxy : DispatchProxy
    {
        public FabricDto? Fabric { get; set; } = new(
            SourceTable: "InventoryItems", FabricId: 63, FabricCode: ReferenceFabricCode, FabricName: null,
            FabricPrice: null, IsActive: null, InventoryFabricCode: null, InventoryFabricName: null,
            Unit: "Yard", Color: null, CatalogNumber: "CAT0001", QuantityYard: 94.749999m, QuantityInch: null,
            TotalRollCost: null, PricePerYard: 1100m, PricePerInch: 30.5555555m, UsedQuantity: null, AvailableQuantity: null);

        public bool IsAmbiguous { get; set; }
        public List<string> RequestedCodes { get; } = [];

        protected override object? Invoke(MethodInfo? targetMethod, object?[]? args)
        {
            if (targetMethod?.Name != nameof(IInventoryService.GetFabricByCodeAsync))
                throw new NotSupportedException(targetMethod?.Name);

            RequestedCodes.Add((string)args![0]!);
            return Task.FromResult((Fabric, IsAmbiguous));
        }
    }
}