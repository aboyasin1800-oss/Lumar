using LUMAR_ERP_API_V2.DTOs.Finance;
using LUMAR_ERP_API_V2.Repositories;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class FinancialProfitLossRepositoryTests
{
    [Fact]
    public void CalculateProfitLoss_UsesFullCostAndSeparatesPostedExpenses()
    {
        var costs = new FinancialCostBreakdownDto(7158.33m, 13100m, 800m, 800m, 3250m, 0m, 0m, 0m);

        var result = FinanceRepository.CalculateProfitLoss(31000m, 7258.33m, 7158.33m, costs, true);

        Assert.Equal(25108.33m, result.CostOfGoodsSold);
        Assert.Equal(5891.67m, result.GrossProfit);
        Assert.Equal(100m, result.OtherExpenses);
        Assert.Equal(5791.67m, result.NetProfit);
        Assert.True(result.IsCostComplete);
    }

    [Fact]
    public void CalculateProfitLoss_KeepsUnprovenExpenseInOtherExpenses()
    {
        var costs = new FinancialCostBreakdownDto(80m, 100m, 10m, 10m, 20m, 40m, 30m, 0m);

        var result = FinanceRepository.CalculateProfitLoss(1000m, 250m, 150m, costs, false);

        Assert.Equal(290m, result.CostOfGoodsSold);
        Assert.Equal(100m, result.OtherExpenses);
        Assert.Equal(610m, result.NetProfit);
        Assert.False(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_CountsEachPieceAndSeparatesLocalAndImportedSales()
    {
        var snapshot = Snapshot(100m, 50m, 5m, 5m, 10m);
        var pieces = new[]
        {
            new FinanceRepository.TailoringPiece(1, 10, 2, 101, "Delivered", true, snapshot, snapshot),
            new FinanceRepository.TailoringPiece(1, 10, 2, 102, "Delivered", true, snapshot, snapshot)
        };
        var postings = new[]
        {
            Posting(1, 35, 200m, 1),
            Posting(2, 11, 40m) with { LocalQuantity = 1m, LocalSnapshot = "{\"_pricing\":{\"fabricCostPerPiece\":15,\"operationalCostPerPiece\":25,\"fullCostPerPiece\":40}}" },
            Posting(3, 13, 30m)
        };

        var result = FinanceRepository.BuildProfitLoss(1000m, 370m, postings, pieces);

        Assert.Equal(200m, result.CostBreakdown.Fabric);
        Assert.Equal(100m, result.CostBreakdown.Sewing);
        Assert.Equal(40m, result.CostBreakdown.LocalReadyMade);
        Assert.Equal(30m, result.CostBreakdown.ImportedReadyMade);
        Assert.Equal(410m, result.CostOfGoodsSold);
        Assert.Equal(100m, result.OtherExpenses);
        Assert.Equal(490m, result.NetProfit);
        Assert.True(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_UsesPostedCostOnceWhenSnapshotIsIncomplete()
    {
        var pieces = new[] { new FinanceRepository.TailoringPiece(1, 10, 1, 101, "Delivered", true, "{}", "{}") };

        var result = FinanceRepository.BuildProfitLoss(500m, 125m, new[] { Posting(1, 35, 100m, 1) }, pieces);

        Assert.Equal(100m, result.CostBreakdown.Other);
        Assert.Equal(0m, result.CostBreakdown.Fabric);
        Assert.Equal(25m, result.OtherExpenses);
        Assert.Equal(375m, result.NetProfit);
        Assert.False(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_UsesActualReversalAndDoesNotCountDuplicateEvents()
    {
        var reversed = Posting(1, 11, 40m) with { HasReversal = true, ReversalLines = 1, ReversalExpense = -40m, Status = "Reversed" };

        var result = FinanceRepository.BuildProfitLoss(100m, 10m, new[] { reversed, reversed }, Array.Empty<FinanceRepository.TailoringPiece>());

        Assert.Equal(0m, result.CostOfGoodsSold);
        Assert.Equal(10m, result.OtherExpenses);
        Assert.Equal(90m, result.NetProfit);
        Assert.False(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_DoesNotTreatMissingSourceAsCostOfSales()
    {
        var unlinked = Posting(1, 11, 40m) with { SourceAmount = null };

        var result = FinanceRepository.BuildProfitLoss(100m, 40m, new[] { unlinked }, Array.Empty<FinanceRepository.TailoringPiece>());

        Assert.Equal(0m, result.CostOfGoodsSold);
        Assert.Equal(40m, result.OtherExpenses);
        Assert.Equal(60m, result.NetProfit);
        Assert.False(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_CombinesSevenHistoricalSnapshots()
    {
        var costs = new[]
        {
            (28, 30, 1833.33333000m, 5000m, 150m, 150m, 700m),
            (28, 31, 899.99999640m, 620m, 150m, 100m, 500m),
            (28, 32, 1405.55555300m, 620m, 100m, 100m, 500m),
            (29, 33, 1069.44444250m, 5000m, 150m, 150m, 500m),
            (29, 34, 483.33333140m, 620m, 100m, 100m, 400m),
            (29, 35, 580.55555450m, 620m, 50m, 100m, 350m),
            (29, 36, 886.11110950m, 620m, 100m, 100m, 300m)
        };
        var pieces = costs.Select((row, index) =>
        {
            var snapshot = Snapshot(row.Item3, row.Item4, row.Item5, row.Item6, row.Item7);
            return new FinanceRepository.TailoringPiece(row.Item1, row.Item2, 1, index + 1, "Delivered", true, snapshot, snapshot);
        }).ToArray();
        var postings = new[] { Posting(172, 35, 3019.44m, 29), Posting(173, 35, 4138.89m, 28) };

        var result = FinanceRepository.BuildProfitLoss(31000m, 7258.33m, postings, pieces);

        Assert.Equal(7158.33m, result.CostBreakdown.Fabric);
        Assert.Equal(13100m, result.CostBreakdown.Sewing);
        Assert.Equal(800m, result.CostBreakdown.Consumables);
        Assert.Equal(800m, result.CostBreakdown.IroningAndPackaging);
        Assert.Equal(3250m, result.CostBreakdown.FixedOperating);
        Assert.Equal(25108.33m, result.CostOfGoodsSold);
        Assert.Equal(100m, result.OtherExpenses);
        Assert.Equal(5791.67m, result.NetProfit);
        Assert.True(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_UsesCompleteMatchingLocalSnapshotOnce()
    {
        const string snapshot = "{\"_pricing\":{\"fabricCostPerPiece\":5,\"sewingCost\":6,\"consumablesCost\":3,\"ironingAndPackagingCost\":2,\"fixedOperatingCost\":4,\"fullCostPerPiece\":20}}";
        var posting = Posting(1, 11, 20m) with { LocalQuantity = 1m, LocalSnapshot = snapshot };

        var result = FinanceRepository.BuildProfitLoss(50m, 20m, new[] { posting }, Array.Empty<FinanceRepository.TailoringPiece>());

        Assert.Equal(5m, result.CostBreakdown.Fabric);
        Assert.Equal(6m, result.CostBreakdown.Sewing);
        Assert.Equal(0m, result.CostBreakdown.LocalReadyMade);
        Assert.Equal(20m, result.CostOfGoodsSold);
        Assert.Equal(30m, result.NetProfit);
        Assert.True(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_DoesNotUseConflictingSnapshots()
    {
        var original = Snapshot(100m, 50m, 5m, 5m, 10m);
        var approved = Snapshot(100m, 60m, 5m, 5m, 10m);
        var pieces = new[] { new FinanceRepository.TailoringPiece(1, 10, 1, 101, "Delivered", true, original, approved) };

        var result = FinanceRepository.BuildProfitLoss(500m, 125m, new[] { Posting(1, 35, 100m, 1) }, pieces);

        Assert.Equal(100m, result.CostBreakdown.Other);
        Assert.Equal(0m, result.CostBreakdown.Sewing);
        Assert.Equal(375m, result.NetProfit);
        Assert.False(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_DoesNotInventAReversalFromStatus()
    {
        var posting = Posting(1, 35, 100m, 1) with { Status = "Reversed" };

        var result = FinanceRepository.BuildProfitLoss(500m, 125m, new[] { posting }, Array.Empty<FinanceRepository.TailoringPiece>());

        Assert.Equal(100m, result.CostBreakdown.Other);
        Assert.Equal(25m, result.OtherExpenses);
        Assert.Equal(375m, result.NetProfit);
        Assert.False(result.IsCostComplete);
    }

    [Fact]
    public void BuildProfitLoss_PreservesPerOrderPostedFabricRounding()
    {
        var snapshot = Snapshot(0.005m, 0m, 0m, 0m, 0m);
        var pieces = new[]
        {
            new FinanceRepository.TailoringPiece(1, 10, 1, 101, "Delivered", true, snapshot, snapshot),
            new FinanceRepository.TailoringPiece(2, 20, 1, 201, "Delivered", true, snapshot, snapshot)
        };
        var postings = new[] { Posting(1, 35, 0.01m, 1), Posting(2, 35, 0.01m, 2) };

        var result = FinanceRepository.BuildProfitLoss(1m, 0.02m, postings, pieces);

        Assert.Equal(0.02m, result.CostBreakdown.Fabric);
        Assert.Equal(0.02m, result.CostOfGoodsSold);
        Assert.Equal(0.98m, result.NetProfit);
        Assert.True(result.IsCostComplete);
    }

    private static FinanceRepository.CostPosting Posting(long eventId, byte type, decimal amount, int? orderId = null) =>
        new(eventId, type, amount, amount, orderId, amount, 0m, 1, 0, false, "Posted");

    private static string Snapshot(decimal fabric, decimal sewing, decimal consumables, decimal ironing, decimal fixedOperating) =>
        System.Text.Json.JsonSerializer.Serialize(new
        {
            FabricCostPerPiece = fabric,
            SewingCost = sewing,
            ConsumablesCost = consumables,
            IroningAndPackagingCost = ironing,
            FixedOperatingCost = fixedOperating,
            FullCostPerPiece = fabric + sewing + consumables + ironing + fixedOperating
        });
}