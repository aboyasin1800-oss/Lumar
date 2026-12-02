using LUMAR_ERP_API_V2.Utilities;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class PricingEngineCalculatorTests
{
    [Fact]
    public void Preserves_independent_official_piece_prices_and_fixed_discount_shares()
    {
        var values = PricingEngineCalculator.AllocatePieceValues([20000m, 15406.25m], 1000m);

        Assert.Equal(20000m, values[0].SalePrice);
        Assert.Equal(15406.25m, values[1].SalePrice);
        Assert.Equal(35406.25m, values.Sum(value => value.SalePrice));
        Assert.Equal(1000m, values.Sum(value => value.DiscountShare));
        Assert.All(values, value => Assert.InRange(value.DiscountShare, 0m, value.SalePrice));
        var added = PricingEngineCalculator.AllocatePieceValues([15406.25m], 0m);
        Assert.Equal(0m, added[0].DiscountShare);
    }

    [Fact]
    public void Piece_allocations_preserve_money_totals_when_unit_prices_have_fractional_cents()
    {
        var values = PricingEngineCalculator.AllocatePieceValues([0.335m, 0.335m, 0.335m], 0.50m);

        Assert.Equal(1.01m, values.Sum(value => value.SalePrice));
        Assert.Equal(0.50m, values.Sum(value => value.DiscountShare));
        Assert.All(values, value => Assert.InRange(value.SalePrice, 0.33m, 0.34m));
        Assert.All(values, value => Assert.Equal(value.DiscountShare, decimal.Round(value.DiscountShare, 2)));
    }

    [Fact]
    public void Piece_allocations_reject_invalid_prices_and_discount()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => PricingEngineCalculator.AllocatePieceValues([-1m], 0m));
        Assert.Throws<ArgumentOutOfRangeException>(() => PricingEngineCalculator.AllocatePieceValues([10m], 11m));
        Assert.Throws<ArgumentOutOfRangeException>(() => PricingEngineCalculator.AllocatePieceValues([10m], -1m));
        Assert.Throws<ArgumentOutOfRangeException>(() => PricingEngineCalculator.AllocatePieceValues([10m], 0.001m));
    }

    [Fact]
    public void Applies_piece_profit_then_global_profit()
    {
        var result = PricingEngineCalculator.Calculate(
            consumptionPerPiece: 0,
            inchPrice: 0,
            sewingCost: 8000,
            consumablesCost: 0,
            ironingAndPackagingCost: 0,
            fixedOperatingCost: 0,
            pieceProfitPercentage: 20,
            globalProfitPercentage: 10,
            quantity: 1);

        Assert.Equal(8000m, result.FullCostPerPiece);
        Assert.Equal(1600m, result.PieceProfitValuePerPiece);
        Assert.Equal(9600m, result.PriceAfterPieceProfitPerPiece);
        Assert.Equal(960m, result.GlobalProfitValuePerPiece);
        Assert.Equal(10560m, result.FinalPricePerPiece);
    }

    public static TheoryData<int, int, decimal, decimal, decimal> ReferenceCostProfitScenarios => new()
    {
        { 0, 0, 0m, 0m, 2001.1111095m },
        { 20, 0, 400.2222219m, 0m, 2401.3333314m },
        { 0, 35, 0m, 700.388888325m, 2701.499997825m },
        { 20, 35, 400.2222219m, 840.46666599m, 3241.79999739m },
        { 10, 20, 200.11111095m, 440.24444409m, 2641.46666454m }
    };

    [Theory]
    [MemberData(nameof(ReferenceCostProfitScenarios))]
    public void Reference_full_cost_is_constant_when_only_profits_change(
        int pieceProfitPercentage, int globalProfitPercentage, decimal expectedPieceProfit,
        decimal expectedGlobalProfit, decimal expectedSalePrice)
    {
        const decimal expectedFullCost = 2001.1111095m;

        var result = PricingEngineCalculator.Calculate(
            consumptionPerPiece: 29m,
            inchPrice: 30.5555555m,
            sewingCost: 620m,
            consumablesCost: 70m,
            ironingAndPackagingCost: 75m,
            fixedOperatingCost: 350m,
            pieceProfitPercentage: pieceProfitPercentage,
            globalProfitPercentage: globalProfitPercentage,
            quantity: 1);

        Assert.Equal(1115m, result.OperationalCostPerPiece);
        Assert.Equal(886.1111095m, result.FabricCostPerPiece);
        Assert.Equal(886.11m, decimal.Round(result.FabricCostPerPiece, 2));
        Assert.Equal(expectedFullCost, result.FullCostPerPiece);
        Assert.Equal(2001.11m, decimal.Round(result.FullCostPerPiece, 2));
        Assert.Equal(expectedPieceProfit, result.PieceProfitValuePerPiece);
        Assert.Equal(expectedFullCost + expectedPieceProfit, result.PriceAfterPieceProfitPerPiece);
        Assert.Equal(expectedGlobalProfit, result.GlobalProfitValuePerPiece);
        Assert.Equal(expectedSalePrice, result.FinalPricePerPiece);
    }

    [Fact]
    public void Accepts_zero_global_profit_and_two_hundred_percent_piece_profit()
    {
        var result = PricingEngineCalculator.Calculate(
            consumptionPerPiece: 0,
            inchPrice: 0,
            sewingCost: 8000,
            consumablesCost: 0,
            ironingAndPackagingCost: 0,
            fixedOperatingCost: 0,
            pieceProfitPercentage: 200,
            globalProfitPercentage: 0,
            quantity: 1);

        Assert.Equal(24000m, result.FinalPricePerPiece);
    }

    [Fact]
    public void Calculates_fabric_and_total_values_per_piece_and_quantity()
    {
        var result = PricingEngineCalculator.Calculate(
            consumptionPerPiece: 65,
            inchPrice: 2,
            sewingCost: 100,
            consumablesCost: 20,
            ironingAndPackagingCost: 30,
            fixedOperatingCost: 50,
            pieceProfitPercentage: 0,
            globalProfitPercentage: 0,
            quantity: 3);

        Assert.Equal(130m, result.FabricCostPerPiece);
        Assert.Equal(390m, result.FabricCostTotal);
        Assert.Equal(330m, result.FullCostPerPiece);
        Assert.Equal(990m, result.FullCostTotal);
        Assert.Equal(990m, result.FinalPriceTotal);
    }

    [Theory]
    [InlineData(-1, 0, 1, "pieceProfitPercentage")]
    [InlineData(0, -1, 1, "globalProfitPercentage")]
    [InlineData(0, 0, 0, "quantity")]
    [InlineData(0, 0, -1, "quantity")]
    public void Rejects_negative_percentages_and_nonpositive_quantity(
        int pieceProfitPercentage, int globalProfitPercentage, int quantity, string parameterName)
    {
        Assert.Throws<ArgumentOutOfRangeException>(parameterName, () => PricingEngineCalculator.Calculate(
            consumptionPerPiece: 1,
            inchPrice: 1,
            sewingCost: 1,
            consumablesCost: 1,
            ironingAndPackagingCost: 1,
            fixedOperatingCost: 1,
            pieceProfitPercentage: pieceProfitPercentage,
            globalProfitPercentage: globalProfitPercentage,
            quantity: quantity));
    }
}
