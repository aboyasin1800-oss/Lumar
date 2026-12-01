using System.Reflection;
using LUMAR_ERP_API_V2.Repositories;
using Microsoft.Data.SqlClient;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public class OrderTransactionLifecycleTests
{
    [Fact]
    public void ShouldNotAttemptRollbackAfterSuccessfulCommit()
    {
        Assert.False(OrderRepository.ShouldRollbackAfterFailure(committed: true, transactionUsable: true));
        Assert.False(OrderRepository.ShouldRollbackAfterFailure(committed: true, transactionUsable: false));
    }

    [Fact]
    public void ShouldAttemptRollbackOnlyBeforeCommitAndWhenTransactionIsStillUsable()
    {
        Assert.True(OrderRepository.ShouldRollbackAfterFailure(committed: false, transactionUsable: true));
        Assert.False(OrderRepository.ShouldRollbackAfterFailure(committed: false, transactionUsable: false));
    }

    [Theory]
    [InlineData(null, null)]
    [InlineData(" \t ", null)]
    [InlineData(" note ", "note")]
    [InlineData(123, 123)]
    public void ShouldPreserveNullableSqlParameterValues(object? value, object? expectedValue)
    {
        var method = typeof(OrderRepository).GetMethod("AddNullable", BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(method);

        using var command = new SqlCommand();
        method.Invoke(null, [command, "@value", value]);

        Assert.Equal(expectedValue ?? DBNull.Value, command.Parameters["@value"].Value);
    }
}
