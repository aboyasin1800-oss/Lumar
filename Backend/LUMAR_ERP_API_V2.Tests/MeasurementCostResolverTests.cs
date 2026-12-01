using LUMAR_ERP_API_V2.DTOs.Pricing;
using LUMAR_ERP_API_V2.Services;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class MeasurementCostResolverTests
{
    private static readonly PieceCostManagementDto Baseline =
        new(1, "A", "Item", 1700m, 100m, 200m, 300m, 0m, 0m, 0m, 0m, 0m, 0m);

    [Theory]
    [InlineData("29.9", 110)]
    [InlineData("30", 120)]
    [InlineData("30.5", 120)]
    public void AdjacentBandsUseAnExclusiveUpperBound(string input, int expected)
    {
        var value = decimal.Parse(input, System.Globalization.CultureInfo.InvariantCulture);
        var group = new PublishedMeasurementCostGroup(14, 1, 21, true,
            [new(1, 0, 30, 110, null, null), new(2, 30, 70, 120, null, null)]);
        var result = MeasurementCostResolver.Resolve(Baseline, 1, [group], [new(21, value)]);

        Assert.Equal(expected, result.Costs.ConsumablesCost);
        Assert.Equal(Baseline.SewingCost, result.Costs.SewingCost);
        Assert.Equal(Baseline.FixedOperatingCost, result.Costs.FixedOperatingCost);
    }

    [Fact]
    public void MatchesIndependentFieldsAndUsesSharedSewing()
    {
        PublishedMeasurementCostGroup[] groups =
        [
            new(14, 1, 21, true, [new(1, 40, 50, 130, null, null)]),
            new(15, 2, 22, true, [new(2, 36, 41, null, 220, 320), new(3, 41, 70, null, 230, 330)])
        ];
        var result = MeasurementCostResolver.Resolve(Baseline with { SewingCost = 1800 }, 3, groups, [new(21, 44), new(22, 38)]);

        Assert.Equal(1800, result.Costs.SewingCost);
        Assert.Equal(130, result.Costs.ConsumablesCost);
        Assert.Equal(220, result.Costs.IroningAndPackagingCost);
        Assert.Equal(320, result.Costs.FixedOperatingCost);
        Assert.Equal(new long[] { 1, 2 }, result.AppliedBands.Select(band => band.BandId));
    }

    [Fact]
    public void RequiredGroupDoesNotFallBackWhenInputOrConfigurationIsInvalid()
    {
        var group = new PublishedMeasurementCostGroup(14, 1, 21, true, [new(1, 52, 70, 110, null, null)]);

        Assert.Equal(Baseline, MeasurementCostResolver.Resolve(Baseline, 0, [], null).Costs);
        Assert.Equal(110, MeasurementCostResolver.Resolve(Baseline, 1, [group], [new(21, 69.9999m)]).Costs.ConsumablesCost);
        Assert.Throws<MeasurementCostException>(() => MeasurementCostResolver.Resolve(Baseline, 1, [group], null));
        Assert.Throws<MeasurementCostException>(() => MeasurementCostResolver.Resolve(Baseline, 1, [group], [new(21, 70)]));
        Assert.Throws<MeasurementCostException>(() => MeasurementCostResolver.Resolve(Baseline, 1, [group], [new(21, 60), new(21, 60)]));
        Assert.Throws<MeasurementCostException>(() => MeasurementCostResolver.Resolve(Baseline, 1, [group with { IsCurrentField = false }], [new(21, 60)]));
        Assert.Throws<MeasurementCostException>(() => MeasurementCostResolver.Resolve(Baseline, 1, [], [new(21, 60)]));
    }

    [Theory]
    [InlineData(29)]
    [InlineData(31)]
    public void RejectsOverlapAndGapEvenAwayFromCurrentMeasurement(int nextMinimum)
    {
        var group = new PublishedMeasurementCostGroup(14, 1, 21, true,
            [new(1, 0, 30, 110, null, null), new(2, nextMinimum, 70, 120, null, null)]);

        Assert.Throws<MeasurementCostException>(() => MeasurementCostResolver.Resolve(Baseline, 1, [group], [new(21, 10)]));
    }
}