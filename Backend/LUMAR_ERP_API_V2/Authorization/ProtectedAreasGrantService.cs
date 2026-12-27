using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;

namespace LUMAR_ERP_API_V2.Authorization;

public sealed class ProtectedAreasGrantService(TimeProvider? timeProvider = null)
{
    public const string HeaderName = "X-Protected-Areas-Grant";
    private readonly TimeProvider clock = timeProvider ?? TimeProvider.System;
    private readonly ConcurrentDictionary<string, Grant> grants = new(StringComparer.Ordinal);

    public (string Token, DateTimeOffset ExpiresAtUtc) Issue(int userId, string sessionToken, TimeSpan duration)
    {
        if (userId <= 0 || string.IsNullOrWhiteSpace(sessionToken) || duration <= TimeSpan.Zero || duration > TimeSpan.FromHours(24))
            throw new ArgumentException("Invalid protected areas grant request.");

        var token = RandomNumberGenerator.GetBytes(32);
        var expiresAtUtc = clock.GetUtcNow().Add(duration);
        var sessionKey = SessionKey(sessionToken);
        foreach (var existing in grants)
            if (existing.Value.ExpiresAtUtc <= clock.GetUtcNow())
                grants.TryRemove(existing.Key, out _);
        grants[sessionKey] = new Grant(userId, token, expiresAtUtc);
        return (Convert.ToBase64String(token), expiresAtUtc);
    }

    public bool IsValid(int userId, string sessionToken, string grantToken)
    {
        if (userId <= 0 || string.IsNullOrWhiteSpace(sessionToken) || string.IsNullOrWhiteSpace(grantToken) || grantToken.Length != 44)
            return false;
        var sessionKey = SessionKey(sessionToken);
        if (!grants.TryGetValue(sessionKey, out var grant)) return false;
        if (grant.ExpiresAtUtc <= clock.GetUtcNow())
        {
            grants.TryRemove(new KeyValuePair<string, Grant>(sessionKey, grant));
            return false;
        }

        Span<byte> supplied = stackalloc byte[32];
        return grant.UserId == userId
            && Convert.TryFromBase64String(grantToken, supplied, out var written)
            && written == supplied.Length
            && CryptographicOperations.FixedTimeEquals(grant.Token, supplied);
    }

    public void Revoke(int userId, string sessionToken)
    {
        if (userId <= 0 || string.IsNullOrWhiteSpace(sessionToken)) return;
        var sessionKey = SessionKey(sessionToken);
        if (grants.TryGetValue(sessionKey, out var grant) && grant.UserId == userId)
            grants.TryRemove(new KeyValuePair<string, Grant>(sessionKey, grant));
    }

    private static string SessionKey(string sessionToken) =>
        Convert.ToBase64String(SHA256.HashData(Encoding.UTF8.GetBytes(sessionToken)));

    private sealed record Grant(int UserId, byte[] Token, DateTimeOffset ExpiresAtUtc);
}