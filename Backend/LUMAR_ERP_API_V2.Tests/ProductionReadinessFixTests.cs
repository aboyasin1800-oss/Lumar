using LUMAR_ERP_API_V2.Configuration;
using LUMAR_ERP_API_V2.Services;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class ProductionReadinessFixTests
{
    [Fact]
    public void ProductionWorkerOptions_DefaultToDisabled()
    {
        var configuration = new ConfigurationBuilder().Build();

        var options = ProductionWorkerOptions.Resolve(configuration, isProduction: true);

        Assert.False(options.OutboundMessagesEnabled);
        Assert.False(options.LoyaltyFreezeEnabled);
        Assert.False(options.FridayGreetingEnabled);
    }

    [Fact]
    public void DevelopmentWorkerOptions_PreserveExistingDefaults()
    {
        var configuration = new ConfigurationBuilder().Build();

        var options = ProductionWorkerOptions.Resolve(configuration, isProduction: false);

        Assert.True(options.OutboundMessagesEnabled);
        Assert.True(options.LoyaltyFreezeEnabled);
        Assert.True(options.FridayGreetingEnabled);
    }

    [Fact]
    public void ProductionWhatsAppLifecycleIsExternalAndNoWindowsHost()
    {
        var configuration = new ConfigurationBuilder().AddInMemoryCollection(
            new Dictionary<string, string?>
            {
                ["LocalWhatsAppGateway:GatewayLifecycle"] = "ExternalService",
                ["LocalWhatsAppGateway:BaseUrl"] = "http://127.0.0.1:5094",
                ["LocalWhatsAppGateway:AutoStart"] = "false"
            }).Build();

        Assert.Equal(LocalWhatsAppGatewayLifecycle.ExternalService,
            LocalWhatsAppFoundationRegistration.ResolveGatewayLifecycle(configuration, true));
        Assert.False(configuration.GetValue<bool>("LocalWhatsAppGateway:AutoStart"));
    }
}
