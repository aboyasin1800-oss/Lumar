using Microsoft.Extensions.Logging;

namespace LUMAR_ERP_API_V2.Services;

public sealed record DocumentHeaderImageUploadResult(
    string FileName,
    string RelativeUrl,
    string Url,
    string ContentType,
    long Size,
    string TargetPath);

public sealed class DocumentHeaderImageStorageService
{
    private static readonly HashSet<string> AllowedContentTypes = new(StringComparer.OrdinalIgnoreCase)
    {
        "image/png",
        "image/jpeg",
    };

    private const long MaxBytes = 10 * 1024 * 1024;

    private readonly string _rootPath;
    private readonly ILogger<DocumentHeaderImageStorageService>? _logger;
    private readonly string? _publicBaseUrl;

    public DocumentHeaderImageStorageService(
        string rootPath,
        ILogger<DocumentHeaderImageStorageService>? logger = null,
        string? publicBaseUrl = null)
    {
        _rootPath = Path.GetFullPath(string.IsNullOrWhiteSpace(rootPath)
            ? Path.Combine(Environment.CurrentDirectory, "wwwroot", "document-assets")
            : rootPath);
        _logger = logger;
        _publicBaseUrl = string.IsNullOrWhiteSpace(publicBaseUrl) ? null : publicBaseUrl.TrimEnd('/');
    }

    public async Task<DocumentHeaderImageUploadResult> SaveAsync(
        IFormFile file,
        CancellationToken cancellationToken)
    {
        if (file is null || file.Length <= 0)
        {
            throw new InvalidOperationException("يجب اختيار صورة صالحة.");
        }

        if (file.Length > MaxBytes)
        {
            throw new InvalidOperationException("حجم صورة الرأس يجب ألا يتجاوز 10 ميجابايت.");
        }

        await using var input = file.OpenReadStream();
        using var buffer = new MemoryStream();
        await input.CopyToAsync(buffer, cancellationToken);
        var bytes = buffer.ToArray();

        var contentType = DetectContentType(bytes, file.FileName);
        if (string.IsNullOrWhiteSpace(contentType) || !AllowedContentTypes.Contains(contentType))
        {
            throw new InvalidOperationException("نوع الصورة غير مدعوم. استخدم PNG أو JPG/JPEG.");
        }

        Directory.CreateDirectory(_rootPath);

        var extension = contentType == "image/png" ? ".png" : ".jpg";
        var fileName = $"{Guid.NewGuid():N}{extension}";
        var targetPath = Path.Combine(_rootPath, fileName);

        try
        {
            await File.WriteAllBytesAsync(targetPath, bytes, cancellationToken);
        }
        catch (IOException exception)
        {
            _logger?.LogError(exception, "Failed to persist document header image at {Path}", targetPath);
            throw new InvalidOperationException("تعذر حفظ صورة الرأس.", exception);
        }

        var relativeUrl = $"/document-assets/{fileName}";
        var url = string.IsNullOrWhiteSpace(_publicBaseUrl)
            ? relativeUrl
            : $"{_publicBaseUrl}{relativeUrl}";

        return new DocumentHeaderImageUploadResult(
            fileName,
            relativeUrl,
            url,
            contentType,
            bytes.LongLength,
            targetPath);
    }

    private static string? DetectContentType(byte[] bytes, string fileName)
    {
        if (bytes.Length >= 8 &&
            bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 &&
            bytes[4] == 0x0D && bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A)
        {
            return "image/png";
        }

        if (bytes.Length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF)
        {
            return "image/jpeg";
        }

        return null;
    }
}
