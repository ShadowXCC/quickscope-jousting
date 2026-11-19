using System.Security.Claims;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using Qsj.Service.Game;

namespace Qsj.Service.Auth;

/// <summary>
/// The service's own tokens (M25): what a player holds after a verified Steam sign-in, for an hour.
/// HS256 under the signing key in Key Vault: only this service makes them and only this service
/// reads them, so a shared key is enough. Renewed by signing in with a fresh Steam ticket.
/// </summary>
public sealed class PlayerTokens(IOptions<TokenOptions> options, TimeProvider clock)
{
    public const string Scheme = "Player";
    public const string DevAdminScheme = "DevAdmin";
    public const string DevAdminIssuer = "qsj-dev-admin";

    private readonly TokenOptions _o = options.Value;

    public SymmetricSecurityKey Key => KeyFrom(_o.SigningKey);

    public (string Token, DateTimeOffset Expires) Issue(string steamId, string persona)
    {
        var now = clock.GetUtcNow();
        var expires = now.AddMinutes(_o.Minutes);
        var token = new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = _o.Issuer,
            Audience = _o.Audience,
            IssuedAt = now.UtcDateTime,
            NotBefore = now.UtcDateTime,
            Expires = expires.UtcDateTime,
            Subject = new ClaimsIdentity([new Claim("sub", steamId), new Claim("name", persona)]),
            SigningCredentials = new SigningCredentials(Key, SecurityAlgorithms.HmacSha256),
        });
        return (token, expires);
    }

    public TokenValidationParameters Validation() => new()
    {
        ValidIssuer = _o.Issuer,
        ValidAudience = _o.Audience,
        IssuerSigningKey = Key,
        ValidAlgorithms = [SecurityAlgorithms.HmacSha256],
        ClockSkew = TimeSpan.FromSeconds(30),
        NameClaimType = "sub",
        RoleClaimType = "roles",
    };

    /// <summary>Local only: an admin token signed with the dev key, standing in for Entra's.</summary>
    public static string IssueDevAdmin(string devKey, string role, TimeProvider clock)
    {
        var now = clock.GetUtcNow();
        return new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = DevAdminIssuer,
            Audience = DevAdminIssuer,
            IssuedAt = now.UtcDateTime,
            NotBefore = now.UtcDateTime,
            Expires = now.AddHours(8).UtcDateTime,
            Claims = new Dictionary<string, object> { ["roles"] = new[] { role }, ["name"] = "dev admin", ["oid"] = "local" },
            SigningCredentials = new SigningCredentials(DevKeyFrom(devKey), SecurityAlgorithms.HmacSha256),
        });
    }

    /// <summary>The dev key is a passphrase from Compose's .env; its SHA-256 signs.</summary>
    public static SymmetricSecurityKey DevKeyFrom(string passphrase) =>
        new(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(passphrase)));

    public static SymmetricSecurityKey KeyFrom(string b64url)
    {
        var raw = b64url == "" ? [] : B64Url.Decode(b64url);
        if (raw.Length < 32)
        {
            throw new InvalidOperationException("A signing key must be at least 32 bytes (base64url).");
        }
        return new SymmetricSecurityKey(raw);
    }
}
