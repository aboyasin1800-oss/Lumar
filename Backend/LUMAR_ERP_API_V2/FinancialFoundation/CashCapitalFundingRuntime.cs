using System.Data;
using LUMAR_ERP_API_V2.DTOs.Finance;
using Microsoft.Data.SqlClient;

namespace LUMAR_ERP_API_V2.FinancialFoundation;

public sealed class CashCapitalFundingRuntime
{
    public async Task<CashCapitalFundingResultDto> FundAsync(
        SqlConnection connection,
        SqlTransaction transaction,
        CreateCashCapitalFundingRequestDto request,
        string createdBy,
        CancellationToken cancellationToken)
    {
        ValidateFundRequest(request);
        await EnsureDevelopmentDatabaseAsync(connection, transaction, cancellationToken);

        var existing = await FindFundingAsync(connection, transaction, request.SourceOperationId, cancellationToken);
        if (existing is not null)
        {
            ValidateReplay(existing, request);
            if (existing.AccountingEventId is null)
                throw new InvalidOperationException("The existing capital funding transaction is incomplete.");

            var replayMovementId = await ReadCashMovementIdAsync(connection, transaction, existing.AccountingEventId.Value, request.CashAccountId, request.Amount, cancellationToken);
            return new CashCapitalFundingResultDto(
                existing.CapitalFundingTransactionId,
                existing.AccountingEventId.Value,
                replayMovementId,
                existing.CashAccountId,
                existing.Amount,
                existing.FundingDate,
                existing.ReferenceNumber,
                await ReadOperationalCashBalanceAsync(connection, transaction, existing.CashAccountId, cancellationToken),
                true);
        }

        await ValidateCashAccountAsync(connection, transaction, request.CashAccountId, cancellationToken);

        var fundingId = await InsertFundingAsync(connection, transaction, request, createdBy, cancellationToken);
        var posting = await FoundationPostingGateway.PostAsync(connection, transaction,
            new FoundationPostingRequest(
                36,
                request.Amount,
                "CapitalFunding",
                fundingId,
                request.SourceOperationId,
                request.ReferenceNumber,
                request.Notes ?? "تمويل نقدي من رأس مال المنشأة",
                createdBy,
                request.CashAccountId,
                "OwnerCapital",
                fundingId,
                "YER",
                request.FundingDate),
            cancellationToken);

        await using (var update = new SqlCommand("UPDATE dbo.CapitalFundingTransactions SET AccountingEventId=@eventId WHERE CapitalFundingTransactionId=@fundingId;", connection, transaction))
        {
            update.Parameters.AddWithValue("@eventId", posting.AccountingEventId);
            update.Parameters.AddWithValue("@fundingId", fundingId);
            await update.ExecuteNonQueryAsync(cancellationToken);
        }

        var movementId = await ReadCashMovementIdAsync(connection, transaction, posting.AccountingEventId, request.CashAccountId, request.Amount, cancellationToken);

        return new CashCapitalFundingResultDto(
            fundingId,
            posting.AccountingEventId,
            movementId,
            request.CashAccountId,
            request.Amount,
            request.FundingDate,
            request.ReferenceNumber,
            await ReadOperationalCashBalanceAsync(connection, transaction, request.CashAccountId, cancellationToken),
            posting.IsExisting);
    }

