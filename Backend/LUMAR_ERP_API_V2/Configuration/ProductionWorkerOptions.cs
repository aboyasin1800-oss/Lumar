namespace LUMAR_ERP_API_V2.Configuration;

public sealed class ProductionWorkerOptions
{
    public const string SectionName = "BackgroundWorkers";

    public bool OutboundMessagesEnabled { get; init; }
    public bool LoyaltyFreezeEnabled { get; init; }
    public bool FridayGreetingEnabled { get; init; }

    public static ProductionWorkerOptions Resolve(IConfiguration configuration, bool isProduction)
    {
        var section = configuration.GetSection(SectionName);
        if (!isProduction)
        {
            return new ProductionWorkerOptions
            {
                OutboundMessagesEnabled = section.GetValue<bool?>("OutboundMessagesEnabled") ?? true,
                LoyaltyFreezeEnabled = section.GetValue<bool?>("LoyaltyFreezeEnabled") ?? true,
                FridayGreetingEnabled = section.GetValue<bool?>("FridayGreetingEnabled") ?? true
            };
        }

        return new ProductionWorkerOptions
        {
            OutboundMessagesEnabled = section.GetValue<bool>("OutboundMessagesEnabled"),
            LoyaltyFreezeEnabled = section.GetValue<bool>("LoyaltyFreezeEnabled"),
            FridayGreetingEnabled = section.GetValue<bool>("FridayGreetingEnabled")
        };
    }
}
