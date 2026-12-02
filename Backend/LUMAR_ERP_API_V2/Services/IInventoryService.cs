using LUMAR_ERP_API_V2.DTOs.Inventory;
namespace LUMAR_ERP_API_V2.Services;
public interface IInventoryService
{
    Task<IReadOnlyList<InventoryItemDto>> GetItemsAsync(CancellationToken ct);
    Task<InventoryItemDto?> GetItemByIdAsync(int id, CancellationToken ct);
    Task<IReadOnlyList<InventoryTransactionDto>> GetTransactionsAsync(CancellationToken ct);
    Task<IReadOnlyList<InventoryWarehouseSummaryDto>> GetWarehouseSummariesAsync(CancellationToken ct);
    Task<IReadOnlyList<InventoryWarehouseDto>> GetWarehousesAsync(CancellationToken ct);
    Task<IReadOnlyList<GoodsReceiptDifferenceDto>> GetGoodsReceiptDifferencesAsync(int goodsReceiptId, CancellationToken ct);
    Task<IReadOnlyList<PendingGoodsReceiptStorageDto>> GetPendingGoodsReceiptStorageAsync(CancellationToken ct);
    Task<IReadOnlyList<FabricDto>> GetFabricsAsync(CancellationToken ct);
    Task<(FabricDto? Fabric, bool IsAmbiguous)> GetFabricByCodeAsync(string fabricCode, CancellationToken ct);
    Task<IReadOnlyList<FabricRollLabelDto>> GetFabricRollLabelsAsync(int? goodsReceiptItemId, string? catalogNumber, string? fabricCode, CancellationToken ct);
    Task<RecordFabricRollLabelPrintResult> RecordFabricRollLabelPrintAsync(RecordFabricRollLabelPrintRequest request, int? printedByUserId, CancellationToken ct);
    Task<IReadOnlyList<ReadyMadeProductDto>> GetReadyMadeAsync(CancellationToken ct);
    Task<ReadyMadeProductDto?> GetReadyMadeByIdAsync(int readyMadeInventoryProductId, CancellationToken ct);
    Task<ReadyMadeProductDto?> RecordReadyMadeSaleCostAsync(int readyMadeInventoryProductId, CancellationToken ct);
    Task<IReadOnlyList<ImportedReadyMadeProductDto>> GetImportedAsync(CancellationToken ct);
    Task<IReadOnlyList<InventoryItemDto>> GetToolsAsync(CancellationToken ct);
    Task<ToolIssuanceResultDto?> IssueToolOperationalAsync(CreateToolOperationalIssueDto request, CancellationToken ct);
    Task<ToolIssuanceResultDto?> IssueToolCustodyAsync(CreateToolCustodyIssueDto request, CancellationToken ct);
    Task<ToolIssuanceResultDto?> ReturnToolCustodyAsync(ReturnToolCustodyDto request, CancellationToken ct);
    Task<ToolIssuanceResultDto?> ReverseToolOperationalIssueAsync(ReverseToolOperationalIssueDto request, CancellationToken ct);
    Task<IReadOnlyList<ToolIssuanceHistoryDto>> GetToolIssuanceHistoryAsync(CancellationToken ct);
    Task<IReadOnlyList<OpenToolCustodyDto>> GetOpenToolCustodyAsync(CancellationToken ct);
    Task<ImportedReadyMadeProductDto?> UpsertImportedProductAsync(CreateImportedProductDto product, CancellationToken ct);
    Task<InventoryItemDto?> UpsertToolItemAsync(CreateToolItemDto tool, CancellationToken ct);
    Task<FabricBatchResultDto?> ReceiveFabricBatchAsync(CreateFabricBatchDto batch, CancellationToken ct);
    Task<InventoryFoundationPostingResultDto?> ReceiveFabricInventoryAsync(ReceiveFabricInventoryDto request, CancellationToken ct);
    Task<InventoryFoundationPostingResultDto?> ReceiveConsumableInventoryAsync(ReceiveConsumableInventoryDto request, CancellationToken ct);
    Task<InventoryFoundationPostingResultDto?> ConsumeFabricInventoryAsync(ConsumeFabricInventoryDto request, CancellationToken ct);
    Task<InventoryFoundationPostingResultDto?> ConsumeConsumableInventoryAsync(ConsumeConsumableInventoryDto request, CancellationToken ct);
}