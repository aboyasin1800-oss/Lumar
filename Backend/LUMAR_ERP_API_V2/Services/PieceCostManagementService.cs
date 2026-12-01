using LUMAR_ERP_API_V2.DTOs.Pricing;
using LUMAR_ERP_API_V2.Repositories;

namespace LUMAR_ERP_API_V2.Services;

public sealed class PieceCostManagementService(IPieceCostManagementRepository repository)
    : IPieceCostManagementService
{
    public Task<IReadOnlyList<PieceCostManagementDto>> GetAllAsync(CancellationToken cancellationToken, bool includeVersion = false) =>
        repository.GetAllAsync(cancellationToken, includeVersion);

    public Task<PieceCostManagementDto?> UpdateAsync(
        int productTypeId,
        UpdatePieceCostManagementDto request,
        string actor,
        CancellationToken cancellationToken) =>
        repository.UpdateAsync(productTypeId, request, actor, cancellationToken);
}