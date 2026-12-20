using LUMAR_ERP_API_V2.Authorization;
using LUMAR_ERP_API_V2.Controllers;
using LUMAR_ERP_API_V2.DTOs.Auth;
using LUMAR_ERP_API_V2.DTOs.Inventory;
using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class GoodsReceiptAuthorizationTests
{
    [Fact]
    public async Task Authorized_financial_manager_can_create_receipt_without_test_grant()
    {
        var coordinator = new FakeGoodsReceiptCoordinator();
        var controller = new GoodsReceiptOperationsController(
            coordinator,
            new FakeUserContext(User("Authorized Financial Manager")),
            null!,
            null!);

        var request = new CreateGoodsReceiptRequestDto(
            7,
            null,
            1,
            "RCPT-NOGRANT",
            DateTime.Today,
            null,
            Guid.NewGuid(),
            [new CreateGoodsReceiptItemDto
            {
                InventoryItemId = 11,
                ItemDescription = "Material",
                Quantity = 1m,
                UnitCost = 10m
            }]);

        var result = await controller.CreateReceipt(request, CancellationToken.None);

        Assert.Equal(201, ((ObjectResult)result.Result!).StatusCode);
        Assert.True(coordinator.CreateCalled);
    }

    [Fact]
    public async Task Authorized_financial_manager_can_reverse_receipt_without_test_grant()
    {
        var coordinator = new FakeGoodsReceiptCoordinator();
        var controller = new GoodsReceiptOperationsController(
            coordinator,
            new FakeUserContext(User("Authorized Financial Manager")),
            null!,
            null!);

        var result = await controller.ReverseReceipt(
            new ReverseGoodsReceiptRequestDto(10, Guid.NewGuid(), "Correction"),
            CancellationToken.None);

        Assert.IsType<OkObjectResult>(result.Result);
        Assert.True(coordinator.ReverseCalled);
    }

    [Fact]
    public async Task Purchasing_manager_is_forbidden_from_goods_receipt()
    {
        var coordinator = new FakeGoodsReceiptCoordinator();
        var controller = new GoodsReceiptOperationsController(
            coordinator,
            new FakeUserContext(User("Purchasing Manager")),
            null!,
            null!);

        var result = await controller.CreateReceipt(
            new CreateGoodsReceiptRequestDto(
                7,
                null,
                1,
                "RCPT-FORBIDDEN",
                DateTime.Today,
                null,
                Guid.NewGuid(),
                [new CreateGoodsReceiptItemDto
                {
                    InventoryItemId = 11,
                    ItemDescription = "Material",
                    Quantity = 1m,
                    UnitCost = 10m
                }]),
            CancellationToken.None);

        var forbidden = Assert.IsType<ObjectResult>(result.Result);
        Assert.Equal(StatusCodes.Status403Forbidden, forbidden.StatusCode);
        Assert.False(coordinator.CreateCalled);
    }

    private static CurrentUserDto User(string role) => new(7, "es7-user", "ES7 User", role, true, null);

    private sealed class FakeUserContext(CurrentUserDto? user) : IAuthenticatedUserContext
    {
        public Task<CurrentUserDto?> GetCurrentUserAsync(CancellationToken cancellationToken = default) => Task.FromResult(user);
    }

    private sealed class FakeGoodsReceiptCoordinator : IGoodsReceiptWorkflowCoordinator
    {
        public bool CreateCalled { get; private set; }
        public bool ReverseCalled { get; private set; }

        public Task<GoodsReceiptRuntimeResult> CreateAsync(CreateGoodsReceiptRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken)
        {
            CreateCalled = true;
            return Task.FromResult(new GoodsReceiptRuntimeResult(10, request.ReceiptNumber, false));
        }

        public Task<GoodsReceiptReversalResult> ReverseAsync(ReverseGoodsReceiptRequestDto request, CurrentUserDto user, string correlationId, CancellationToken cancellationToken)
        {
            ReverseCalled = true;
            return Task.FromResult(new GoodsReceiptReversalResult(20, false));
        }
    }
}
