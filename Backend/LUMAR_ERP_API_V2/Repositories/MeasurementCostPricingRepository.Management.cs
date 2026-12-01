using System.Data;
using System.Security.Cryptography;
using System.Text.Json;
using LUMAR_ERP_API_V2.DTOs.Pricing;
using LUMAR_ERP_API_V2.Services;
using Microsoft.Data.SqlClient;

namespace LUMAR_ERP_API_V2.Repositories;

public sealed record MeasurementCostField(int MeasurementProfileId, int MeasurementFieldId, string Code, string NameAr, string Unit);
public sealed record MeasurementCostSettings(decimal SewingCost, int RequiredGroups, string Version,
    IReadOnlyList<MeasurementCostField> Fields, IReadOnlyList<PublishedMeasurementCostGroup> Groups);
public sealed record SaveSewingCost(string ExpectedVersion, decimal SewingCost);
public sealed record PublishMeasurementCostGroup(string ExpectedVersion, int MeasurementFieldId,
    bool Enabled, string Reason, IReadOnlyList<MeasurementCostBand> Bands);

public sealed partial class MeasurementCostPricingRepository
{
    public Task<MeasurementCostSettings> GetSettingsAsync(int productTypeId, CancellationToken ct) =>
        RunManagementAsync(productTypeId, null, null, ct);

    public async Task<IReadOnlyList<MeasurementCostField>> GetQuoteFieldsAsync(int productTypeId, CancellationToken ct)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(ct);
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        var mask = await ReadRequiredGroupsAsync(connection, transaction, productTypeId, ct);
        if (mask == 0)
            return [];

