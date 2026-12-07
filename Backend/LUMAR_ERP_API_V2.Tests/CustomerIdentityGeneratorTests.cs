using LUMAR_ERP_API_V2.Utilities;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class CustomerIdentityGeneratorTests
{
    [Fact]
    public void IndependentGenerators_ProduceValidDistinctIdentities()
    {
        var first = new CustomerIdentityGenerator();
        var second = new CustomerIdentityGenerator();
        var codes = new HashSet<string>(StringComparer.Ordinal);
        var identifiers = new HashSet<Guid>();
        for (var sample = 0; sample < 100_000; sample++)
        {
            var generator = sample % 2 == 0 ? first : second;
            var code = generator.GenerateCustomerCode();
            var identifier = generator.GenerateGlobalCustomerUid();
            Assert.Equal(13, code.Length);
            Assert.Matches("^C-[A-Z][0-9]{4}-[A-Z][0-9]{4}$", code);
            Assert.True(generator.ValidateNewCustomerCode(code));
            Assert.Equal(7, identifier.Version);
            Assert.Contains(identifier.ToString("D")[19], "89ab");
            Assert.True(codes.Add(code));
            Assert.True(identifiers.Add(identifier));
        }
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("C10149")]
    [InlineData("C-A7K3M-9Q8X2-RD4F")]
    [InlineData("C-a1234-B5678")]
    [InlineData("C-A123-B5678")]
    [InlineData("C-A12345-B5678")]
    [InlineData("C-A1234-b5678")]
    [InlineData("C-A1234-55678")]
    [InlineData(" C-A1234-B5678")]
    [InlineData("C-A1234-B5678\n")]
    public void Validation_RejectsNonContractCodes(string? code)
    {
        Assert.False(new CustomerIdentityGenerator().ValidateNewCustomerCode(code));
    }

    [Fact]
    public void Validation_AcceptsDocumentedExample()
    {
        Assert.True(new CustomerIdentityGenerator().ValidateNewCustomerCode("C-A1234-B5678"));
    }
}