using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Qsj.Service.Auth;
using Qsj.Service.Data;
using Qsj.Service.Queue;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

namespace Qsj.Service;

/// <summary>
/// /v1/admin (M25): what tools/qsj_admin.sh and the admin page call. Every route needs the Admin
/// role; every write is recorded with who made it.
/// </summary>
public static class AdminApi
{
    public static void Map(RouteGroupBuilder g)
    {
        g.MapGet("/whoami", (ClaimsPrincipal user) => Results.Ok(new
        {
            name = Endpoints.AdminName(user),
            roles = user.FindAll("roles").Select(c => c.Value),
        }));

        // ── Game servers ──
        g.MapGet("/servers", Servers);
        g.MapPost("/servers", StartTest);
        g.MapGet("/servers/{id}/tickets", async (string id, QsjDb db, Fleet fleet, CancellationToken ct) =>
        {
            var match = await db.Matches.AsNoTracking().Include(m => m.Players).FirstOrDefaultAsync(m => m.Id == id, ct);
            if (match is null || !match.IsLive)
            {
                return Endpoints.Err(404, "match", "No live match.");
            }
            return Results.Ok(new { match = id, address = match.Address, tickets = await fleet.TicketsAsync(match, ct) });
        });
        g.MapDelete("/servers/{id}", async (string id, ClaimsPrincipal user, Fleet fleet, QsjDb db, TimeProvider clock, CancellationToken ct) =>
        {
            var who = Endpoints.AdminName(user);
            if (!await fleet.StopAsync(id, who, ct))
            {
                return Endpoints.Err(404, "match", "No such match.");
            }
            await Audit(db, clock, who, "server.stop", id, "", ct);
            return Results.Ok(new { stopped = id });
        });
        g.MapPost("/sweep", async (Fleet fleet, CancellationToken ct) =>
        {
            var r = await fleet.SweepAsync(ct);
            return Results.Ok(new { voided = r.Voided, removed = r.Removed });
        });

        // ── Caps ──
        g.MapGet("/caps", async (SettingsStore s, CancellationToken ct) => Results.Ok(await s.CapsAsync(ct)));
        g.MapPut("/caps", async (Caps caps, ClaimsPrincipal user, SettingsStore s, QsjDb db, TimeProvider clock, CancellationToken ct) =>
        {
            var who = Endpoints.AdminName(user);
            try
            {
                await s.SetCapsAsync(caps, who, ct);
            }
            catch (ArgumentException e)
            {
                return Endpoints.Err(400, "caps", e.Message);
            }
            await Audit(db, clock, who, "caps.set", "caps", $"max {caps.MaxServers}, life {caps.JoustLifetimeSec} s", ct);
            return Results.Ok(caps);
        });

        // ── Queues ──
        g.MapGet("/queues", async (SettingsStore s, CancellationToken ct) => Results.Ok(await s.QueuesAsync(ct)));
        // Who is waiting and who is mid-prompt, now (M26).
        g.MapGet("/waiting", (Matchmaker queue) => Results.Ok(queue.Snapshot()));
        // The Grand Tourney's lobbies, now (M27).
        g.MapGet("/lobbies", (Grand.GrandLobbies lobbies) => Results.Ok(new { lobbies = lobbies.Snapshot() }));
        g.MapPut("/queues/{name}", async (string name, QueueSwitch q, ClaimsPrincipal user, SettingsStore s, QsjDb db, TimeProvider clock,
            CancellationToken ct) =>
        {
            var who = Endpoints.AdminName(user);
            try
            {
                await s.SetQueueAsync(name, q with { Message = q.Message.Trim() }, who, ct);
            }
            catch (ArgumentException e)
            {
                return Endpoints.Err(400, "queue", e.Message);
            }
            await Audit(db, clock, who, q.Open ? "queue.open" : "queue.close", name, q.Message, ct);
            return Results.Ok(await s.QueuesAsync(ct));
        });

        // ── Bans ──
        g.MapGet("/bans", async (QsjDb db, CancellationToken ct) => Results.Ok(await db.Bans.AsNoTracking()
            .OrderByDescending(b => b.At).Take(200)
            .Select(b => new { b.Id, steam_id = b.SteamId, b.Reason, by = b.By, at = b.At, lifted_at = b.LiftedAt, lifted_by = b.LiftedBy })
            .ToListAsync(ct)));
        g.MapPost("/bans", async (BanRequest req, ClaimsPrincipal user, QsjDb db, TimeProvider clock, Matchmaker queue, CancellationToken ct) =>
        {
            if (!Tickets.IsSteamId(req.SteamId))
            {
                return Endpoints.Err(400, "account", "Not a SteamID.");
            }
            var reason = (req.Reason ?? "").Trim();
            if (reason.Length is 0 or > 200)
            {
                return Endpoints.Err(400, "reason", "Give a reason (200 characters at most).");
            }
            if (await db.Bans.AnyAsync(b => b.SteamId == req.SteamId && b.LiftedAt == null, ct))
            {
                return Endpoints.Err(409, "banned", "Already banned.");
            }
            var who = Endpoints.AdminName(user);
            db.Bans.Add(new Ban { SteamId = req.SteamId!, Reason = reason, By = who, At = clock.GetUtcNow() });
            await db.SaveChangesAsync(ct);
            // Out of the queue at once (M26), and off the top 100 within its minute's cache.
            queue.Kick(req.SteamId!, reason);
            await Audit(db, clock, who, "ban", req.SteamId!, reason, ct);
            return Results.Ok(new { banned = req.SteamId });
        });
        g.MapDelete("/bans/{steamId}", async (string steamId, ClaimsPrincipal user, QsjDb db, TimeProvider clock, CancellationToken ct) =>
        {
            var active = await db.Bans.Where(b => b.SteamId == steamId && b.LiftedAt == null).ToListAsync(ct);
            if (active.Count == 0)
            {
                return Endpoints.Err(404, "ban", "Not banned.");
            }
            var who = Endpoints.AdminName(user);
            foreach (var b in active)
            {
                b.LiftedAt = clock.GetUtcNow();
                b.LiftedBy = who;
            }
            await db.SaveChangesAsync(ct);
            await Audit(db, clock, who, "unban", steamId, "", ct);
            return Results.Ok(new { unbanned = steamId });
        });

        // ── Players and matches ──
        g.MapGet("/players", async (string? q, QsjDb db, CancellationToken ct) =>
        {
            q = (q ?? "").Trim();
            var found = db.Players.AsNoTracking();
            if (q != "")
            {
                found = found.Where(p => p.SteamId.StartsWith(q) || p.Persona.Contains(q));
            }
            return Results.Ok(await found.OrderByDescending(p => p.LastSeen).Take(50)
                .Select(p => new
                {
                    steam_id = p.SteamId, p.Persona, first_seen = p.FirstSeen, last_seen = p.LastSeen, last_build = p.LastBuild,
                    banned = db.Bans.Any(b => b.SteamId == p.SteamId && b.LiftedAt == null),
                }).ToListAsync(ct));
        });
        g.MapGet("/players/{steamId}", async (string steamId, QsjDb db, TimeProvider clock, CancellationToken ct) =>
        {
            var ratings = await db.Ratings.AsNoTracking().Where(r => r.SteamId == steamId).ToListAsync(ct);
            var rating = ratings.FirstOrDefault(r => r.Ladder == Rating.Ranked1v1);
            var rating2 = ratings.FirstOrDefault(r => r.Ladder == Rating.Ranked2v2);
            var p = await db.Players.AsNoTracking().FirstOrDefaultAsync(x => x.SteamId == steamId, ct);
            var bans = await db.Bans.AsNoTracking().Where(b => b.SteamId == steamId).OrderByDescending(b => b.At)
                .Select(b => new { b.Reason, by = b.By, at = b.At, lifted_at = b.LiftedAt, lifted_by = b.LiftedBy }).ToListAsync(ct);
            var matches = await db.MatchPlayers.AsNoTracking().Where(x => x.SteamId == steamId)
                .Join(db.Matches, x => x.MatchId, m => m.Id, (x, m) => new { x, m })
                .OrderByDescending(j => j.m.CreatedAt).Take(50)
                .Select(j => new
                {
                    match = j.m.Id, mode = j.m.Mode, origin = j.m.Origin, team = j.m.TeamSize, state = j.m.State.ToString().ToLower(),
                    side = j.x.Side == 0 ? "A" : "B", seat = j.x.Seat, outcome = j.x.Outcome, knight = j.x.Knight,
                    mu_before = j.x.MuBefore, mu_after = j.x.MuAfter,
                    score_a = j.m.ScoreA, score_b = j.m.ScoreB, created_at = j.m.CreatedAt, ended_at = j.m.EndedAt,
                }).ToListAsync(ct);
            if (p is null && matches.Count == 0)
            {
                return Endpoints.Err(404, "player", "No such player.");
            }
            return Results.Ok(new
            {
                steam_id = steamId, persona = p?.Persona ?? "", first_seen = p?.FirstSeen, last_seen = p?.LastSeen,
                last_build = p?.LastBuild, bans, matches,
                // The number the game never shows (M26), for an admin looking into a complaint.
                ranked = Rung(rating, clock.GetUtcNow()),
                // The 2v2 ladder's (M28).
                ranked_2v2 = Rung(rating2, clock.GetUtcNow()),
            });
        });
        g.MapGet("/matches", async (int? limit, QsjDb db, CancellationToken ct) => Results.Ok(await db.Matches.AsNoTracking()
            .OrderByDescending(m => m.CreatedAt).Take(Math.Clamp(limit ?? 50, 1, 200))
            .Select(m => Summary(m)).ToListAsync(ct)));
        g.MapGet("/matches/{id}", async (string id, QsjDb db, CancellationToken ct) =>
        {
            var m = await db.Matches.AsNoTracking().Include(x => x.Players).FirstOrDefaultAsync(x => x.Id == id, ct);
            if (m is null)
            {
                return Endpoints.Err(404, "match", "No such match.");
            }
            var ids = m.Players.Select(p => p.SteamId).ToList();
            var names = await db.Players.AsNoTracking().Where(p => ids.Contains(p.SteamId)).ToDictionaryAsync(p => p.SteamId, p => p.Persona, ct);
            var notes = await db.ServerNotes.AsNoTracking().Where(n => n.MatchId == id).OrderBy(n => n.ReceivedAt)
                .Select(n => new { n.Kind, received_at = n.ReceivedAt, body = n.Body }).ToListAsync(ct);
            return Results.Ok(new
            {
                summary = Summary(m),
                players = m.Players.OrderBy(p => p.Target).Select(p => new
                {
                    steam_id = p.SteamId, persona = names.GetValueOrDefault(p.SteamId, ""), side = p.Side == 0 ? "A" : "B",
                    seat = p.Seat, outcome = p.Outcome, knight = p.Knight, placing = p.Placing,
                    mu_before = p.MuBefore, sigma_before = p.SigmaBefore, mu_after = p.MuAfter, sigma_after = p.SigmaAfter,
                }),
                notes,
            });
        });
        g.MapGet("/audit", async (QsjDb db, CancellationToken ct) => Results.Ok(await db.AdminActions.AsNoTracking()
            .OrderByDescending(a => a.At).Take(100)
            .Select(a => new { at = a.At, admin = a.Admin, action = a.Action, target = a.Target, detail = a.Detail }).ToListAsync(ct)));
    }

