using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace LUMAR_ERP_API_V2.Configuration;

public static class DatabaseStartupGuard
{
    public const string OfficialDevelopmentDatabaseName = "LUMAR_ERP_ES_VALIDATION_R3";
    public const string OfficialProductionDatabaseName = "LUMAR_ERP";
    public const string IsolatedIntegrationTestDatabaseName = "LUMAR_ERP_TEST_R3_ROLLS";
    public const string ApprovedDatabaseName = OfficialDevelopmentDatabaseName;

    private static readonly string[] ForbiddenDevelopmentDatabaseNames =
    [
        "LUMAR_ERP_TEST_R3_ROLLS",
        "LUMAR_ERP_ES_VALIDATION",
        "LUMAR_ERP_ES_VALIDATION_R2",
        "LUMAR_ERP_VIP_2",
        "LUMAR_ERP",
        "LUMAR_ERP_TEST"
    ];

    public static void EnsureApprovedDevelopmentDatabase(IConfiguration configuration)
    {
        if (!string.Equals(Environment.GetEnvironmentVariable("ASPNETCORE_ENVIRONMENT"), "Development", StringComparison.OrdinalIgnoreCase)
            && !string.Equals(Environment.GetEnvironmentVariable("DOTNET_ENVIRONMENT"), "Development", StringComparison.OrdinalIgnoreCase))
        {
            return;
        }

        var connectionString = configuration["Lumar:ConnectionString"]
            ?? Environment.GetEnvironmentVariable("Lumar__ConnectionString");

        if (string.IsNullOrWhiteSpace(connectionString))
        {
            throw new InvalidOperationException("Development startup requires a valid Lumar__ConnectionString. The process-scoped database connection is missing.");
        }

        if (!IsApprovedDevelopmentDatabase(connectionString))
        {
            throw new InvalidOperationException(
                $"Development startup is blocked. The active database must be '{ApprovedDatabaseName}' but the current connection target is '{GetDatabaseName(connectionString) ?? "<unknown>"}'.");
        }
    }

    public static void EnsureApprovedProductionDatabase(IConfiguration configuration)
    {
        var environment = Environment.GetEnvironmentVariable("ASPNETCORE_ENVIRONMENT")
            ?? Environment.GetEnvironmentVariable("DOTNET_ENVIRONMENT");
        if (!string.Equals(environment, "Production", StringComparison.OrdinalIgnoreCase))
        {
            return;
        }

        var connectionString = Environment.GetEnvironmentVariable("Lumar__ConnectionString");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            throw new InvalidOperationException("Production startup is blocked: the required database connection environment variable is missing.");
        }

        if (!IsApprovedProductionDatabase(connectionString))
        {
            throw new InvalidOperationException("Production startup is blocked: the configured database is not authorized.");
        }

        try
        {
            using var connection = new SqlConnection(connectionString);
            connection.Open();
            using var command = connection.CreateCommand();
            command.CommandText = "SELECT d.state_desc,d.compatibility_level,d.collation_name FROM sys.databases d WHERE d.name=N'LUMAR_ERP';";
            using var reader = command.ExecuteReader();
            if (!reader.Read())
            {
                throw new InvalidOperationException("Production startup is blocked: the approved database was not found.");
            }

            var state = reader.GetString(0);
            var compatibility = reader.GetByte(1);
            var collation = reader.GetString(2);
            if (!string.Equals(state, "ONLINE", StringComparison.OrdinalIgnoreCase)
                || compatibility != 160
                || !string.Equals(collation, "Arabic_CI_AS", StringComparison.OrdinalIgnoreCase))
            {
                throw new InvalidOperationException("Production startup is blocked: database state or compatibility contract mismatch.");
            }
        }
        catch (InvalidOperationException)
        {
            throw;
        }
        catch
        {
            throw new InvalidOperationException("Production startup is blocked: database startup validation could not complete safely.");
        }
    }

    public static bool IsApprovedDevelopmentDatabase(string? connectionString)
    {
        return IsApprovedDatabase(connectionString, OfficialDevelopmentDatabaseName);
    }

    public static bool IsApprovedProductionDatabase(string? connectionString)
    {
        return IsApprovedDatabase(connectionString, OfficialProductionDatabaseName);
    }

    public static bool IsApprovedIntegrationTestDatabase(string? connectionString)
    {
        return IsApprovedDatabase(connectionString, IsolatedIntegrationTestDatabaseName);
    }

    private static bool IsApprovedDatabase(string? connectionString, string approvedDatabaseName)
    {
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            return false;
        }

        try
        {
            var databaseName = GetDatabaseName(connectionString);
            if (string.IsNullOrWhiteSpace(databaseName))
            {
                return false;
            }

            if (ForbiddenDevelopmentDatabaseNames.Contains(databaseName, StringComparer.OrdinalIgnoreCase)
                && !string.Equals(approvedDatabaseName, databaseName, StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }

            return string.Equals(approvedDatabaseName, databaseName, StringComparison.OrdinalIgnoreCase);
        }
        catch
        {
            return false;
        }
    }

    public static string? GetDatabaseName(string? connectionString)
    {
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            return null;
        }

        var builder = new SqlConnectionStringBuilder(connectionString);
        return string.IsNullOrWhiteSpace(builder.InitialCatalog) ? null : builder.InitialCatalog;
    }
}
