using System.Data;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Pricing;
using LUMAR_ERP_API_V2.Services;
using Microsoft.Data.SqlClient;

namespace LUMAR_ERP_API_V2.Repositories;

public sealed partial class MeasurementCostPricingRepository(ReadOnlySqlConnectionFactory connections,
    OperationalSqlConnectionFactory operationalConnections)
{
    internal const string ConfigurationPrefix = "Pricing.MeasurementCost.RequiredGroups.";

    public async Task<MeasurementOperatingCosts?> ResolveAsync(int productTypeId,
        IReadOnlyList<OfficialPricingMeasurement>? measurements, CancellationToken cancellationToken)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(cancellationToken);
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable, cancellationToken);
        var requiredGroups = await ReadRequiredGroupsAsync(connection, transaction, productTypeId, cancellationToken);
        if (requiredGroups == 0)
            return null;

        var (baseline, matrixId) = await ReadBaselineAsync(connection, transaction, productTypeId, cancellationToken);
        if (baseline is null || baseline.SewingCost <= 0 || baseline.ConsumablesCost <= 0 ||
            baseline.IroningAndPackagingCost <= 0 || baseline.FixedOperatingCost <= 0)
            throw new MeasurementCostException("أكمل التكاليف الأساسية للقطعة قبل استخدام قواعد القياسات.");

        var versions = await ReadVersionsAsync(connection, transaction, productTypeId, cancellationToken);
        var result = MeasurementCostResolver.Resolve(baseline, requiredGroups, versions, measurements) with { CostMatrixId = matrixId };
        await transaction.CommitAsync(cancellationToken);
        return result;
    }

    internal static async Task<int> ReadRequiredGroupsAsync(SqlConnection connection, SqlTransaction transaction,
        int productTypeId, CancellationToken cancellationToken)
    {
        using var command = new SqlCommand("SELECT SettingValue FROM dbo.System_Settings WHERE SettingName=@name", connection, transaction);
        command.Parameters.AddWithValue("@name", ConfigurationPrefix + productTypeId.ToString(System.Globalization.CultureInfo.InvariantCulture));
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return 0;
        var rawValue = reader.IsDBNull(0) ? null : reader.GetString(0);
        if (await reader.ReadAsync(cancellationToken) || rawValue is not ("0" or "1" or "2" or "3"))
            throw new MeasurementCostException("إعداد تفعيل قواعد التكاليف غير صالح.");
        return rawValue[0] - '0';
    }

    internal static async Task<(PieceCostManagementDto? Costs, int? MatrixId)> ReadBaselineAsync(
        SqlConnection connection, SqlTransaction transaction, int productTypeId, CancellationToken cancellationToken)
    {
        const string sql = """
            SELECT pt.Code, pt.NameAr, matrix.CostMatrixId,
                   COALESCE(SUM(CASE WHEN ci.Code=N'OP_SEWING' THEN mi.UnitCost*mi.Quantity END),0),
                   COALESCE(SUM(CASE WHEN ci.Code=N'OP_CONSUMABLES' THEN mi.UnitCost*mi.Quantity END),0),
                   COALESCE(SUM(CASE WHEN ci.Code=N'OP_IRON_PACK' THEN mi.UnitCost*mi.Quantity END),0),
                   COALESCE(SUM(CASE WHEN ci.Code=N'OP_FIXED' THEN mi.UnitCost*mi.Quantity END),0)
            FROM dbo.PricingProductTypes pt
            OUTER APPLY (SELECT TOP (1) CostMatrixId FROM dbo.PricingCostMatrices
                         WHERE ProductTypeId=pt.ProductTypeId AND Channel=N'Tailoring' AND Status=N'Active' AND IsActive=1
                         ORDER BY Version DESC, CostMatrixId DESC) matrix
            LEFT JOIN dbo.PricingCostMatrixItems mi ON mi.CostMatrixId=matrix.CostMatrixId
            LEFT JOIN dbo.PricingCostItems ci ON ci.CostItemId=mi.CostItemId AND ci.IsActive=1
            WHERE pt.ProductTypeId=@id AND pt.IsActive=1 AND pt.Category=N'Garment' AND pt.Scope IN (N'Both',N'Tailoring')
            GROUP BY pt.Code, pt.NameAr, matrix.CostMatrixId;
            """;
        using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@id", productTypeId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return (null, null);
        return (new PieceCostManagementDto(productTypeId, reader.GetString(0), reader.GetString(1),
            reader.GetDecimal(3), reader.GetDecimal(4), reader.GetDecimal(5), reader.GetDecimal(6), 0, 0, 0, 0, 0, 0),
            reader.IsDBNull(2) ? null : reader.GetInt32(2));
    }

    internal static async Task<IReadOnlyList<PublishedMeasurementCostGroup>> ReadVersionsAsync(
        SqlConnection connection, SqlTransaction transaction, int productTypeId, CancellationToken cancellationToken)
    {
        const string sql = """
            SELECT v.GroupVersionId,v.GroupNumber,v.MeasurementFieldId,
                   CONVERT(bit, CASE WHEN f.IsRequired=1 AND p.IsActive=1 AND p.Status=N'Active'
                       AND p.EffectiveFrom<=SYSDATETIME() AND (p.EffectiveTo IS NULL OR SYSDATETIME()<p.EffectiveTo)
                       AND 1=(SELECT COUNT(*) FROM dbo.PricingMeasurementProfiles activeProfile
                           WHERE activeProfile.ProductTypeId=v.ProductTypeId AND activeProfile.IsActive=1
                           AND activeProfile.Status=N'Active' AND activeProfile.EffectiveFrom<=SYSDATETIME()
                           AND (activeProfile.EffectiveTo IS NULL OR SYSDATETIME()<activeProfile.EffectiveTo))
                       THEN 1 ELSE 0 END),
                   b.BandId,b.Minimum,b.Maximum,b.ConsumablesCost,b.IroningAndPackagingCost,b.FixedOperatingCost
            FROM dbo.PricingMeasurementCostGroupVersions v
            JOIN dbo.PricingMeasurementProfiles p ON p.MeasurementProfileId=v.MeasurementProfileId
            JOIN dbo.PricingMeasurementFields f ON f.MeasurementFieldId=v.MeasurementFieldId
            LEFT JOIN dbo.PricingMeasurementCostBands b ON b.GroupVersionId=v.GroupVersionId
            WHERE v.ProductTypeId=@id AND v.RetiredAt IS NULL AND v.PublishedAt<=SYSUTCDATETIME()
            ORDER BY v.GroupVersionId,b.Minimum;
            """;
        using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@id", productTypeId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        var groups = new Dictionary<long, (PublishedMeasurementCostGroup Group, List<MeasurementCostBand> Bands)>();
        while (await reader.ReadAsync(cancellationToken))
        {
            var versionId = reader.GetInt64(0);
            if (!groups.TryGetValue(versionId, out var item))
            {
                var bands = new List<MeasurementCostBand>();
                item = (new(versionId, reader.GetByte(1), reader.GetInt32(2), reader.GetBoolean(3), bands), bands);
                groups.Add(versionId, item);
            }
            if (!reader.IsDBNull(4))
                item.Bands.Add(new(reader.GetInt64(4), reader.GetDecimal(5), reader.GetDecimal(6),
                    reader.IsDBNull(7) ? null : reader.GetDecimal(7),
                    reader.IsDBNull(8) ? null : reader.GetDecimal(8),
                    reader.IsDBNull(9) ? null : reader.GetDecimal(9)));
        }
        return groups.Values.Select(item => item.Group).ToArray();
    }
}