    public async Task<ReverseCashCapitalFundingResultDto> ReverseAsync(
        SqlConnection connection,
        SqlTransaction transaction,
        ReverseCashCapitalFundingRequestDto request,
        string reversedBy,
        CancellationToken cancellationToken)
    {
        if (request.CapitalFundingTransactionId <= 0 || request.SourceOperationId == Guid.Empty || string.IsNullOrWhiteSpace(request.Reason))
            throw new ArgumentException("بيانات عكس تمويل الصندوق غير مكتملة.");

        await EnsureDevelopmentDatabaseAsync(connection, transaction, cancellationToken);

        await using var read = new SqlCommand("""
            SELECT CapitalFundingTransactionId, CashAccountId, Amount, FundingDate, ReferenceNumber,
                   SourceOperationId, AccountingEventId, Status, ReversalAccountingEventId,
                   ReversalSourceOperationId
            FROM dbo.CapitalFundingTransactions WITH (UPDLOCK, HOLDLOCK)
            WHERE CapitalFundingTransactionId=@fundingId;
            """, connection, transaction);
        read.Parameters.AddWithValue("@fundingId", request.CapitalFundingTransactionId);
        await using var reader = await read.ExecuteReaderAsync(cancellationToken);

        if (!await reader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("تمويل الصندوق المطلوب غير موجود.");

        var cashAccountId = reader.GetInt32(1);
        var amount = reader.GetDecimal(2);
        var originalEventId = reader.IsDBNull(6) ? (long?)null : reader.GetInt64(6);
        var status = reader.GetString(7);
        var reversalEventId = reader.IsDBNull(8) ? (long?)null : reader.GetInt64(8);
        var reversalOperationId = reader.IsDBNull(9) ? (Guid?)null : reader.GetGuid(9);
        await reader.CloseAsync();

        if (status == "Reversed")
        {
            if (reversalOperationId != request.SourceOperationId || reversalEventId is null)
                throw new InvalidOperationException("تم عكس تمويل الصندوق سابقاً ولا يمكن عكسه مرة أخرى.");

            return new ReverseCashCapitalFundingResultDto(
                request.CapitalFundingTransactionId,
                reversalEventId.Value,
                amount,
                await ReadOperationalCashBalanceAsync(connection, transaction, cashAccountId, cancellationToken),
                true);
        }

        if (originalEventId is null)
            throw new InvalidOperationException("تمويل الصندوق غير مكتمل ولا يمكن عكسه.");

        var reversal = await FoundationPostingGateway.ReverseAsync(
            connection,
            transaction,
            originalEventId.Value,
            request.SourceOperationId,
            $"CAPITAL-FUND-R-{request.CapitalFundingTransactionId}",
            request.Reason,
            reversedBy,
            cancellationToken);

        await using (var update = new SqlCommand("""
            UPDATE dbo.CapitalFundingTransactions
            SET Status=N'Reversed',
                ReversedAt=SYSUTCDATETIME(),
                ReversalReason=@reason,
                ReversedBy=@reversedBy,
                ReversalAccountingEventId=@reversalEventId,
                ReversalSourceOperationId=@sourceOperationId
            WHERE CapitalFundingTransactionId=@fundingId;
            """, connection, transaction))
        {
            update.Parameters.AddWithValue("@reason", request.Reason);
            update.Parameters.AddWithValue("@reversedBy", reversedBy);
            update.Parameters.AddWithValue("@reversalEventId", reversal.AccountingEventId);
            update.Parameters.AddWithValue("@sourceOperationId", request.SourceOperationId);
            update.Parameters.AddWithValue("@fundingId", request.CapitalFundingTransactionId);
            await update.ExecuteNonQueryAsync(cancellationToken);
        }

        return new ReverseCashCapitalFundingResultDto(
            request.CapitalFundingTransactionId,
            reversal.AccountingEventId,
            amount,
            await ReadOperationalCashBalanceAsync(connection, transaction, cashAccountId, cancellationToken),
            reversal.IsExisting);
    }

    private static void ValidateFundRequest(CreateCashCapitalFundingRequestDto request)
    {
        if (request.CashAccountId <= 0)
            throw new ArgumentException("الصندوق المستلم مطلوب.");
        if (request.Amount <= 0)
            throw new ArgumentOutOfRangeException(nameof(request.Amount), "مبلغ تمويل الصندوق يجب أن يكون أكبر من صفر.");
        if (request.FundingDate == default)
            throw new ArgumentException("تاريخ تمويل الصندوق مطلوب.");
        if (string.IsNullOrWhiteSpace(request.ReferenceNumber))
            throw new ArgumentException("مرجع تمويل الصندوق مطلوب.");
        if (request.SourceOperationId == Guid.Empty)
            throw new ArgumentException("معرف المصدر التشغيلي مطلوب.");
    }

    private static async Task EnsureDevelopmentDatabaseAsync(SqlConnection connection, SqlTransaction transaction, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("SELECT DB_NAME();", connection, transaction);
        var databaseName = Convert.ToString(await command.ExecuteScalarAsync(cancellationToken));
        if (!string.Equals(databaseName, "LUMAR_ERP_ES_VALIDATION_R3", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("CASH_CAPITAL_FUNDING_REQUIRES_APPROVED_DEVELOPMENT_DATABASE");
    }

    private static async Task ValidateCashAccountAsync(SqlConnection connection, SqlTransaction transaction, int cashAccountId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("""
            SELECT CASE WHEN ca.IsActive=1
                         AND ca.CashAccountType=1
                         AND ca.AllowsReceipts=1
                         AND ca.CurrencyCode=N'YER'
                         AND la.AccountCode=N'1000'
                         AND la.IsActive=1
                    THEN 1 ELSE 0 END
            FROM dbo.CashAccounts ca
            LEFT JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=ca.LedgerControlAccountId
            WHERE ca.CashAccountId=@cashAccountId;
            """, connection, transaction);
        command.Parameters.AddWithValue("@cashAccountId", cashAccountId);
        var result = await command.ExecuteScalarAsync(cancellationToken);
        if (result is null || Convert.ToInt32(result) != 1)
            throw new InvalidOperationException("الصندوق غير صالح لاستلام تمويل نقدي.");
    }

    private sealed record FundingRecord(long CapitalFundingTransactionId, int CashAccountId, decimal Amount, DateOnly FundingDate, string ReferenceNumber, string? Notes, Guid SourceOperationId, long? AccountingEventId);

    private static async Task<FundingRecord?> FindFundingAsync(SqlConnection connection, SqlTransaction transaction, Guid sourceOperationId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("""
            SELECT CapitalFundingTransactionId, CashAccountId, Amount, FundingDate, ReferenceNumber,
                   Notes, SourceOperationId, AccountingEventId
            FROM dbo.CapitalFundingTransactions WITH (UPDLOCK, HOLDLOCK)
            WHERE SourceOperationId=@sourceOperationId;
            """, connection, transaction);
        command.Parameters.AddWithValue("@sourceOperationId", sourceOperationId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return null;

        var record = new FundingRecord(
            reader.GetInt64(0),
            reader.GetInt32(1),
            reader.GetDecimal(2),
            DateOnly.FromDateTime(reader.GetDateTime(3)),
            reader.GetString(4),
            reader.IsDBNull(5) ? null : reader.GetString(5),
            reader.GetGuid(6),
            reader.IsDBNull(7) ? null : reader.GetInt64(7));
        await reader.CloseAsync();
        return record;
    }

    private static void ValidateReplay(FundingRecord existing, CreateCashCapitalFundingRequestDto request)
    {
        if (existing.CashAccountId != request.CashAccountId
            || existing.Amount != request.Amount
            || existing.FundingDate != request.FundingDate
            || !string.Equals(existing.ReferenceNumber, request.ReferenceNumber, StringComparison.Ordinal)
            || !string.Equals(existing.Notes ?? string.Empty, request.Notes ?? string.Empty, StringComparison.Ordinal))
            throw new InvalidOperationException("SOURCE_OPERATION_CONFLICT: إعادة تمويل الصندوق تتعارض مع العملية الأصلية.");
    }

    private static async Task<long> InsertFundingAsync(SqlConnection connection, SqlTransaction transaction, CreateCashCapitalFundingRequestDto request, string createdBy, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("""
            INSERT dbo.CapitalFundingTransactions
                (CashAccountId, Amount, FundingDate, ReferenceNumber, Notes, SourceOperationId, Status, CreatedBy)
            OUTPUT INSERTED.CapitalFundingTransactionId
            VALUES (@cashAccountId, @amount, @fundingDate, @referenceNumber, @notes, @sourceOperationId, N'Posted', @createdBy);
            """, connection, transaction);
        command.Parameters.AddWithValue("@cashAccountId", request.CashAccountId);
        command.Parameters.Add("@amount", SqlDbType.Decimal).Precision = 18; ((SqlParameter)command.Parameters["@amount"]).Scale = 2; command.Parameters["@amount"].Value = request.Amount;
        command.Parameters.AddWithValue("@fundingDate", request.FundingDate.ToDateTime(TimeOnly.MinValue));
        command.Parameters.AddWithValue("@referenceNumber", request.ReferenceNumber);
        command.Parameters.AddWithValue("@notes", request.Notes ?? (object)DBNull.Value);
        command.Parameters.AddWithValue("@sourceOperationId", request.SourceOperationId);
        command.Parameters.AddWithValue("@createdBy", createdBy);
        return Convert.ToInt64(await command.ExecuteScalarAsync(cancellationToken));
    }

    private static async Task<long> ReadCashMovementIdAsync(SqlConnection connection, SqlTransaction transaction, long accountingEventId, int cashAccountId, decimal amount, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("""
            SELECT TOP (1) CashMovementId
            FROM dbo.CashMovements WITH (UPDLOCK, HOLDLOCK)
            WHERE AccountingEventId=@accountingEventId
              AND CashAccountId=@cashAccountId
              AND CashDirection=1
              AND Amount=@amount
              AND Status=N'Posted';
            """, connection, transaction);
        command.Parameters.AddWithValue("@accountingEventId", accountingEventId);
        command.Parameters.AddWithValue("@cashAccountId", cashAccountId);
        command.Parameters.Add("@amount", SqlDbType.Decimal).Precision = 18; ((SqlParameter)command.Parameters["@amount"]).Scale = 2; command.Parameters["@amount"].Value = amount;
        var result = await command.ExecuteScalarAsync(cancellationToken);
        return result is null ? throw new InvalidOperationException("حركة تمويل الصندوق الرسمية غير موجودة.") : Convert.ToInt64(result);
    }

    private static async Task<decimal> ReadOperationalCashBalanceAsync(SqlConnection connection, SqlTransaction transaction, int cashAccountId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("""
            SELECT COALESCE(SUM(CASE CashDirection WHEN 1 THEN Amount WHEN 2 THEN -Amount ELSE 0 END),0)
            FROM dbo.CashMovements
            WHERE CashAccountId=@cashAccountId;
            """, connection, transaction);
        command.Parameters.AddWithValue("@cashAccountId", cashAccountId);
        return Convert.ToDecimal(await command.ExecuteScalarAsync(cancellationToken));
    }
}