    public sealed record BanRequest(string? SteamId, string? Reason);

    /// <summary>A test server. For a Grand Tourney (M27): <paramref name="Grade"/>, <paramref name="Seed"/> and the people's <paramref name="Names"/>.</summary>
    public sealed record TestServerRequest(List<string>? Accounts, string? Mode, int? Team, int? Wins, long? WorldSeed,
        string? Grade = null, int? Seed = null, List<string>? Names = null);

    private static async Task<IResult> StartTest(TestServerRequest req, ClaimsPrincipal user, Fleet fleet, QsjDb db, TimeProvider clock,
        CancellationToken ct)
    {
        var who = Endpoints.AdminName(user);
        Match match;
        try
        {
            var accounts = req.Accounts ?? [];
            // A Grand Tourney on a test server (M27): the public rules at the grade asked for, so an admin
            // or a check can ride one with the queues closed.
            var grand = req.Mode == "grand"
                ? new Grand.GrandSpec("test", accounts,
                    accounts.Select((a, i) => req.Names is { } n && i < n.Count ? n[i] : Auth.Personas.Fallback(a)).ToList(),
                    accounts.ToDictionary(a => a, _ => "knight"),
                    Grand.GrandRules.Public(req.Grade ?? "county").ToConfig(accounts.Count),
                    Math.Clamp(req.Seed ?? System.Security.Cryptography.RandomNumberGenerator.GetInt32(1 << 24), 0, (1 << 24) - 1))
                : null;
            match = await fleet.StartAsync(new StartRequest(accounts, req.Mode ?? "casual", req.Team ?? 1, "test",
                Math.Clamp(req.Wins ?? 0, 0, 9), req.WorldSeed ?? 0, Grand: grand), who, ct);
        }
        catch (FleetException e)
        {
            return Endpoints.Err(e.Code == "busy" ? 503 : 400, e.Code, e.Message);
        }
        await Audit(db, clock, who, "server.test", match.Id, string.Join(",", req.Accounts ?? []), ct);
        return Results.Ok(new
        {
            match = match.Id, state = match.State.ToString().ToLower(), server = match.ServerName, expires_at = match.ExpiresAt,
            tickets = await fleet.TicketsAsync(match, ct),
        });
    }

