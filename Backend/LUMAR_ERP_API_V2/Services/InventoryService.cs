using LUMAR_ERP_API_V2.DTOs.Inventory;
using LUMAR_ERP_API_V2.Repositories;

namespace LUMAR_ERP_API_V2.Services;

public sealed class InventoryService(IInventoryRepository repository) : IInventoryService
{
    public Task<IReadOnlyList<InventoryItemDto>> GetItemsAsync(CancellationToken ct) => repository.GetItemsAsync(ct);
    public Task<InventoryItemDto?> GetItemByIdAsync(int id, CancellationToken ct) => repository.GetItemByIdAsync(id, ct);
    public Task<IReadOnlyList<InventoryTransactionDto>> GetTransactionsAsync(CancellationToken ct) => repository.GetTransactionsAsync(ct);
    public Task<IReadOnlyList<InventoryWarehouseSummaryDto>> GetWarehouseSummariesAsync(CancellationToken ct) => repository.GetWarehouseSummariesAsync(ct);
    public Task<IReadOnlyList<InventoryWarehouseDto>> GetWarehousesAsync(CancellationToken ct) => repository.GetWarehousesAsync(ct);
    public Task<IReadOnlyList<GoodsReceiptDifferenceDto>> GetGoodsReceiptDifferencesAsync(int goodsReceiptId, CancellationToken ct) => repository.GetGoodsReceiptDifferencesAsync(goodsReceiptId, ct);
    public Task<IReadOnlyList<PendingGoodsReceiptStorageDto>> GetPendingGoodsReceiptStorageAsync(CancellationToken ct) => repository.GetPendingGoodsReceiptStorageAsync(ct);
    public Task<IReadOnlyList<FabricDto>> GetFabricsAsync(CancellationToken ct) => repository.GetFabricsAsync(ct);
    public Task<(FabricDto? Fabric, bool IsAmbiguous)> GetFabricByCodeAsync(string fabricCode, CancellationToken ct) => repository.GetFabricByCodeAsync(fabricCode, ct);
    public Task<IReadOnlyList<FabricRollLabelDto>> GetFabricRollLabelsAsync(int? goodsReceiptItemId, string? catalogNumber, string? fabricCode, CancellationToken ct) => repository.GetFabricRollLabelsAsync(goodsReceiptItemId, catalogNumber, fabricCode, ct);
    public Task<RecordFabricRollLabelPrintResult> RecordFabricRollLabelPrintAsync(RecordFabricRollLabelPrintRequest request, int? printedByUserId, CancellationToken ct) => repository.RecordFabricRollLabelPrintAsync(request, printedByUserId, ct);
    public Task<IReadOnlyList<ReadyMadeProductDto>> GetReadyMadeAsync(CancellationToken ct) => repository.GetReadyMadeAsync(ct);
    public Task<ReadyMadeProductDto?> GetReadyMadeByIdAsync(int readyMadeInventoryProductId, CancellationToken ct) => repository.GetReadyMadeByIdAsync(readyMadeInventoryProductId, ct);
    public Task<ReadyMadeProductDto?> RecordReadyMadeSaleCostAsync(int readyMadeInventoryProductId, CancellationToken ct) => repository.RecordReadyMadeSaleCostAsync(readyMadeInventoryProductId, ct);
    public Task<IReadOnlyList<ImportedReadyMadeProductDto>> GetImportedAsync(CancellationToken ct) => repository.GetImportedAsync(ct);
    public Task<IReadOnlyList<InventoryItemDto>> GetToolsAsync(CancellationToken ct) => repository.GetToolsAsync(ct);
    public Task<ToolIssuanceResultDto?> IssueToolOperationalAsync(CreateToolOperationalIssueDto request, CancellationToken ct) => repository.IssueToolOperationalAsync(request, ct);
    public Task<ToolIssuanceResultDto?> IssueToolCustodyAsync(CreateToolCustodyIssueDto request, CancellationToken ct) => repository.IssueToolCustodyAsync(request, ct);
    public Task<ToolIssuanceResultDto?> ReturnToolCustodyAsync(ReturnToolCustodyDto request, CancellationToken ct) => repository.ReturnToolCustodyAsync(request, ct);
    public Task<ToolIssuanceResultDto?> ReverseToolOperationalIssueAsync(ReverseToolOperationalIssueDto request, CancellationToken ct) => repository.ReverseToolOperationalIssueAsync(request, ct);
    public Task<IReadOnlyList<ToolIssuanceHistoryDto>> GetToolIssuanceHistoryAsync(CancellationToken ct) => repository.GetToolIssuanceHistoryAsync(ct);
    public Task<IReadOnlyList<OpenToolCustodyDto>> GetOpenToolCustodyAsync(CancellationToken ct) => repository.GetOpenToolCustodyAsync(ct);
    public Task<ImportedReadyMadeProductDto?> UpsertImportedProductAsync(CreateImportedProductDto product, CancellationToken ct) => repository.UpsertImportedProductAsync(product, ct);
    public Task<InventoryItemDto?> UpsertToolItemAsync(CreateToolItemDto tool, CancellationToken ct) => repository.UpsertToolItemAsync(tool, ct);
    public Task<FabricBatchResultDto?> ReceiveFabricBatchAsync(CreateFabricBatchDto batch, CancellationToken ct) => repository.ReceiveFabricBatchAsync(batch, ct);
    public Task<InventoryFoundationPostingResultDto?> ReceiveFabricInventoryAsync(ReceiveFabricInventoryDto request, CancellationToken ct) => repository.ReceiveFabricInventoryAsync(request, ct);
    public Task<InventoryFoundationPostingResultDto?> ReceiveConsumableInventoryAsync(ReceiveConsumableInventoryDto request, CancellationToken ct) => repository.ReceiveConsumableInventoryAsync(request, ct);
    public Task<InventoryFoundationPostingResultDto?> ConsumeFabricInventoryAsync(ConsumeFabricInventoryDto request, CancellationToken ct) => repository.ConsumeFabricInventoryAsync(request, ct);
    public Task<InventoryFoundationPostingResultDto?> ConsumeConsumableInventoryAsync(ConsumeConsumableInventoryDto request, CancellationToken ct) => repository.ConsumeConsumableInventoryAsync(request, ct);
}