        var (settings, _, _) = await ReadSettingsAsync(connection, transaction, productTypeId, ct);
        var requiredFields = settings.Groups.Where(group => (mask & (1 << (group.GroupNumber - 1))) != 0)
            .Select(group => group.MeasurementFieldId).ToHashSet();
        return settings.Fields.Where(field => requiredFields.Contains(field.MeasurementFieldId)).ToArray();
    }

    public Task<MeasurementCostSettings> SaveSewingAsync(int productTypeId, SaveSewingCost request, string actor, CancellationToken ct)
    {
        ValidateSewingCost(request.SewingCost);
        return RunManagementAsync(productTypeId, request.ExpectedVersion, (connection, transaction, settings, matrixId) =>
            WriteSewingAsync(connection, transaction, productTypeId, matrixId, settings.SewingCost, request.SewingCost, actor, ct), ct);
    }

    internal static void ValidateSewingCost(decimal sewingCost)
    {
        if (!MeasurementCostResolver.ValidNumber(sewingCost))
            throw new MeasurementCostException("أدخل تكلفة خياطة موجبة بدقة لا تتجاوز أربع منازل عشرية.");
    }

    internal static async Task WriteSewingAsync(SqlConnection connection, SqlTransaction transaction,
        int productTypeId, int? matrixId, decimal previousCost, decimal sewingCost, string actor, CancellationToken ct)
    {
        const string sql = """
                IF @matrixId IS NULL
                BEGIN
                    INSERT dbo.PricingCostMatrices (ProductTypeId,Name,Channel,Version,Status,EffectiveFrom,IsActive,ChangeReason,CreatedBy,CreatedAt)
                    SELECT @id,N'Tailoring sewing cost',N'Tailoring',ISNULL(MAX(Version),0)+1,N'Active',SYSDATETIME(),1,N'Sewing cost',@actor,SYSDATETIME()
                    FROM dbo.PricingCostMatrices WHERE ProductTypeId=@id AND Channel=N'Tailoring';
                    SET @matrixId=CONVERT(int,SCOPE_IDENTITY());
                END;
                DECLARE @item int=(SELECT CostItemId FROM dbo.PricingCostItems WHERE Code=N'OP_SEWING' AND IsActive=1);
                IF @item IS NULL THROW 51001, 'Missing active OP_SEWING catalog entry', 1;
                DELETE dbo.PricingCostMatrixItems WHERE CostMatrixId=@matrixId AND CostItemId=@item;
                INSERT dbo.PricingCostMatrixItems(CostMatrixId,CostItemId,Quantity,UnitCost,AllocationPercentage,Sequence)
                VALUES(@matrixId,@item,1,@cost,0,1);
                INSERT dbo.PricingAuditLogs(EntityType,EntityId,Action,BeforeJson,AfterJson,Reason,PerformedBy,PerformedAt)
                VALUES(N'ProductType',CONVERT(nvarchar(30),@id),N'SewingCost',@before,@after,N'Sewing cost',@actor,SYSDATETIME());
            """;
        await ExecuteAsync(connection, transaction, sql, ct, ("@id", productTypeId), ("@matrixId", matrixId),
            ("@cost", sewingCost), ("@actor", actor),
            ("@before", JsonSerializer.Serialize(new { SewingCost = previousCost })),
            ("@after", JsonSerializer.Serialize(new { SewingCost = sewingCost })));
    }

    public Task<MeasurementCostSettings> PublishAsync(int productTypeId, int groupNumber,
        PublishMeasurementCostGroup request, string actor, CancellationToken ct)
    {
        if (groupNumber is < 1 or > 2 || string.IsNullOrWhiteSpace(request.Reason) || request.Reason.Length > 400 ||
            (request.Enabled && (request.Bands is null || !MeasurementCostResolver.ValidBands(groupNumber, request.Bands))))
            throw new MeasurementCostException("تحقق من حدود النطاقات المتصلة وقيم التكلفة وسبب التغيير.");

        return RunManagementAsync(productTypeId, request.ExpectedVersion, async (connection, transaction, settings, _) =>
        {
            var groupBit = 1 << (groupNumber - 1);
            var mask = request.Enabled ? settings.RequiredGroups | groupBit : settings.RequiredGroups & ~groupBit;
            var field = settings.Fields.SingleOrDefault(item => item.MeasurementFieldId == request.MeasurementFieldId);
            if (request.Enabled)
            {
                var (baseline, _) = await ReadBaselineAsync(connection, transaction, productTypeId, ct);
                if (field is null || baseline is null || baseline.SewingCost <= 0 || baseline.ConsumablesCost <= 0 ||
                    baseline.IroningAndPackagingCost <= 0 || baseline.FixedOperatingCost <= 0)
                    throw new MeasurementCostException("أكمل التكاليف الأساسية واختر قياسًا رسميًا حاليًا قبل النشر.");
            }

            const string publishSql = """
                DECLARE @now datetime2=SYSUTCDATETIME();
                UPDATE dbo.PricingMeasurementCostGroupVersions SET RetiredAt=@now
                WHERE ProductTypeId=@id AND GroupNumber=@group AND RetiredAt IS NULL;
                IF @enabled=1
                BEGIN
                    DECLARE @version int=(SELECT ISNULL(MAX(Version),0)+1 FROM dbo.PricingMeasurementCostGroupVersions
                                          WHERE ProductTypeId=@id AND GroupNumber=@group);
                    INSERT dbo.PricingMeasurementCostGroupVersions(ProductTypeId,MeasurementProfileId,MeasurementFieldId,GroupNumber,Version,PublishedAt,PublishedBy,ChangeReason)
                    OUTPUT inserted.GroupVersionId
                    VALUES (@id,@profile,@field,@group,@version,@now,@actor,@reason);
                END;
                """;
            var versionId = await ExecuteAsync(connection, transaction, publishSql, ct, ("@id", productTypeId),
                ("@group", groupNumber), ("@enabled", request.Enabled), ("@profile", field?.MeasurementProfileId),
                ("@field", field?.MeasurementFieldId), ("@actor", actor), ("@reason", request.Reason.Trim()));
            if (request.Enabled)
            {
                foreach (var band in request.Bands)
                    await ExecuteAsync(connection, transaction, """
                        INSERT dbo.PricingMeasurementCostBands(GroupVersionId,GroupNumber,Minimum,Maximum,ConsumablesCost,IroningAndPackagingCost,FixedOperatingCost)
                        VALUES(@version,@group,@min,@max,@consumables,@ironing,@fixed);
                        """, ct, ("@version", versionId), ("@group", groupNumber), ("@min", band.Minimum), ("@max", band.Maximum),
                        ("@consumables", band.ConsumablesCost), ("@ironing", band.IroningAndPackagingCost), ("@fixed", band.FixedOperatingCost));
            }

            await ExecuteAsync(connection, transaction, """
                UPDATE dbo.System_Settings SET SettingValue=@value WHERE SettingName=@name;
                IF @@ROWCOUNT=0 INSERT dbo.System_Settings(SettingName,SettingValue,Description) VALUES(@name,@value,N'Published measurement cost group mask');
                INSERT dbo.PricingAuditLogs(EntityType,EntityId,Action,BeforeJson,AfterJson,Reason,PerformedBy,PerformedAt)
                VALUES(N'ProductType',@entity,@action,@before,@after,@reason,@actor,SYSDATETIME());
                """, ct, ("@name", ConfigurationPrefix + productTypeId.ToString(System.Globalization.CultureInfo.InvariantCulture)),
                ("@value", mask.ToString(System.Globalization.CultureInfo.InvariantCulture)), ("@entity", productTypeId.ToString(System.Globalization.CultureInfo.InvariantCulture)),
                ("@action", request.Enabled ? "MeasurementGroupPublish" : "MeasurementGroupDisable"),
                ("@before", JsonSerializer.Serialize(new { settings.RequiredGroups })),
                ("@after", JsonSerializer.Serialize(new { RequiredGroups = mask, Group = groupNumber, VersionId = versionId })),
                ("@reason", request.Reason.Trim()), ("@actor", actor));
        }, ct);
    }

    private async Task<MeasurementCostSettings> RunManagementAsync(int productTypeId, string? expectedVersion,
        Func<SqlConnection, SqlTransaction, MeasurementCostSettings, int?, Task>? mutate, CancellationToken ct)
    {
        await using var connection = mutate is null ? connections.Create() : operationalConnections.Create();
        await connection.OpenAsync(ct);
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        if (mutate is not null)
            await ExecuteAsync(connection, transaction, "SELECT ProductTypeId FROM dbo.PricingProductTypes WITH (UPDLOCK,HOLDLOCK) WHERE ProductTypeId=@id", ct, ("@id", productTypeId));
        var (settings, _, matrixId) = await ReadSettingsAsync(connection, transaction, productTypeId, ct);
        if (mutate is not null)
        {
            EnsureCurrentVersion(settings.Version, expectedVersion);
            await mutate(connection, transaction, settings, matrixId);
            (settings, _, _) = await ReadSettingsAsync(connection, transaction, productTypeId, ct);
        }
        await transaction.CommitAsync(ct);
        return settings;
    }

    internal static void EnsureCurrentVersion(string version, string? expectedVersion)
    {
        if (!string.Equals(version, expectedVersion, StringComparison.Ordinal))
            throw new MeasurementCostException("تغيّرت إعدادات القطعة. حدّث الشاشة قبل الحفظ.");
    }

    internal static async Task<(MeasurementCostSettings Settings, PieceCostManagementDto Baseline, int? MatrixId)> ReadSettingsAsync(
        SqlConnection connection, SqlTransaction transaction, int productTypeId, CancellationToken ct)
    {
        var (baseline, matrixId) = await ReadBaselineAsync(connection, transaction, productTypeId, ct);
        if (baseline is null)
            throw new MeasurementCostException("نوع القطعة غير مؤهل لإدارة تكاليف التفصيل.");
        var mask = await ReadRequiredGroupsAsync(connection, transaction, productTypeId, ct);
        var groups = await ReadVersionsAsync(connection, transaction, productTypeId, ct);
        var fields = new List<MeasurementCostField>();
        const string sql = """
            WITH active_profiles AS (
                SELECT MeasurementProfileId, COUNT(*) OVER() AS ProfileCount
                FROM dbo.PricingMeasurementProfiles WHERE ProductTypeId=@id AND IsActive=1 AND Status=N'Active'
                AND EffectiveFrom<=SYSDATETIME() AND (EffectiveTo IS NULL OR SYSDATETIME()<EffectiveTo)
            )
            SELECT p.MeasurementProfileId,f.MeasurementFieldId,f.Code,f.NameAr,f.Unit
            FROM active_profiles p JOIN dbo.PricingMeasurementFields f ON f.MeasurementProfileId=p.MeasurementProfileId
            WHERE p.ProfileCount=1 AND f.IsRequired=1 ORDER BY f.Sequence,f.MeasurementFieldId;
            """;
        using var command = new SqlCommand(sql, connection, transaction);
        command.Parameters.AddWithValue("@id", productTypeId);
        await using (var reader = await command.ExecuteReaderAsync(ct))
        {
            while (await reader.ReadAsync(ct))
                fields.Add(new(reader.GetInt32(0), reader.GetInt32(1), reader.GetString(2), reader.GetString(3), reader.GetString(4)));
        }
        var version = Convert.ToHexString(SHA256.HashData(JsonSerializer.SerializeToUtf8Bytes(new { baseline, matrixId, mask, groups, fields })));
        return (new(baseline.SewingCost, mask, version, fields, groups), baseline, matrixId);
    }

    private static async Task<object?> ExecuteAsync(SqlConnection connection, SqlTransaction transaction, string sql,
        CancellationToken ct, params (string Name, object? Value)[] values)
    {
        using var command = new SqlCommand(sql, connection, transaction);
        foreach (var (name, value) in values)
            command.Parameters.AddWithValue(name, value ?? DBNull.Value);
        return await command.ExecuteScalarAsync(ct);
    }
}