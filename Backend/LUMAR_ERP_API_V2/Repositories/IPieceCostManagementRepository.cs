using LUMAR_ERP_API_V2.DTOs.Pricing;

namespace LUMAR_ERP_API_V2.Repositories;

public interface IPieceCostManagementRepository
{
    Task<IReadOnlyList<PieceCostManagementDto>> GetAllAsync(CancellationToken cancellationToken, bool includeVersion = false);

    Task<PieceCostManagementDto?> UpdateAsync(
        int productTypeId,
        UpdatePieceCostManagementDto request,
        string actor,
        CancellationToken cancellationToken);
}