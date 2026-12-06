using System.Data;
using System.Security.Cryptography;
using LUMAR_ERP_API_V2.DTOs.Finance;
using Microsoft.Data.SqlClient;

namespace LUMAR_ERP_API_V2.FinancialFoundation;

public sealed class EnterpriseExpenseRuntime
{
    public async Task<EnterpriseExpenseBatchResultDto> CreateBatchAsync(
        SqlConnection connection,
        SqlTransaction transaction,
        CreateEnterpriseExpenseBatchDto request,
        string createdBy,
        CancellationToken cancellationToken)
    {
        if (request.CashAccountId <= 0 || request.BatchOperationId == Guid.Empty || request.Lines is not { Count: > 0 })
            throw new ArgumentException("بيانات مصروفات المنشأة غير مكتملة.");

        await EnsureDevelopmentDatabaseAsync(connection, transaction, cancellationToken);
        await ValidateCashAccountAsync(connection, transaction, request.CashAccountId, cancellationToken);

        var total = request.Lines.Sum(line => decimal.Round(line.Amount, 2, MidpointRounding.AwayFromZero));
        foreach (var line in request.Lines)
        {
            if (line.Amount <= 0)
                throw new ArgumentOutOfRangeException(nameof(line.Amount), "يجب أن يكون مبلغ المصروف أكبر من صفر.");
            if (string.IsNullOrWhiteSpace(line.Details))
                throw new ArgumentException("تفاصيل المصروف مطلوبة.");
        }

        var balanceBefore = await ReadCashBalanceAsync(connection, transaction, request.CashAccountId, cancellationToken);
        if (total > balanceBefore)
            throw new InvalidOperationException($"الرصيد المتاح {balanceBefore:N2} YER أقل من إجمالي المصروفات المطلوب {total:N2} YER. المبلغ الناقص {(total - balanceBefore):N2} YER.");

        var results = new List<EnterpriseExpenseResultDto>();
        for (var index = 0; index < request.Lines.Count; index++)
        {
            var line = request.Lines[index];
            var sourceOperationId = DeriveExpenseLineOperationId(request.BatchOperationId, index);
            var existing = await FindExpenseAsync(connection, transaction, sourceOperationId, cancellationToken);
            if (existing is not null)
            {
                ValidateReplay(existing, request.CashAccountId, line);
                var existingMovementId = await ReadCashMovementIdAsync(connection, transaction, existing.AccountingEventId, request.CashAccountId, existing.Amount, cancellationToken);
                results.Add(new EnterpriseExpenseResultDto(existing.EnterpriseExpenseId, existing.AccountingEventId, existingMovementId,
                    existing.CashAccountId, existing.Amount, existing.ExpenseDate, existing.Details, existing.Notes,
                    existing.ReferenceNumber, sourceOperationId, existing.FirstSavedAt, true));
                continue;
            }

            var reference = $"ENT-EXP-{request.BatchOperationId:N}-{index + 1}";
            var expenseId = await InsertExpenseAsync(connection, transaction, request.BatchOperationId, request.CashAccountId,
                line, reference, sourceOperationId, createdBy, cancellationToken);

            var posting = await FoundationPostingGateway.PostAsync(connection, transaction,
                new FoundationPostingRequest(38, line.Amount, "EnterpriseExpense", expenseId, sourceOperationId,
                    reference, $"Enterprise expense: {line.Details.Trim()}", createdBy, request.CashAccountId,
                    "EnterpriseExpense", expenseId, "YER", line.ExpenseDate), cancellationToken);

            await using (var update = new SqlCommand("UPDATE dbo.EnterpriseExpenses SET AccountingEventId=@eventId WHERE EnterpriseExpenseId=@expenseId;", connection, transaction))
            {
                update.Parameters.AddWithValue("@eventId", posting.AccountingEventId);
                update.Parameters.AddWithValue("@expenseId", expenseId);
                await update.ExecuteNonQueryAsync(cancellationToken);
            }

            var movementId = await ReadCashMovementIdAsync(connection, transaction, posting.AccountingEventId, request.CashAccountId, line.Amount, cancellationToken);
            var firstSavedAt = await ReadFirstSavedAtAsync(connection, transaction, expenseId, cancellationToken);

            results.Add(new EnterpriseExpenseResultDto(expenseId, posting.AccountingEventId, movementId,
                request.CashAccountId, line.Amount, line.ExpenseDate, line.Details.Trim(), line.Notes,
                reference, sourceOperationId, firstSavedAt, posting.IsExisting));
        }

        var balanceAfter = await ReadCashBalanceAsync(connection, transaction, request.CashAccountId, cancellationToken);
        return new EnterpriseExpenseBatchResultDto(request.BatchOperationId, total, balanceBefore, balanceAfter,
            results.ToArray());
    }

