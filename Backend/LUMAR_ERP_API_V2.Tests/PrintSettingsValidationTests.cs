using LUMAR_ERP_API_V2.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace LUMAR_ERP_API_V2.Tests;

public sealed class PrintSettingsValidationTests
{
    [Fact]
    public void NormalizeAndValidate_Allows_Approved_Print_Settings()
    {
        var result = PrintSettingsValidator.NormalizeAndValidate(new Dictionary<string, string>
        {
            ["MeasurementCardHeaderUseImage"] = "true",
            ["MeasurementCardHeaderName"] = "LUMAR",
            ["MeasurementCardLocation"] = "صنعاء",
            ["MeasurementCardPhone1"] = "777777777",
            ["MeasurementCardPhone2"] = "666666666",
            ["MeasurementCardHeaderImage"] = "https://example.com/logo.png",
            ["TailoringReceiptTerms"] = "شروط إيصال قابلة للتعديل",
            ["TailoringFinalInvoiceTerms"] = "شروط فاتورة قابلة للتعديل",
        });

        Assert.Equal(8, result.Count);
        Assert.Equal("true", result["MeasurementCardHeaderUseImage"]);
        Assert.Equal("LUMAR", result["MeasurementCardHeaderName"]);
    }

    [Fact]
    public void NormalizeAndValidate_Rejects_Unsupported_Key()
    {
        var ex = Assert.Throws<ArgumentException>(() =>
            PrintSettingsValidator.NormalizeAndValidate(new Dictionary<string, string>
            {
                ["UnknownSetting"] = "value",
            }));

        Assert.Contains("UnknownSetting", ex.Message);
    }

    [Fact]
    public void NormalizeAndValidate_Rejects_Invalid_Boolean_Value()
    {
        var ex = Assert.Throws<ArgumentException>(() =>
            PrintSettingsValidator.NormalizeAndValidate(new Dictionary<string, string>
            {
                ["MeasurementCardHeaderUseImage"] = "maybe",
            }));

        Assert.Contains("MeasurementCardHeaderUseImage", ex.Message);
    }

    [Fact]
    public async Task DocumentHeaderImageStorage_Saves_Png()
    {
        var root = Path.Combine(Path.GetTempPath(), $"lumar-header-{Guid.NewGuid():N}");
        var storage = new DocumentHeaderImageStorageService(
            root,
            NullLogger<DocumentHeaderImageStorageService>.Instance,
            "https://public-backend.example.com");
        var png = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01 };
        await using var stream = new MemoryStream(png);
        IFormFile file = new FormFile(stream, 0, png.Length, "file", "header.png")
        {
            Headers = new HeaderDictionary(),
            ContentType = "image/png",
        };

        var result = await storage.SaveAsync(file, CancellationToken.None);

        Assert.Equal("image/png", result.ContentType);
        Assert.StartsWith("/document-assets/", result.RelativeUrl);
        Assert.Equal("https://public-backend.example.com" + result.RelativeUrl, result.Url);
        Assert.True(File.Exists(result.TargetPath));

        Directory.Delete(root, recursive: true);
    }

    [Fact]
    public async Task DocumentHeaderImageStorage_Rejects_NonImage()
    {
        var root = Path.Combine(Path.GetTempPath(), $"lumar-header-{Guid.NewGuid():N}");
        var storage = new DocumentHeaderImageStorageService(root);
        var text = System.Text.Encoding.UTF8.GetBytes("not an image");
        await using var stream = new MemoryStream(text);
        IFormFile file = new FormFile(stream, 0, text.Length, "file", "header.txt")
        {
            Headers = new HeaderDictionary(),
            ContentType = "text/plain",
        };

        var exception = await Assert.ThrowsAsync<InvalidOperationException>(
            () => storage.SaveAsync(file, CancellationToken.None));

        Assert.Contains("PNG", exception.Message);
    }
}
