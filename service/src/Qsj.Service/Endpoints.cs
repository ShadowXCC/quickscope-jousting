using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Qsj.Service.Auth;
using Qsj.Service.Data;
using Qsj.Service.Game;
using Qsj.Service.Queue;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

namespace Qsj.Service;

/// <summary>
/// The service's HTTP surface (M25). Four audiences, each behind its own door:
/// <list type="bullet">
/// <item>anyone: health, status, Steam sign-in (rate-limited by address);</item>
/// <item>players, with the service's token: themselves and their matches, the queue's WebSocket, the
/// ranked ladder and their history (M26);</item>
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
        me.MapGet("/ranked/me", (ClaimsPrincipal user, RankedBoard board, CancellationToken ct) => Mine(user, board, ct));
        // ?ladder=2v2 for the 2v2 ladder's (M28).
        me.MapGet("/ranked/top", async (string? ladder, ClaimsPrincipal user, RankedBoard board, CancellationToken ct) =>
            Results.Ok(await board.TopAsync(user.FindFirstValue("sub")!, ct, ladder == "2v2" ? Rating.Ranked2v2 : Rating.Ranked1v1)));
        me.MapGet("/history", async (string? mode, int? team, ClaimsPrincipal user, RankedBoard board, CancellationToken ct) =>
            Results.Ok(await board.HistoryAsync(user.FindFirstValue("sub")!, mode is "casual" or "ranked" ? mode : null, 20, ct,
                team is 1 or 2 ? team : null)));
        // The queue (M26): a WebSocket for as long as a player is in the online menus or queued.
        app.Map("/v1/queue", QueueSocket.Handle).RequireAuthorization(PlayerPolicy).RequireRateLimiting("player");

        app.MapPost("/v1/servers/{id}/ready", async (string id, HttpRequest req, Fleet fleet, Matchmaker queue, CancellationToken ct) =>
        {
            var r = await fleet.ReadyAsync(id, await ReadBody(req, ct), req.Headers[ServerSignature.Header], ct);
            if (r.Status == 200)
            {
                queue.Nudge(id);
            }
            return Note(r);
        });
        app.MapPost("/v1/servers/{id}/rematch", async (string id, HttpRequest req, Fleet fleet, CancellationToken ct) =>
        {
            var (note, match, url) = await fleet.RematchAsync(id, await ReadBody(req, ct), req.Headers[ServerSignature.Header], ct);
            return Results.Json(new { ok = note.Status == 200, why = note.Why, match, report_url = url }, statusCode: note.Status);
        });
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
        var ban = await db.Bans.Where(b => b.SteamId == who.SteamId && b.LiftedAt == null).Select(b => b.Reason).FirstOrDefaultAsync(ct);
        if (ban is not null)
        {
            log.LogInformation("A banned account tried to sign in: {SteamId}", who.SteamId);
            // The reason with it (M26: the queue page says "Banned." and why).
            return Err(403, "banned", Matchmaker.Banned(ban));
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
    private static async Task<IResult> MyMatch(string id, ClaimsPrincipal user, QsjDb db, Fleet fleet, RankedBoard board, CancellationToken ct)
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
        var mine = match.Players.First(p => p.SteamId == me);
        // How a ranked match moved my rating (M26), once its result is in: "Knight II ▲", "Promoted: Knight I".
        var change = RankedBoard.ChangeOf(mine);
        int? place = null;
        if (change is { After.Tier: "champion" })
        {
            place = (await board.BoardAsync(ct, Rating.LadderOf(match.TeamSize))).FirstOrDefault(b => b.SteamId == me)?.Place;
        }
        // A ranked 2v2's stayer whose partner left (settled at Start M28): no rating line, but this one.
        var spared = match.Origin == "ranked" && match.State == MatchState.Concluded && change is null
            && RankedBoard.Spared(mine, match.Players.Where(p => p.Side == mine.Side).ToList());
        return Results.Ok(new
        {
            match = match.Id, state = match.State.ToString().ToLower(), mode = match.Mode, build = match.Build,
            address = ready ? match.Address : null,
            ticket = ready && match.TicketKey is not null ? fleet.TicketFor(match, me, user.FindFirstValue("name") ?? Personas.Fallback(me)) : null,
            reason = match.Reason, cause = match.Cause,
            outcome = mine.Outcome,
            team = match.TeamSize,
            spared,
            rating = change is null ? null : RankedBoard.ChangeJson(change, place),
        });
    }

    private static async Task<IResult> Mine(ClaimsPrincipal user, RankedBoard board, CancellationToken ct) =>
        Results.Ok(await board.MeAsync(user.FindFirstValue("sub")!, ct));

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
