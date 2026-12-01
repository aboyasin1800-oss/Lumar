using LUMAR_ERP_API_V2.DTOs.Pricing;

namespace LUMAR_ERP_API_V2.Services;

public sealed record OfficialPricingMeasurement(int MeasurementFieldId, decimal Value);

public sealed record MeasurementCostBand(
    long BandId, decimal Minimum, decimal Maximum, decimal? ConsumablesCost,
    decimal? IroningAndPackagingCost, decimal? FixedOperatingCost);

public sealed record PublishedMeasurementCostGroup(
    long GroupVersionId, int GroupNumber, int MeasurementFieldId, bool IsCurrentField,
    IReadOnlyList<MeasurementCostBand> Bands);

public sealed record AppliedMeasurementCostBand(
    int GroupNumber, long GroupVersionId, long BandId, int MeasurementFieldId,
    decimal Measurement, decimal Minimum, decimal Maximum);

public sealed record MeasurementOperatingCosts(
    PieceCostManagementDto Costs, IReadOnlyList<AppliedMeasurementCostBand> AppliedBands, int? CostMatrixId = null);

public sealed class MeasurementCostException(string message) : Exception(message);

public static class MeasurementCostResolver
{
    public static MeasurementOperatingCosts Resolve(
        PieceCostManagementDto baseline, int requiredGroups,
        IReadOnlyList<PublishedMeasurementCostGroup> versions, IReadOnlyList<OfficialPricingMeasurement>? measurements)
    {
        if (requiredGroups is < 0 or > 3)
            throw new MeasurementCostException("إعداد تفعيل قواعد التكاليف غير صالح.");
        if (requiredGroups == 0)
            return new(baseline, []);

        var result = baseline;
        var applied = new List<AppliedMeasurementCostBand>(2);
        for (var groupNumber = 1; groupNumber <= 2; groupNumber++)
        {
            if ((requiredGroups & (1 << (groupNumber - 1))) == 0)
                continue;

            var groups = versions.Where(group => group.GroupNumber == groupNumber).ToArray();
            if (groups.Length != 1 || !groups[0].IsCurrentField || !ValidBands(groupNumber, groups[0].Bands))
                throw new MeasurementCostException($"إعداد قواعد التكلفة للمجموعة {groupNumber} غير صالح. راجع القياس الرسمي والنطاقات المنشورة.");

            var group = groups[0];
            var inputs = measurements?.Where(input => input.MeasurementFieldId == group.MeasurementFieldId).ToArray() ?? [];
            if (inputs.Length != 1 || !ValidNumber(inputs[0].Value, allowZero: true))
                throw new MeasurementCostException($"القياس الرسمي المطلوب للمجموعة {groupNumber} مفقود أو غير صالح أو مكرر.");

            var value = inputs[0].Value;
            var matches = group.Bands.Where(band => band.Minimum <= value && value < band.Maximum).ToArray();
            if (matches.Length != 1)
                throw new MeasurementCostException($"لا يوجد نطاق تكلفة واحد مطابق لقياس المجموعة {groupNumber}.");

            var match = matches[0];
            result = groupNumber == 1
                ? result with { ConsumablesCost = match.ConsumablesCost!.Value }
                : result with
                {
                    IroningAndPackagingCost = match.IroningAndPackagingCost!.Value,
                    FixedOperatingCost = match.FixedOperatingCost!.Value
                };
            applied.Add(new(groupNumber, group.GroupVersionId, match.BandId, group.MeasurementFieldId,
                value, match.Minimum, match.Maximum));
        }

        return new(result, applied);
    }

    public static bool ValidBands(int groupNumber, IReadOnlyList<MeasurementCostBand> bands)
    {
        if (bands.Count == 0 || groupNumber is < 1 or > 2)
            return false;

        decimal? previousMaximum = null;
        foreach (var band in bands.OrderBy(item => item.Minimum))
        {
            if (!ValidNumber(band.Minimum, allowZero: true) || !ValidNumber(band.Maximum) ||
                band.Minimum >= band.Maximum || (previousMaximum.HasValue && previousMaximum != band.Minimum))
                return false;

            if (groupNumber == 1
                ? !ValidNumber(band.ConsumablesCost) || band.IroningAndPackagingCost.HasValue || band.FixedOperatingCost.HasValue
                : band.ConsumablesCost.HasValue || !ValidNumber(band.IroningAndPackagingCost) || !ValidNumber(band.FixedOperatingCost))
                return false;

            previousMaximum = band.Maximum;
        }

        return true;
    }

    public static bool ValidNumber(decimal? value, bool allowZero = false) =>
        value is decimal number && number >= 0m && (allowZero || number > 0m) &&
        number <= 99999999999999.9999m && number == decimal.Round(number, 4);
}