    public static async Task EditAsync(SqlConnection connection, SqlTransaction transaction, long enterpriseExpenseId,
        EditEnterpriseExpenseDto request, string updatedBy, CancellationToken cancellationToken)
    {
        if (enterpriseExpenseId <= 0 || request.Amount <= 0 || string.IsNullOrWhiteSpace(request.Details))
            throw new ArgumentException("بيانات تعديل مصروف المنشأة غير مكتملة.");

        await using var stateCommand = new SqlCommand("SELECT Amount,CashAccountId,AccountingEventId,FirstSavedAt,Status FROM dbo.EnterpriseExpenses WITH(UPDLOCK,HOLDLOCK) WHERE EnterpriseExpenseId=@id", connection, transaction);
        stateCommand.Parameters.AddWithValue("@id", enterpriseExpenseId);
        await using var stateReader = await stateCommand.ExecuteReaderAsync(cancellationToken);
        if (!await stateReader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("مصروف المنشأة غير موجود.");
        var oldAmount = stateReader.GetDecimal(0);
        var cashAccountId = stateReader.GetInt32(1);
        var oldEventId = stateReader.IsDBNull(2) ? (long?)null : stateReader.GetInt64(2);
        var firstSavedAt = stateReader.GetDateTime(3);
        var status = stateReader.GetString(4);
        await stateReader.CloseAsync();

        if (status != "Posted")
            throw new InvalidOperationException("مصروف المنشأة غير قابل للتعديل.");
        if ((DateTime.UtcNow - firstSavedAt).TotalSeconds >= 86400)
            throw new InvalidOperationException("انتهت مهلة التعديل خلال 24 ساعة.");

        if (request.Amount > oldAmount)
        {
            var available = await ReadCashBalanceAsync(connection, transaction, cashAccountId, cancellationToken);
            var difference = request.Amount - oldAmount;
            if (difference > available)
                throw new InvalidOperationException($"المبلغ الإضافي {difference:N2} YER يتجاوز الرصيد المتاح {available:N2} YER.");
        }

        await using var command = new SqlCommand("dbo.usp_EnterpriseExpenseEdit", connection, transaction)
        {
            CommandType = CommandType.StoredProcedure
        };
        command.Parameters.AddWithValue("@EnterpriseExpenseId", enterpriseExpenseId);
        var amount = command.Parameters.Add("@Amount", SqlDbType.Decimal); amount.Precision = 18; amount.Scale = 2; amount.Value = request.Amount;
        command.Parameters.AddWithValue("@ExpenseDate", request.ExpenseDate.ToDateTime(TimeOnly.MinValue));
        command.Parameters.AddWithValue("@Details", request.Details.Trim());
        command.Parameters.AddWithValue("@Notes", request.Notes ?? (object)DBNull.Value);
        command.Parameters.AddWithValue("@UpdatedBy", updatedBy);
        await command.ExecuteNonQueryAsync(cancellationToken);

        if (oldEventId is not null && request.Amount != oldAmount)
        {
            var reversalOperationId = Guid.NewGuid();
            await FoundationPostingGateway.ReverseAsync(connection, transaction, oldEventId.Value,
                reversalOperationId, $"ENT-EXP-E-{enterpriseExpenseId}", "تصحيح مبلغ مصروف المنشأة داخل مهلة 24 ساعة", updatedBy, cancellationToken);

            var newSourceOperationId = Guid.NewGuid();
            var repost = await FoundationPostingGateway.PostAsync(connection, transaction,
                new FoundationPostingRequest(38, request.Amount, "EnterpriseExpense", enterpriseExpenseId,
                    newSourceOperationId, $"ENT-EXP-E-{enterpriseExpenseId}", $"Enterprise expense edited: {request.Details.Trim()}", updatedBy,
                    cashAccountId, "EnterpriseExpense", enterpriseExpenseId, "YER", request.ExpenseDate), cancellationToken);

            await using var eventUpdate = new SqlCommand("UPDATE dbo.EnterpriseExpenses SET AccountingEventId=@eventId,UpdatedAt=SYSUTCDATETIME(),UpdatedBy=@updatedBy WHERE EnterpriseExpenseId=@id", connection, transaction);
            eventUpdate.Parameters.AddWithValue("@eventId", repost.AccountingEventId);
            eventUpdate.Parameters.AddWithValue("@updatedBy", updatedBy);
            eventUpdate.Parameters.AddWithValue("@id", enterpriseExpenseId);
            await eventUpdate.ExecuteNonQueryAsync(cancellationToken);
        }
        else
        {
            await using var metadataUpdate = new SqlCommand("UPDATE dbo.JournalEntries SET EntryDate=@expenseDate,Description=@description WHERE AccountingEventId=(SELECT AccountingEventId FROM dbo.EnterpriseExpenses WHERE EnterpriseExpenseId=@id); UPDATE dbo.FinancialTransactions SET Description=@description WHERE AccountingEventId=(SELECT AccountingEventId FROM dbo.EnterpriseExpenses WHERE EnterpriseExpenseId=@id)", connection, transaction);
            metadataUpdate.Parameters.AddWithValue("@expenseDate", request.ExpenseDate.ToDateTime(TimeOnly.MinValue));
            metadataUpdate.Parameters.AddWithValue("@description", $"Enterprise expense: {request.Details.Trim()}");
            metadataUpdate.Parameters.AddWithValue("@id", enterpriseExpenseId);
            await metadataUpdate.ExecuteNonQueryAsync(cancellationToken);
        }

        await using var read = new SqlCommand("SELECT CashAccountId,Amount,AccountingEventId FROM dbo.EnterpriseExpenses WHERE EnterpriseExpenseId=@id", connection, transaction);
        read.Parameters.AddWithValue("@id", enterpriseExpenseId);
        await using var reader = await read.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("مصروف المنشأة غير موجود.");
        await reader.CloseAsync();
    }

    public static async Task ReverseAsync(SqlConnection connection, SqlTransaction transaction, long enterpriseExpenseId,
        ReverseEnterpriseExpenseDto request, string reversedBy, CancellationToken cancellationToken)
    {
        if (enterpriseExpenseId <= 0 || request.SourceOperationId == Guid.Empty || string.IsNullOrWhiteSpace(request.Reason))
            throw new ArgumentException("بيانات عكس مصروف المنشأة غير مكتملة.");

        await using var read = new SqlCommand("SELECT CashAccountId,Amount,AccountingEventId,Status,ReversalAccountingEventId,ReversalSourceOperationId FROM dbo.EnterpriseExpenses WITH(UPDLOCK,HOLDLOCK) WHERE EnterpriseExpenseId=@id", connection, transaction);
        read.Parameters.AddWithValue("@id", enterpriseExpenseId);
        await using var reader = await read.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("مصروف المنشأة غير موجود.");
        var status = reader.GetString(3);
        var reversalEventId = reader.IsDBNull(4) ? (long?)null : reader.GetInt64(4);
        var reversalSource = reader.IsDBNull(5) ? (Guid?)null : reader.GetGuid(5);
        var originalEventId = reader.IsDBNull(2) ? (long?)null : reader.GetInt64(2);
        await reader.CloseAsync();

        if (status == "Reversed")
        {
            if (reversalSource != request.SourceOperationId || reversalEventId is null)
                throw new InvalidOperationException("مصروف المنشأة معكوس مسبقاً ولا يمكن عكسه مرة أخرى.");
            return;
        }
        if (originalEventId is null)
            throw new InvalidOperationException("مصروف المنشأة غير مكتمل ولا يمكن عكسه.");

        var reversal = await FoundationPostingGateway.ReverseAsync(connection, transaction, originalEventId.Value,
            request.SourceOperationId, $"ENT-EXP-R-{enterpriseExpenseId}", request.Reason, reversedBy, cancellationToken);

        await using var update = new SqlCommand("""
            UPDATE dbo.EnterpriseExpenses
            SET Status=N'Reversed',ReversedAt=SYSUTCDATETIME(),ReversalReason=@reason,
                ReversedBy=@reversedBy,ReversalAccountingEventId=@reversalEventId,
                ReversalSourceOperationId=@sourceOperationId
            WHERE EnterpriseExpenseId=@id;
            """, connection, transaction);
        update.Parameters.AddWithValue("@reason", request.Reason);
        update.Parameters.AddWithValue("@reversedBy", reversedBy);
        update.Parameters.AddWithValue("@reversalEventId", reversal.AccountingEventId);
        update.Parameters.AddWithValue("@sourceOperationId", request.SourceOperationId);
        update.Parameters.AddWithValue("@id", enterpriseExpenseId);
        await update.ExecuteNonQueryAsync(cancellationToken);
    }

    private sealed record ExpenseRecord(long EnterpriseExpenseId, int CashAccountId, decimal Amount, DateOnly ExpenseDate, string Details, string? Notes, string ReferenceNumber, Guid SourceOperationId, long AccountingEventId, DateTime FirstSavedAt);

    private static async Task<ExpenseRecord?> FindExpenseAsync(SqlConnection connection, SqlTransaction transaction, Guid sourceOperationId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("SELECT EnterpriseExpenseId,CashAccountId,Amount,ExpenseDate,Details,Notes,ReferenceNumber,SourceOperationId,AccountingEventId,FirstSavedAt FROM dbo.EnterpriseExpenses WITH(UPDLOCK,HOLDLOCK) WHERE SourceOperationId=@sourceOperationId", connection, transaction);
        command.Parameters.AddWithValue("@sourceOperationId", sourceOperationId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken)) return null;
        var record = new ExpenseRecord(reader.GetInt64(0), reader.GetInt32(1), reader.GetDecimal(2), DateOnly.FromDateTime(reader.GetDateTime(3)), reader.GetString(4), reader.IsDBNull(5) ? null : reader.GetString(5), reader.GetString(6), reader.GetGuid(7), reader.GetInt64(8), reader.GetDateTime(9));
        await reader.CloseAsync();
        return record;
    }

