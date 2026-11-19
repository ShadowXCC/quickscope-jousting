using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Qsj.Service.Auth;
using Qsj.Service.Data;
using Qsj.Service.Game;
using Qsj.Service.Servers;

namespace Qsj.Service;

/// <summary>
/// The service's HTTP surface (M25). Four audiences, each behind its own door:
/// <list type="bullet">
/// <item>anyone: health, status, Steam sign-in (rate-limited by address);</item>
/// <item>players, with the service's token: themselves and their matches;</item>
/// <item>game servers, signing each body with their match's report key: ready, result;</item>
/// <item>admins, with an Entra token holding the Admin role: everything under /v1/admin.</item>
/// </list>
/// JSON is snake_case, like the game's. A refusal is {error, message}: a code for programs and a short line for people.
/// </summary>
public static class Endpoints
{
    public const string PlayerPolicy = "player";
    public const string AdminPolicy = "admin";
    private const int MaxServerBody = 64 * 1024;

    public static void Map(WebApplication app)
    {
        app.MapGet("/healthz", () => Results.Text("ok"));

        app.MapGet("/v1/status", async (SettingsStore settings, IOptions<GameOptions> game, CancellationToken ct) =>
            Results.Ok(new { build = game.Value.Build, min_build = game.Value.MinBuild, queues = await settings.QueuesAsync(ct) }));

        app.MapPost("/v1/auth/steam", SignIn).RequireRateLimiting("auth");

        var me = app.MapGroup("/v1").RequireAuthorization(PlayerPolicy).RequireRateLimiting("player");
        me.MapGet("/me", Me);
        me.MapGet("/matches/{id}", MyMatch);

        app.MapPost("/v1/servers/{id}/ready", async (string id, HttpRequest req, Fleet fleet, CancellationToken ct) =>
            Note(await fleet.ReadyAsync(id, await ReadBody(req, ct), req.Headers[ServerSignature.Header], ct)));
        app.MapPost("/v1/matches/{id}/result", async (string id, HttpRequest req, Fleet fleet, CancellationToken ct) =>
            Note(await fleet.ResultAsync(id, await ReadBody(req, ct), req.Headers[ServerSignature.Header], ct)));

        app.MapGet("/admin/config.json", (IOptions<AdminOptions> admin, IOptions<QsjOptions> qsj) => Results.Ok(new
        {
            environment = qsj.Value.Environment,
            tenant_id = admin.Value.TenantId,
            client_id = admin.Value.ClientId,
            scope = admin.Value.AppIdUri == "" ? "" : admin.Value.AppIdUri + "/admin.api",
            dev_login = qsj.Value.IsLocal && admin.Value.DevKey != "",
        }));
        app.MapPost("/v1/admin/dev-token", DevToken).RequireRateLimiting("auth");

        AdminApi.Map(app.MapGroup("/v1/admin").RequireAuthorization(AdminPolicy));
    }

    public sealed record SteamSignIn(string? Ticket, string? Build);

    private static async Task<IResult> SignIn(SteamSignIn req, ISteamVerifier steam, QsjDb db, PlayerTokens tokens,
        IOptions<GameOptions> game, TimeProvider clock, ILoggerFactory logs, CancellationToken ct)
    {
        var log = logs.CreateLogger("Qsj.SignIn");
        if (!Builds.AtLeast(req.Build, game.Value.MinBuild))
        {
            return Err(426, "update", "Update the game.");
        }
        var who = await steam.VerifyAsync(req.Ticket ?? "", ct);
        if (!who.Ok)
        {
            log.LogInformation("A Steam sign-in was refused: {Why}", who.Why);
            return Err(401, "steam", "Steam sign-in failed.");
        }
        if (await db.Bans.AnyAsync(b => b.SteamId == who.SteamId && b.LiftedAt == null, ct))
        {
            log.LogInformation("A banned account tried to sign in: {SteamId}", who.SteamId);
            return Err(403, "banned", "Banned.");
        }
        var now = clock.GetUtcNow();
        var player = await db.Players.FirstOrDefaultAsync(p => p.SteamId == who.SteamId, ct);
        if (player is null)
        {
            player = new Player { SteamId = who.SteamId, FirstSeen = now };
            db.Players.Add(player);
        }
        if (who.Persona != "")
        {
            player.Persona = who.Persona;
        }
        else if (player.Persona == "")
        {
            player.Persona = Personas.Fallback(who.SteamId);
        }
        player.LastSeen = now;
        player.LastBuild = req.Build!;
        await db.SaveChangesAsync(ct);
        var (token, expires) = tokens.Issue(player.SteamId, player.Persona);
        log.LogInformation("{SteamId} signed in on {Build}", player.SteamId, req.Build);
        return Results.Ok(new { token, expires_at = expires, steam_id = player.SteamId, persona = player.Persona });
    }