    private static async Task<IResult> Servers(QsjDb db, IServerProvisioner servers, CancellationToken ct)
    {
        var running = await servers.ListAsync(ct);
        var since = DateTimeOffset.UtcNow.AddHours(-24);
        var matches = await db.Matches.AsNoTracking()
            .Where(m => m.State == MatchState.Provisioning || m.State == MatchState.Ready || m.CreatedAt > since)
            .OrderByDescending(m => m.CreatedAt).Take(100).ToListAsync(ct);
        var known = matches.Select(m => m.ServerName).ToHashSet();
        return Results.Ok(new
        {
            provisioner = servers.Kind,
            matches = matches.Select(m => new
            {
                summary = Summary(m),
                server = running.FirstOrDefault(s => s.Name == m.ServerName) is { } s
                    ? new { s.Name, s.State, s.Address, expires_at = s.ExpiresAt } : null,
            }),
            // Running with no match on record: what a sweep removes.
            orphans = running.Where(s => !known.Contains(s.Name)).Select(s => new { s.Name, match = s.MatchId, s.State, s.Address, expires_at = s.ExpiresAt }),
        });
    }

    private static object? Rung(Rating? rating, DateTimeOffset now) => rating is null ? null : new
    {
        standing = Ladder.Place(Ladder.Idle(rating.Skill, rating.LastPlayed, now), rating.Games).Label,
        mu = Math.Round(rating.Mu, 3), sigma = Math.Round(rating.Sigma, 3), games = rating.Games, wins = rating.Wins,
        losses = rating.Losses, last_played = rating.LastPlayed,
    };

    private static object Summary(Match m) => new
    {
        match = m.Id, mode = m.Mode, origin = m.Origin, team = m.TeamSize, build = m.Build, state = m.State.ToString().ToLower(),
        created_by = m.CreatedBy, created_at = m.CreatedAt, ready_at = m.ReadyAt, ended_at = m.EndedAt, expires_at = m.ExpiresAt,
        server = m.ServerName, address = m.Address, reason = m.Reason, cause = m.Cause, winner = m.Winner, leg = m.Leg, wins = m.Wins,
        score_a = m.ScoreA, score_b = m.ScoreB, seconds = m.Seconds, world = m.World, digest = m.Digest,
    };

    private static async Task Audit(QsjDb db, TimeProvider clock, string admin, string action, string target, string detail,
        CancellationToken ct)
    {
        db.AdminActions.Add(new AdminAction
        {
            At = clock.GetUtcNow(),
            Admin = admin.Length > 100 ? admin[..100] : admin,
            Action = action,
            Target = target.Length > 64 ? target[..64] : target,
            Detail = detail.Length > 400 ? detail[..400] : detail,
        });
        await db.SaveChangesAsync(ct);
    }
}