    private static void ValidateReplay(ExpenseRecord existing, int cashAccountId, EnterpriseExpenseLineDto line)
    {
        if (existing.CashAccountId != cashAccountId || existing.Amount != line.Amount || existing.ExpenseDate != line.ExpenseDate || existing.Details != line.Details.Trim() || (existing.Notes ?? string.Empty) != (line.Notes ?? string.Empty))
            throw new InvalidOperationException("SOURCE_OPERATION_CONFLICT: Enterprise expense replay conflicts with the original line.");
    }

    private static async Task EnsureDevelopmentDatabaseAsync(SqlConnection connection, SqlTransaction transaction, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("SELECT DB_NAME()", connection, transaction);
        if (!string.Equals(Convert.ToString(await command.ExecuteScalarAsync(cancellationToken)), "LUMAR_ERP_ES_VALIDATION_R3", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("ENTERPRISE_EXPENSE_REQUIRES_APPROVED_DEVELOPMENT_DATABASE");
    }

    private static async Task ValidateCashAccountAsync(SqlConnection connection, SqlTransaction transaction, int cashAccountId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("SELECT CASE WHEN ca.IsActive=1 AND ca.CashAccountType=1 AND ca.AllowsDisbursements=1 AND ca.CurrencyCode=N'YER' AND la.AccountCode=N'1000' AND la.IsActive=1 THEN 1 ELSE 0 END FROM dbo.CashAccounts ca LEFT JOIN dbo.LedgerAccounts la ON la.LedgerAccountId=ca.LedgerControlAccountId WHERE ca.CashAccountId=@id", connection, transaction);
        command.Parameters.AddWithValue("@id", cashAccountId);
        var value = await command.ExecuteScalarAsync(cancellationToken);
        if (value is null || Convert.ToInt32(value) != 1)
            throw new InvalidOperationException("الصندوق غير مؤهل لصرف مصروفات المنشأة.");
    }

    private static async Task<decimal> ReadCashBalanceAsync(SqlConnection connection, SqlTransaction transaction, int cashAccountId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("SELECT COALESCE(SUM(CASE CashDirection WHEN 1 THEN Amount WHEN 2 THEN -Amount ELSE 0 END),0) FROM dbo.CashMovements WHERE CashAccountId=@id", connection, transaction);
        command.Parameters.AddWithValue("@id", cashAccountId);
        return Convert.ToDecimal(await command.ExecuteScalarAsync(cancellationToken));
    }

    private static async Task<long> InsertExpenseAsync(SqlConnection connection, SqlTransaction transaction, Guid batchOperationId, int cashAccountId, EnterpriseExpenseLineDto line, string reference, Guid sourceOperationId, string createdBy, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("INSERT dbo.EnterpriseExpenses(BatchOperationId,CashAccountId,Amount,ExpenseDate,Details,Notes,ReferenceNumber,SourceOperationId,Status,CreatedBy) OUTPUT INSERTED.EnterpriseExpenseId VALUES(@batch,@cash,@amount,@expenseDate,@details,@notes,@reference,@source,N'Posted',@createdBy)", connection, transaction);
        command.Parameters.AddWithValue("@batch", batchOperationId);
        command.Parameters.AddWithValue("@cash", cashAccountId);
        var amount = command.Parameters.Add("@amount", SqlDbType.Decimal); amount.Precision = 18; amount.Scale = 2; amount.Value = line.Amount;
        command.Parameters.AddWithValue("@expenseDate", line.ExpenseDate.ToDateTime(TimeOnly.MinValue));
        command.Parameters.AddWithValue("@details", line.Details.Trim());
        command.Parameters.AddWithValue("@notes", line.Notes ?? (object)DBNull.Value);
        command.Parameters.AddWithValue("@reference", reference);
        command.Parameters.AddWithValue("@source", sourceOperationId);
        command.Parameters.AddWithValue("@createdBy", createdBy);
        return Convert.ToInt64(await command.ExecuteScalarAsync(cancellationToken));
    }

    private static async Task<long> ReadCashMovementIdAsync(SqlConnection connection, SqlTransaction transaction, long accountingEventId, int cashAccountId, decimal amount, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("SELECT TOP 1 CashMovementId FROM dbo.CashMovements WHERE AccountingEventId=@eventId AND CashAccountId=@cash AND CashDirection=2 AND Amount=@amount AND Status=N'Posted'", connection, transaction);
        command.Parameters.AddWithValue("@eventId", accountingEventId); command.Parameters.AddWithValue("@cash", cashAccountId); var amountParameter = command.Parameters.Add("@amount", SqlDbType.Decimal); amountParameter.Precision = 18; amountParameter.Scale = 2; amountParameter.Value = amount;
        var value = await command.ExecuteScalarAsync(cancellationToken);
        return value is null ? throw new InvalidOperationException("حركة مصروف المنشأة الرسمية غير موجودة.") : Convert.ToInt64(value);
    }

    private static async Task<DateTime> ReadFirstSavedAtAsync(SqlConnection connection, SqlTransaction transaction, long expenseId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("SELECT FirstSavedAt FROM dbo.EnterpriseExpenses WHERE EnterpriseExpenseId=@id", connection, transaction);
        command.Parameters.AddWithValue("@id", expenseId);
        return Convert.ToDateTime(await command.ExecuteScalarAsync(cancellationToken));
    }

    private static Guid DeriveExpenseLineOperationId(Guid batchOperationId, int index)
    {
        Span<byte> input = stackalloc byte[20];
        batchOperationId.TryWriteBytes(input);
        BitConverter.TryWriteBytes(input[16..], index);
        Span<byte> hash = stackalloc byte[32];
        SHA256.HashData(input, hash);
        hash[7] = (byte)((hash[7] & 0x0F) | 0x40);
        hash[8] = (byte)((hash[8] & 0x3F) | 0x80);
        return new Guid(hash[..16]);
    }
}
