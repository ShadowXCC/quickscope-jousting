using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Qsj.Service.Game;

/// <summary>
/// Join tickets for a dedicated server (M24's format): a JWT, HS256, signed with the key made for
/// one match. The game server checks them (scripts/online/join_ticket.gd) and tools/mint_ticket.py
/// mints them for the checks. This is the third implementation, written from the format rather
/// than with a JWT library, so that the three agreeing is a check on all of them.
/// </summary>
public static class JoinTickets
{
    /// <summary>The service gives a ticket two minutes (the server refuses more than five).</summary>
    public const int TtlSec = 120;

    public const string Issuer = "qsj";

    /// <summary>A fresh random key for one match: 32 bytes.</summary>
    public static byte[] NewKey() => RandomNumberGenerator.GetBytes(32);

    public static string Mint(byte[] key, string matchId, string account, string name, string build,
        DateTimeOffset now, int ttlSec = TtlSec)
    {
        var iat = now.ToUnixTimeSeconds();
        var claims = new Dictionary<string, object>
        {
            ["iss"] = Issuer,
            ["mid"] = matchId,
            ["sub"] = account,
            ["name"] = name,
            ["iat"] = iat,
            ["exp"] = iat + ttlSec,
            ["jti"] = Convert.ToHexStringLower(RandomNumberGenerator.GetBytes(8)),
            ["bld"] = build,
        };
        return Sign(key, claims);
    }

    /// <summary>Signs any claims, for tests that need a ticket the service would never write.</summary>
    public static string Sign(byte[] key, IReadOnlyDictionary<string, object> claims, string alg = "HS256")
    {
        var head = B64Url.Encode(JsonSerializer.SerializeToUtf8Bytes(new Dictionary<string, string> { ["alg"] = alg, ["typ"] = "JWT" }));
        var body = B64Url.Encode(JsonSerializer.SerializeToUtf8Bytes(claims));
        var signing = $"{head}.{body}";
        var sig = alg == "HS256" ? HMACSHA256.HashData(key, Encoding.ASCII.GetBytes(signing)) : [];
        return $"{signing}.{B64Url.Encode(sig)}";
    }

    /// <summary>The claims of a ticket, without checking anything. For tests and the admin page.</summary>
    public static Dictionary<string, JsonElement> Peek(string ticket)
    {
        var parts = ticket.Split('.');
        return JsonSerializer.Deserialize<Dictionary<string, JsonElement>>(B64Url.Decode(parts[1]))!;
    }
}

/// <summary>
/// The signature a game server puts on what it POSTs (its ready note and its report):
/// <c>X-QSJ-Signature: sha256=&lt;hex&gt;</c>, an HMAC-SHA256 of the exact body under the match's report key.
/// </summary>
public static class ServerSignature
{
    public const string Header = "X-QSJ-Signature";
    public const string MatchHeader = "X-QSJ-Match";

    public static string For(byte[] key, ReadOnlySpan<byte> body) =>
        "sha256=" + Convert.ToHexStringLower(HMACSHA256.HashData(key, body));

    /// <summary>Whether <paramref name="given"/> is the body's signature, in constant time.</summary>
    public static bool Check(byte[] key, ReadOnlySpan<byte> body, string? given)
    {
        if (string.IsNullOrEmpty(given))
        {
            return false;
        }
        var want = Encoding.ASCII.GetBytes(For(key, body));
        var got = Encoding.ASCII.GetBytes(given);
        return CryptographicOperations.FixedTimeEquals(want, got);
    }
}

/// <summary>base64url without padding, as JWTs and the game's keys use.</summary>
public static class B64Url
{
    public static string Encode(ReadOnlySpan<byte> raw) =>
        Convert.ToBase64String(raw).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    public static byte[] Decode(string text)
    {
        var s = text.Replace('-', '+').Replace('_', '/');
        s += new string('=', (4 - s.Length % 4) % 4);
        return Convert.FromBase64String(s);
    }
}
