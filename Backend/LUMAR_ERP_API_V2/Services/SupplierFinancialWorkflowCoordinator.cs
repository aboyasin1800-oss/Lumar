using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Data;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Suppliers;
using LUMAR_ERP_API_V2.FinancialFoundation;
using Microsoft.Data.SqlClient;
using System.Data;
using System.Security.Cryptography;

namespace LUMAR_ERP_API_V2.Services;

public interface ISupplierFinancialWorkflowCoordinator
{
    Task<SupplierFinancialInvoiceResult> CreateInvoiceAsync(CreateSupplierInvoiceRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken);
    Task<SupplierFinancialPaymentResult> CreatePaymentAsync(CreateSupplierPaymentRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken);
    Task<SupplierFinancialAllocationResult> AllocateAsync(AllocateSupplierPaymentRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken);
    Task<SupplierFinancialReversalWorkflowResult> ReverseAsync(ReverseSupplierFinancialRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken);
}

public sealed class SupplierFinancialWorkflowCoordinator(
    OperationalSqlConnectionFactory connections,
    SupplierFinancialRuntime runtime,
    Es7OperationalAudit audit) : ISupplierFinancialWorkflowCoordinator
{
    public async Task<SupplierFinancialInvoiceResult> CreateInvoiceAsync(CreateSupplierInvoiceRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken)
    {
        Console.WriteLine($"SUPPLIER_INVOICE_TRACE: coordinator.CreateInvoiceAsync start supplierId={request.SupplierId} invoiceNumber={request.InvoiceNumber} amount={request.Amount} sourceOperationId={request.SourceOperationId} correlationId={correlationId}");
        await using var connection = connections.Create();
        await connection.OpenAsync(cancellationToken);
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(System.Data.IsolationLevel.Serializable, cancellationToken);
        try
        {
            var hasFixedAssetLines = request.Lines?.Any(line => string.Equals(line.ItemType, "FixedAsset", StringComparison.OrdinalIgnoreCase)) == true;
            var hasMixedLines = request.Lines?.Any(line => !string.Equals(line.ItemType, "FixedAsset", StringComparison.OrdinalIgnoreCase)) == true;
            if (hasFixedAssetLines && hasMixedLines)
                throw new InvalidOperationException("Mixed fixed asset and inventory supplier invoice lines are not allowed.");

            var accountingEventType = hasFixedAssetLines ? (byte)37 : (byte)28;
            var result = await runtime.CreateInvoiceAsync(connection, transaction, new SupplierFinancialInvoiceRequest(request.SupplierId, request.InvoiceNumber, request.InvoiceDate, request.DueDate, request.Amount, request.Notes, request.SourceOperationId, user.Username, request.CurrencyCode, request.PurchaseOrderId, accountingEventType), cancellationToken);
            Console.WriteLine($"SUPPLIER_INVOICE_TRACE: coordinator.CreateInvoiceAsync runtime returned invoiceId={result.SupplierInvoiceId} accountingEventId={result.AccountingEventId}");
            if (request.PurchaseOrderId.HasValue)
                await EnsureInvoicePurchaseOrderAsync(connection, transaction, result.SupplierInvoiceId, request.SupplierId, request.PurchaseOrderId.Value, cancellationToken);
            await EnsureInvoiceLinesAsync(connection, transaction, result.SupplierInvoiceId, request, user.Username, cancellationToken);
            if (hasFixedAssetLines)
                await EnsureFixedAssetsAsync(connection, transaction, result.SupplierInvoiceId, request, user.Username, cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            Console.WriteLine($"SUPPLIER_INVOICE_TRACE: coordinator.CreateInvoiceAsync commit success invoiceId={result.SupplierInvoiceId}");
            audit.Record(user, "SupplierInvoice.Create", request.SourceOperationId, result.SupplierInvoiceId, correlationId);
            return result;
        }
        catch (Exception ex)
        {
            Console.WriteLine($"SUPPLIER_INVOICE_TRACE: coordinator.CreateInvoiceAsync exception type={ex.GetType().Name} message={ex.Message}");
            await transaction.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    public async Task<SupplierFinancialPaymentResult> CreatePaymentAsync(CreateSupplierPaymentRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(cancellationToken);
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(System.Data.IsolationLevel.Serializable, cancellationToken);
        try
        {
            var result = await runtime.PayAsync(connection, transaction, new SupplierFinancialPaymentRequest(request.SupplierId, request.SupplierInvoiceId, request.Amount, request.PaymentDate, request.CashAccountId, request.PaymentKind, request.PaymentMethod, request.ReferenceNumber, request.Notes, request.SourceOperationId, user.Username, request.CurrencyCode), cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            audit.Record(user, "SupplierPayment.Create", request.SourceOperationId, result.SupplierPaymentId, correlationId);
            return result;
        }
        catch
        {
            await transaction.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    public async Task<SupplierFinancialAllocationResult> AllocateAsync(AllocateSupplierPaymentRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(cancellationToken);
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(System.Data.IsolationLevel.Serializable, cancellationToken);
        try
        {
            var result = await runtime.AllocateAsync(connection, transaction, request.SupplierPaymentId, request.SupplierInvoiceId, request.Amount, request.AllocationDate, request.SourceOperationId, request.ReferenceNumber, user.Username, cancellationToken);
            await transaction.CommitAsync(cancellationToken);
            audit.Record(user, "SupplierPaymentAllocation.Create", request.SourceOperationId, result.SupplierPaymentAllocationId, correlationId);
            return result;
        }
        catch
        {
            await transaction.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    public async Task<SupplierFinancialReversalWorkflowResult> ReverseAsync(ReverseSupplierFinancialRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken)
    {
        await using var connection = connections.Create();
        await connection.OpenAsync(cancellationToken);
        await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync(System.Data.IsolationLevel.Serializable, cancellationToken);
        try
        {
            var accountingEventId = request.DocumentType.Trim() switch
            {
                "Invoice" => await runtime.ReverseInvoiceAsync(connection, transaction, request.DocumentId, request.SourceOperationId, request.DocumentType, request.Reason, user.Username, cancellationToken),
                "Payment" => await runtime.ReversePaymentAsync(connection, transaction, request.DocumentId, request.SourceOperationId, request.DocumentType, request.Reason, user.Username, cancellationToken),
                "Allocation" => await runtime.ReverseAllocationAsync(connection, transaction, request.DocumentId, request.SourceOperationId, request.DocumentType, request.Reason, user.Username, cancellationToken),
                _ => throw new ArgumentException("DocumentType must be Invoice, Payment, or Allocation.")
            };
            await transaction.CommitAsync(cancellationToken);
            audit.Record(user, $"Supplier{request.DocumentType.Trim()}.Reverse", request.SourceOperationId, request.DocumentId, correlationId);
            return new SupplierFinancialReversalWorkflowResult(request.DocumentType.Trim(), request.DocumentId, accountingEventId, request.SourceOperationId);
        }
        catch
        {
            await transaction.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    private static async Task EnsureFixedAssetsAsync(SqlConnection connection, SqlTransaction transaction, int invoiceId, CreateSupplierInvoiceRequestDto request, string createdBy, CancellationToken cancellationToken)
    {
        foreach (var (line, index) in request.Lines!.Select((line, index) => (line, index)))
        {
            if (!string.Equals(line.ItemType, "FixedAsset", StringComparison.OrdinalIgnoreCase))
                continue;

            var lineOperationId = DeriveLineOperationId(request.SourceOperationId, index);
            var assetName = (line.ItemDescription ?? string.Empty).Trim();
            if (string.IsNullOrWhiteSpace(assetName))
                throw new InvalidOperationException("Fixed asset name is required.");

            var lineIdCommand = new SqlCommand("SELECT SupplierInvoiceLineId FROM dbo.SupplierInvoiceLines WHERE SupplierInvoiceId=@invoiceId AND SourceOperationId=@operationId", connection, transaction);
            lineIdCommand.Parameters.AddWithValue("@invoiceId", invoiceId);
            lineIdCommand.Parameters.AddWithValue("@operationId", lineOperationId);
            await using (lineIdCommand)
            {
                var lineId = await lineIdCommand.ExecuteScalarAsync(cancellationToken);
                if (lineId is null)
                    throw new InvalidOperationException("Fixed asset supplier invoice line was not created.");

                var assetCommand = new SqlCommand(@"
IF EXISTS (SELECT 1 FROM dbo.FixedAssets WITH(UPDLOCK,HOLDLOCK) WHERE SourceOperationId=@operationId)
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM dbo.FixedAssets
        WHERE SourceOperationId=@operationId
          AND SupplierId=@supplierId
          AND SupplierInvoiceId=@invoiceId
          AND SupplierInvoiceLineId=@lineId
          AND AssetName=@assetName
          AND Category=@category
          AND OriginalValue=@originalValue
          AND Quantity=@quantity
          AND AcquisitionDate=@acquisitionDate
          AND Status=N'Active')
        THROW 52721, N'FIXED_ASSET_IDEMPOTENCY_CONFLICT', 1;
END
ELSE
BEGIN
    INSERT dbo.FixedAssets
        (AssetName,Category,Description,OriginalValue,Quantity,AcquisitionDate,Status,ReferenceNumber,
         SupplierId,SupplierInvoiceId,SupplierInvoiceLineId,SourceOperationId,CreatedBy)
    VALUES
        (@assetName,@category,@description,@originalValue,@quantity,@acquisitionDate,N'Active',@referenceNumber,
         @supplierId,@invoiceId,@lineId,@operationId,@createdBy);
END;", connection, transaction);

                assetCommand.Parameters.AddWithValue("@operationId", lineOperationId);
                assetCommand.Parameters.AddWithValue("@supplierId", request.SupplierId);
                assetCommand.Parameters.AddWithValue("@invoiceId", invoiceId);
                assetCommand.Parameters.AddWithValue("@lineId", lineId);
                assetCommand.Parameters.AddWithValue("@assetName", assetName);
                assetCommand.Parameters.AddWithValue("@category", string.IsNullOrWhiteSpace(line.ProductType) ? "Fixed Asset" : line.ProductType.Trim());
                assetCommand.Parameters.AddWithValue("@description", string.IsNullOrWhiteSpace(line.ItemDescription) ? (object)DBNull.Value : line.ItemDescription.Trim());
                var originalValue = decimal.Round(line.Quantity * line.UnitCost, 2, MidpointRounding.AwayFromZero);
                var originalValueParameter = assetCommand.Parameters.Add("@originalValue", SqlDbType.Decimal);
                originalValueParameter.Precision = 18;
                originalValueParameter.Scale = 2;
                originalValueParameter.Value = originalValue;
                var quantityParameter = assetCommand.Parameters.Add("@quantity", SqlDbType.Decimal);
                quantityParameter.Precision = 18;
                quantityParameter.Scale = 6;
                quantityParameter.Value = line.Quantity;
                assetCommand.Parameters.AddWithValue("@acquisitionDate", request.InvoiceDate.ToDateTime(TimeOnly.MinValue));
                assetCommand.Parameters.AddWithValue("@referenceNumber", request.InvoiceNumber);
                assetCommand.Parameters.AddWithValue("@createdBy", createdBy);

                try
                {
                    await assetCommand.ExecuteNonQueryAsync(cancellationToken);
                }
                catch (SqlException exception) when (exception.Number == 52721)
                {
                    throw new InvalidOperationException(exception.Message, exception);
                }
            }
        }
    }

    private static async Task EnsureInvoicePurchaseOrderAsync(SqlConnection connection, SqlTransaction transaction, int invoiceId, int supplierId, int purchaseOrderId, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand("UPDATE dbo.SupplierInvoices SET PurchaseOrderId=@purchaseOrderId WHERE SupplierInvoiceId=@invoiceId AND SupplierId=@supplierId AND PurchaseOrderId IS NULL AND EXISTS (SELECT 1 FROM dbo.PurchaseOrders WHERE PurchaseOrderId=@purchaseOrderId AND SupplierId=@supplierId);", connection, transaction);
        command.Parameters.AddWithValue("@purchaseOrderId", purchaseOrderId);
        command.Parameters.AddWithValue("@invoiceId", invoiceId);
        command.Parameters.AddWithValue("@supplierId", supplierId);
        if (await command.ExecuteNonQueryAsync(cancellationToken) == 1) return;

        await using var verify = new SqlCommand("SELECT PurchaseOrderId FROM dbo.SupplierInvoices WHERE SupplierInvoiceId=@invoiceId AND SupplierId=@supplierId;", connection, transaction);
        verify.Parameters.AddWithValue("@invoiceId", invoiceId);
        verify.Parameters.AddWithValue("@supplierId", supplierId);
        var value = await verify.ExecuteScalarAsync(cancellationToken);
        if (value is not int existingPurchaseOrderId || existingPurchaseOrderId != purchaseOrderId)
            throw new InvalidOperationException("Supplier invoice purchase order link is invalid or conflicts with the existing invoice.");
    }

    private static async Task EnsureInvoiceLinesAsync(SqlConnection connection, SqlTransaction transaction, int invoiceId, CreateSupplierInvoiceRequestDto request, string createdBy, CancellationToken cancellationToken)
    {
        if (request.Lines is not { Count: > 0 }) throw new ArgumentException("Supplier invoice lines are required.");
        var total = request.Lines.Sum(line => decimal.Round(line.Quantity * line.UnitCost, 6, MidpointRounding.AwayFromZero));
        if (total != request.Amount) throw new InvalidOperationException("Supplier invoice amount must equal the lines total.");

        var supportsProductType = await ColumnExistsAsync(connection, transaction, "dbo.SupplierInvoiceLines", "ProductType", cancellationToken);
        var supportsUnitCode = await ColumnExistsAsync(connection, transaction, "dbo.SupplierInvoiceLines", "UnitCode", cancellationToken);
        var supportsItemCount = await ColumnExistsAsync(connection, transaction, "dbo.SupplierInvoiceLines", "ItemCount", cancellationToken);

        for (var index = 0; index < request.Lines.Count; index++)
        {
            var line = request.Lines[index];
            var operationId = DeriveLineOperationId(request.SourceOperationId, index);
            var isFixedAsset = string.Equals(line.ItemType, "FixedAsset", StringComparison.OrdinalIgnoreCase);
            if (isFixedAsset && line.InventoryItemId.HasValue)
                throw new InvalidOperationException("Fixed assets cannot be linked to InventoryItems.");

            var columns = new List<string>
            {
                "SupplierInvoiceId",
                "InventoryItemId",
                "ItemDescription",
                "ItemType",
                "SupplierItemCode",
                "Quantity",
                "UnitCost",
                "RollCount",
                "SourceOperationId",
                "Status",
                "CreatedBy"
            };
            var values = new List<string>
            {
                "@invoiceId",
                "@itemId",
                "@description",
                "@itemType",
                "@supplierItemCode",
                "@quantity",
                "@unitCost",
                "@rollCount",
                "@operation",
                "N'Posted'",
                "@createdBy"
            };

            var idempotencyChecks = new List<string>
            {
                "SupplierInvoiceId=@invoiceId",
                "((InventoryItemId=@itemId) OR (InventoryItemId IS NULL AND @itemId IS NULL))",
                "ItemDescription=@description",
                "ItemType=@itemType",
                "((SupplierItemCode IS NULL AND @supplierItemCode IS NULL) OR SupplierItemCode=@supplierItemCode)",
                "Quantity=@quantity",
                "UnitCost=@unitCost",
                "((RollCount IS NULL AND @rollCount IS NULL) OR RollCount=@rollCount)",
                "Status=N'Posted'"
            };

            if (supportsProductType)
            {
                columns.Add("ProductType");
                values.Add("@productType");
                idempotencyChecks.Add("((ProductType IS NULL AND @productType IS NULL) OR ProductType=@productType)");
            }
            if (supportsUnitCode)
            {
                columns.Add("UnitCode");
                values.Add("@unitCode");
                idempotencyChecks.Add("((UnitCode IS NULL AND @unitCode IS NULL) OR UnitCode=@unitCode)");
            }
            if (supportsItemCount)
            {
                columns.Add("ItemCount");
                values.Add("@itemCount");
                idempotencyChecks.Add("((ItemCount IS NULL AND @itemCount IS NULL) OR ItemCount=@itemCount)");
            }

            var idempotencySql = $@"
IF EXISTS (SELECT 1 FROM dbo.SupplierInvoiceLines WITH(UPDLOCK,HOLDLOCK) WHERE SourceOperationId=@operation)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.SupplierInvoiceLines WHERE SourceOperationId=@operation AND {string.Join(" AND ", idempotencyChecks)})
        THROW 52120, N'IDEMPOTENCY CONFLICT', 1;
END
ELSE
BEGIN
    IF @itemId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.InventoryItems WITH(UPDLOCK,HOLDLOCK) WHERE InventoryItemID=@itemId AND IsActive=1)
        THROW 52121, N'Supplier invoice inventory item is unavailable.', 1;
    INSERT dbo.SupplierInvoiceLines({string.Join(",", columns)})
    VALUES({string.Join(",", values)});
END";

            await using var command = new SqlCommand(idempotencySql, connection, transaction);
            command.Parameters.AddWithValue("@invoiceId", invoiceId);
            command.Parameters.AddWithValue("@itemId", isFixedAsset ? (object)DBNull.Value : line.InventoryItemId ?? (object)DBNull.Value);
            command.Parameters.AddWithValue("@description", (line.ItemDescription ?? string.Empty).Trim());
            command.Parameters.AddWithValue("@itemType", line.ItemType.Trim());
            command.Parameters.AddWithValue("@supplierItemCode", string.IsNullOrWhiteSpace(line.SupplierItemCode) ? DBNull.Value : line.SupplierItemCode.Trim());
            AddDecimal(command, "@quantity", line.Quantity);
            AddDecimal(command, "@unitCost", line.UnitCost);
            command.Parameters.AddWithValue("@rollCount", line.RollCount ?? (object)DBNull.Value);
            if (supportsProductType)
                command.Parameters.AddWithValue("@productType", string.IsNullOrWhiteSpace(line.ProductType) ? (object)DBNull.Value : line.ProductType.Trim());
            if (supportsUnitCode)
                command.Parameters.AddWithValue("@unitCode", string.IsNullOrWhiteSpace(line.UnitCode) ? (object)DBNull.Value : line.UnitCode.Trim());
            if (supportsItemCount)
            {
                var itemCount = line.ItemCount ?? line.Quantity;
                var parameter = command.Parameters.Add("@itemCount", SqlDbType.Decimal);
                parameter.Precision = 18;
                parameter.Scale = 6;
                parameter.Value = itemCount;
            }
            command.Parameters.Add("@operation", SqlDbType.UniqueIdentifier).Value = operationId;
            command.Parameters.AddWithValue("@createdBy", createdBy);
            try
            {
                await command.ExecuteNonQueryAsync(cancellationToken);
            }
            catch (SqlException exception) when (exception.Number is 52120 or 52121)
            {
                throw new InvalidOperationException(exception.Message, exception);
            }
        }
    }

    private static Guid DeriveLineOperationId(Guid invoiceOperationId, int index)
    {
        Span<byte> input = stackalloc byte[20];
        invoiceOperationId.TryWriteBytes(input);
        BitConverter.TryWriteBytes(input[16..], index);
        Span<byte> hash = stackalloc byte[32];
        SHA256.HashData(input, hash);
        hash[7] = (byte)((hash[7] & 0x0F) | 0x40);
        hash[8] = (byte)((hash[8] & 0x3F) | 0x80);
        return new Guid(hash[..16]);
    }

    private static async Task<bool> ColumnExistsAsync(SqlConnection connection, SqlTransaction transaction, string tableName, string columnName, CancellationToken cancellationToken)
    {
        await using var command = new SqlCommand(@"
            SELECT CAST(CASE WHEN EXISTS (
                SELECT 1
                FROM sys.columns c
                WHERE c.object_id = OBJECT_ID(@tableName)
                  AND c.name = @columnName
            ) THEN 1 ELSE 0 END AS bit)", connection, transaction);
        command.Parameters.AddWithValue("@tableName", tableName);
        command.Parameters.AddWithValue("@columnName", columnName);
        return Convert.ToBoolean(await command.ExecuteScalarAsync(cancellationToken));
    }

    private static void AddDecimal(SqlCommand command, string name, decimal value)
    {
        var parameter = command.Parameters.Add(name, SqlDbType.Decimal);
        parameter.Precision = 18;
        parameter.Scale = 6;
        parameter.Value = value;
    }
}