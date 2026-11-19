using System.Text.Json;
using Microsoft.Extensions.Options;

namespace Qsj.Service.Auth;

/// <summary>Who a Steam ticket says the player is, once Steam has said so.</summary>
public sealed record SteamIdentity(bool Ok, string SteamId, string Persona, string Why)
{
    public static SteamIdentity Refused(string why) => new(false, "", "", why);
}

/// <summary>Turns a client's Steam Web API ticket into a verified SteamID and persona name.</summary>
public interface ISteamVerifier
{
    Task<SteamIdentity> VerifyAsync(string ticketHex, CancellationToken ct);
}

/// <summary>
/// Steam's Web API (M23 proved a ticket for app 480 verifies with an ordinary user key):
/// ISteamUserAuth/AuthenticateUserTicket names the account, ISteamUser/GetPlayerSummaries its name.
/// The key goes in the query string, as Steam asks, so this client never logs its URLs.
/// </summary>
public sealed class SteamWebApi(HttpClient http, IOptions<SteamOptions> options, ILogger<SteamWebApi> log) : ISteamVerifier
{
    private readonly SteamOptions _o = options.Value;

    public async Task<SteamIdentity> VerifyAsync(string ticketHex, CancellationToken ct)
    {
        if (!Tickets.LooksLikeHex(ticketHex))
        {
            return SteamIdentity.Refused("not a ticket");
        }
        if (_o.WebApiKey == "")
        {
            log.LogError("No Steam Web API key: every sign-in is refused");
            return SteamIdentity.Refused("no key");
        }
        var auth = await GetAsync("ISteamUserAuth/AuthenticateUserTicket/v1/",
            $"appid={_o.AppId}&ticket={ticketHex}&identity={Uri.EscapeDataString(_o.Identity)}", ct);
        if (auth is null)
        {
            return SteamIdentity.Refused("steam unreachable");
        }
        var (steamId, why) = Tickets.ReadAuthenticate(auth.Value);
        if (steamId == "")
        {
            return SteamIdentity.Refused(why);
        }
        var summary = await GetAsync("ISteamUser/GetPlayerSummaries/v2/", $"steamids={steamId}", ct);
        var persona = summary is null ? "" : Tickets.ReadPersona(summary.Value, steamId);
        return new SteamIdentity(true, steamId, persona, "");
    }

    private async Task<JsonElement?> GetAsync(string path, string query, CancellationToken ct)
    {
        var url = $"{_o.BaseUrl.TrimEnd('/')}/{path}?key={Uri.EscapeDataString(_o.WebApiKey)}&{query}";
        try
        {
            using var res = await http.GetAsync(url, ct);
            if (!res.IsSuccessStatusCode)
            {
                // Steam answers a bad key 403 and a bad ticket 200 with an error inside.
                log.LogWarning("Steam {Path} answered {Status}", path, (int)res.StatusCode);
                return null;
            }
            await using var s = await res.Content.ReadAsStreamAsync(ct);
            using var doc = await JsonDocument.ParseAsync(s, cancellationToken: ct);
            return doc.RootElement.Clone();
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or JsonException)
        {
            log.LogWarning("Steam {Path} failed: {Error}", path, e.GetType().Name);
            return null;
        }
    }
}

/// <summary>
/// Local only (Compose and tests): "fake:STEAMID:NAME" is believed. Refused to start anywhere but
/// local (see Program), so a deployed service can never take one.
/// </summary>
public sealed class FakeSteam : ISteamVerifier
{
    public Task<SteamIdentity> VerifyAsync(string ticketHex, CancellationToken ct)
    {
        var parts = ticketHex.Split(':', 3);
        if (parts.Length == 3 && parts[0] == "fake" && Tickets.IsSteamId(parts[1]))
        {
            return Task.FromResult(new SteamIdentity(true, parts[1], parts[2], ""));
        }
        return Task.FromResult(SteamIdentity.Refused("not a fake ticket"));
    }
}

/// <summary>Reading Steam's answers. Pure, so the tests can feed it what Steam sends.</summary>
public static class Tickets
{
    /// <summary>A Web API ticket is a few hundred bytes of hex. Anything else never reaches Steam.</summary>
    public static bool LooksLikeHex(string? s) =>
        s is { Length: >= 16 and <= 4096 } && s.Length % 2 == 0 && s.All(Uri.IsHexDigit);

    /// <summary>An individual account's SteamID64: 17 digits, universe 1, starting 7656119.</summary>
    public static bool IsSteamId(string? s) =>
        s is { Length: 17 } && s.All(char.IsAsciiDigit) && s.StartsWith("7656119", StringComparison.Ordinal);

    /// <summary>AuthenticateUserTicket's answer: (steamid, "") or ("", why).</summary>
    public static (string SteamId, string Why) ReadAuthenticate(JsonElement root)
    {
        if (!root.TryGetProperty("response", out var response))
        {
            return ("", "no response");
        }
        if (response.TryGetProperty("error", out var error))
        {
            var desc = error.TryGetProperty("errordesc", out var d) ? d.GetString() : "error";
            return ("", $"steam: {desc}");
        }
        if (!response.TryGetProperty("params", out var p))
        {
            return ("", "no params");
        }
        if (!p.TryGetProperty("result", out var result) || result.GetString() != "OK")
        {
            return ("", "steam: not OK");
        }
        if (p.TryGetProperty("publisherbanned", out var pb) && pb.ValueKind == JsonValueKind.True)
        {
            return ("", "steam: publisher banned");
        }
        var id = p.TryGetProperty("steamid", out var s) ? s.GetString() ?? "" : "";
        return IsSteamId(id) ? (id, "") : ("", "steam: no steamid");
    }

    /// <summary>GetPlayerSummaries' persona name for <paramref name="steamId"/>, or empty.</summary>
    public static string ReadPersona(JsonElement root, string steamId)
    {
        if (!root.TryGetProperty("response", out var r) || !r.TryGetProperty("players", out var players)
            || players.ValueKind != JsonValueKind.Array)
        {
            return "";
        }
        foreach (var pl in players.EnumerateArray())
        {
            if (pl.TryGetProperty("steamid", out var id) && id.GetString() == steamId
                && pl.TryGetProperty("personaname", out var name))
            {
                return Personas.Clean(name.GetString());
            }
        }
        return "";
    }
}

/// <summary>Persona names as the service stores and hands them on.</summary>
public static class Personas
{
    public const int MaxLength = 32;

    /// <summary>Steam allows 32 characters. Control and format characters (a right-to-left override, say) go.</summary>
    public static string Clean(string? name)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            return "";
        }
        var kept = new string(name.Where(c => !char.IsControl(c) && char.GetUnicodeCategory(c) != System.Globalization.UnicodeCategory.Format).ToArray()).Trim();
        return kept.Length > MaxLength ? kept[..MaxLength] : kept;
    }

    /// <summary>What a rider with no name yet is called: "Rider" and the last four digits.</summary>
    public static string Fallback(string steamId) => "Rider" + (steamId.Length >= 4 ? steamId[^4..] : steamId);
}