    private static async Task<IResult> Me(ClaimsPrincipal user, QsjDb db, CancellationToken ct)
    {
        var id = user.FindFirstValue("sub")!;
        var player = await db.Players.AsNoTracking().FirstOrDefaultAsync(p => p.SteamId == id, ct);
        if (player is null)
        {
            return Err(404, "player", "Sign in again.");
        }
        var matches = await db.MatchPlayers.AsNoTracking().Where(p => p.SteamId == id)
            .Join(db.Matches, p => p.MatchId, m => m.Id, (p, m) => new { p, m })
            .OrderByDescending(x => x.m.CreatedAt).Take(10)
            .Select(x => new
            {
                match = x.m.Id, mode = x.m.Mode, state = x.m.State.ToString().ToLower(), side = x.p.Side == 0 ? "A" : "B",
                outcome = x.p.Outcome, score_a = x.m.ScoreA, score_b = x.m.ScoreB, created_at = x.m.CreatedAt, ended_at = x.m.EndedAt,
            }).ToListAsync(ct);
        return Results.Ok(new { steam_id = player.SteamId, persona = player.Persona, first_seen = player.FirstSeen, matches });
    }

    /// <summary>A player's own match: its state, and once it is ready, where to go and a fresh ticket to get in.</summary>
    private static async Task<IResult> MyMatch(string id, ClaimsPrincipal user, QsjDb db, Fleet fleet, CancellationToken ct)
    {
        var me = user.FindFirstValue("sub")!;
        var match = await db.Matches.AsNoTracking().Include(m => m.Players).FirstOrDefaultAsync(m => m.Id == id, ct);
        if (match is null || match.Players.All(p => p.SteamId != me))
        {
            return Err(404, "match", "No such match.");
        }
        if (await db.Bans.AnyAsync(b => b.SteamId == me && b.LiftedAt == null, ct))
        {
            return Err(403, "banned", "Banned.");
        }
        var ready = match.State == MatchState.Ready;
        return Results.Ok(new
        {
            match = match.Id, state = match.State.ToString().ToLower(), mode = match.Mode, build = match.Build,
            address = ready ? match.Address : null,
            ticket = ready ? fleet.TicketFor(match, me, user.FindFirstValue("name") ?? Personas.Fallback(me)) : null,
            reason = match.Reason, cause = match.Cause,
        });
    }

    private static IResult DevToken(DevTokenRequest req, IOptions<AdminOptions> admin, IOptions<QsjOptions> qsj, TimeProvider clock)
    {
        var key = admin.Value.DevKey;
        if (!qsj.Value.IsLocal || key == "")
        {
            return Results.NotFound();
        }
        if (!CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(req.Key ?? ""), Encoding.UTF8.GetBytes(key)))
        {
            return Err(401, "key", "Wrong key.");
        }
        return Results.Ok(new { token = PlayerTokens.IssueDevAdmin(key, admin.Value.Role, clock) });
    }

    public sealed record DevTokenRequest(string? Key);

    private static IResult Note(NoteResult r) => Results.Json(new { ok = r.Status == 200, why = r.Why }, statusCode: r.Status);

    private static async Task<byte[]> ReadBody(HttpRequest req, CancellationToken ct)
    {
        using var ms = new MemoryStream();
        var buffer = new byte[8192];
        int read;
        while ((read = await req.Body.ReadAsync(buffer, ct)) > 0)
        {
            ms.Write(buffer, 0, read);
            if (ms.Length > MaxServerBody)
            {
                throw new BadHttpRequestException("too long", 413);
            }
        }
        return ms.ToArray();
    }

    public static IResult Err(int status, string code, string line) =>
        Results.Json(new { error = code, message = line }, statusCode: status);

    /// <summary>Who an admin is, for the audit: their name, else their sign-in, else their object id.</summary>
    public static string AdminName(ClaimsPrincipal user) =>
        user.FindFirstValue("name") ?? user.FindFirstValue("preferred_username") ?? user.FindFirstValue("oid") ?? "admin";
}
