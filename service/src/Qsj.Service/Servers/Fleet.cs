using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Qsj.Service.Auth;
using Qsj.Service.Data;
using Qsj.Service.Game;

namespace Qsj.Service.Servers;

/// <summary>A refusal the caller can show: a code for programs and a short line for people.</summary>
public sealed class FleetException(string code, string line) : Exception(line)
{
    public string Code { get; } = code;
}

/// <summary>
/// What starting a match asks for. The queues (M26) and the admin's test server both come here.
/// <paramref name="FillTiers"/> (M26): each account's stand-in knight's tier, else <paramref name="FillTier"/>.
/// </summary>
/// <paramref name="Seats"/> and <paramref name="Knights"/> (M28): a matchmade 2v2's chairs as the
/// matchmaker made them - roles, a couch pair's two, knight seconds - in place of the accounts' order.
public sealed record StartRequest(IReadOnlyList<string> Accounts, string Mode = "casual", int Team = 1,
    string Origin = "test", int Wins = 0, long WorldSeed = 0, string FillTier = "knight",
    IReadOnlyDictionary<string, string>? FillTiers = null, Grand.GrandSpec? Grand = null,
    IReadOnlyList<Orders.Seat>? Seats = null, IReadOnlyList<Orders.KnightSeat>? Knights = null);

/// <summary>How a server's note was taken: an HTTP status and why.</summary>
public sealed record NoteResult(int Status, string Why);

/// <summary>
/// The game servers and their matches (M25): start a server for a match, hear it say it is ready and
/// then its result, stop it, and sweep up after the ones that died. The database is the record; the
/// provisioner is the truth about what is running; a sweep reconciles the two.
/// </summary>
public sealed class Fleet(QsjDb db, IServerProvisioner servers, SettingsStore settings, IOptions<ServerOptions> serverOptions,
    IOptions<GameOptions> game, IOptions<QsjOptions> qsj, TimeProvider clock, ILogger<Fleet> log, Ratings.RankedBoard? ranked = null)
{
    /// <summary>The service runs one replica, so one lock keeps two starts from both passing the cap.</summary>
    private static readonly SemaphoreSlim StartLock = new(1, 1);

    private readonly ServerOptions _o = serverOptions.Value;

    public async Task<Match> StartAsync(StartRequest req, string createdBy, CancellationToken ct)
    {
        if (!Orders.Modes.Contains(req.Mode))
        {
            throw new FleetException("mode", $"No mode {req.Mode}.");
        }
        if (!req.Accounts.All(Tickets.IsSteamId))
        {
            throw new FleetException("account", "Not a SteamID.");
        }
        var grand = req.Mode == "grand";
        IReadOnlyList<Orders.Seat> seats;
        if (grand)
        {
            // A Grand Tourney (M27): one to eight people, each an entrant; nobody has a chair until the
            // bracket gives them one. A 2v2's (M28) eight entrants are teams, so up to sixteen people.
            var most = req.Team == 2 ? 16 : 8;
            if (req.Grand is null || req.Accounts.Count < 1 || req.Accounts.Count > most || req.Accounts.Distinct().Count() != req.Accounts.Count)
            {
                throw new FleetException("seats", "A Grand Tourney is one to eight entrants, each person once.");
            }
            seats = [];
        }
        else
        {
            try
            {
                if (req.Seats is not null)
                {
                    // A matchmade 2v2 (M28): the matchmaker's own table.
                    Orders.CheckTeams(req.Seats, req.Knights ?? []);
                    if (req.Team != 2 || !req.Seats.All(s => Tickets.IsSteamId(s.Account)))
                    {
                        throw new ArgumentException("a seat table is a 2v2's, of SteamIDs");
                    }
                    seats = req.Seats;
                }
                else
                {
                    seats = Orders.SeatsFor(req.Accounts, req.Team);
                }
                seats = seats.Select(s => req.FillTiers is not null && req.FillTiers.TryGetValue(s.Account, out var t) ? s with { Tier = t } : s).ToList();
            }
            catch (ArgumentException e)
            {
                throw new FleetException("seats", e.Message);
            }
        }
        var lifetime = grand ? _o.TourneyLifetimeSec : 0;

        await StartLock.WaitAsync(ct);
        try
        {
            var caps = await settings.CapsAsync(ct);
            var live = await db.Matches.CountAsync(m => m.State == MatchState.Provisioning || m.State == MatchState.Ready, ct);
            if (live >= caps.MaxServers)
            {
                throw new FleetException("busy", "Servers busy.");
            }

            var now = clock.GetUtcNow();
            var id = MatchIds.New();
            if (!grand)
            {
                lifetime = caps.JoustLifetimeSec;
            }
            var match = new Match
            {
                Id = id,
                Mode = req.Mode,
                Origin = req.Origin,
                TeamSize = req.Team,
                Build = game.Value.Build,
                State = MatchState.Provisioning,
                CreatedBy = createdBy,
                CreatedAt = now,
                // Its lifetime runs from when it starts; give it the join window to get there.
                ExpiresAt = now.AddSeconds(lifetime + _o.JoinSec),
                ServerName = MatchIds.ServerName(id),
                Wins = req.Wins,
                TicketKey = JoinTickets.NewKey(),
                ReportKey = JoinTickets.NewKey(),
                Players = grand
                    // An entrant, in the draw's order: player i.
                    ? req.Accounts.Select((a, i) => new MatchPlayer { MatchId = id, SteamId = a, Side = 0, Target = i, Seat = "entrant" }).ToList()
                    // One row an account: a couch pair (M28) is its slot-0 chair, its seat "pair".
                    : seats.Where(s => s.Slot == 0).Select(s => new MatchPlayer
                    {
                        MatchId = id,
                        SteamId = s.Account,
                        Side = Orders.SideOf(s.Target),
                        Target = s.Target,
                        Seat = seats.Count(x => x.Account == s.Account) > 1 ? "pair" : Orders.SeatName(s.Target),
                    }).ToList(),
            };
            var orders = new Orders
            {
                Match = id,
                Mode = req.Mode,
                Team = req.Team,
                Seats = seats,
                Knights = req.Knights is { Count: > 0 } ? req.Knights : null,
                FillTier = req.FillTier,
                ReportUrl = $"{qsj.Value.PublicUrl.TrimEnd('/')}/v1/matches/{id}/result",
                ReadyUrl = $"{qsj.Value.PublicUrl.TrimEnd('/')}/v1/servers/{id}/ready",
                Port = _o.Port,
                JoinSec = _o.JoinSec,
                ReadySec = _o.ReadySec,
                ReturnSec = _o.ReturnSec,
                LifetimeSec = lifetime,
                // A tourney lingers for its ceremony and spoils (M27).
                LingerSec = grand ? _o.TourneyLingerSec : _o.LingerSec,
                RematchUrl = req.Origin == "casual" ? $"{qsj.Value.PublicUrl.TrimEnd('/')}/v1/servers/{id}/rematch" : null,
                Wins = req.Wins,
                WorldSeed = req.WorldSeed,
                Entrants = grand ? req.Accounts.Select((a, i) => new Orders.Entrant(a, i < req.Grand!.Names.Count ? req.Grand.Names[i] : "",
                    req.Grand.Tiers.GetValueOrDefault(a, "knight"),
                    req.Grand.Places?.GetValueOrDefault(a)?.Team, req.Grand.Places?.GetValueOrDefault(a)?.Seat,
                    req.Grand.Places?.GetValueOrDefault(a)?.Guest)).ToList() : null,
                Tourney = grand ? new Orders.GrandDraw(req.Grand!.Config, req.Grand.Seed) : null,
            };
            // The row first: a server never runs without its match on record, so a sweep can never
            // mistake a new server for an orphan.
            db.Matches.Add(match);
            await db.SaveChangesAsync(ct);
            try
            {
                await servers.CreateAsync(new ServerSpec(id, match.ServerName, orders.ToJson(), B64Url.Encode(match.TicketKey),
                    B64Url.Encode(match.ReportKey), match.ExpiresAt), ct);
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogError(e, "Could not start a server for {Match}", id);
                End(match, MatchState.Failed, "void", "server did not start");
                await db.SaveChangesAsync(CancellationToken.None);
                throw new FleetException("server", "Server failed to start.");
            }
            log.LogInformation("Match {Match} ({Mode} {Team}v{Team}) asked for a server", id, req.Mode, req.Team, req.Team);
            return match;
        }
        finally
        {
            StartLock.Release();
        }
    }

    /// <summary>A ticket for one person in a live match.</summary>
    public string TicketFor(Match match, string steamId, string persona)
    {
        if (match.TicketKey is null || !match.IsLive)
        {
            throw new FleetException("over", "Match over.");
        }
        return JoinTickets.Mint(match.TicketKey, match.Id, steamId, persona, match.Build, clock.GetUtcNow());
    }

    /// <summary>A fresh ticket for everyone in a live match, each under the name the service holds for them.</summary>
    public async Task<Dictionary<string, string>> TicketsAsync(Match match, CancellationToken ct)
    {
        var ids = match.Players.Select(p => p.SteamId).ToList();
        var names = await db.Players.AsNoTracking().Where(p => ids.Contains(p.SteamId)).ToDictionaryAsync(p => p.SteamId, p => p.Persona, ct);
        return ids.ToDictionary(id => id, id => TicketFor(match, id,
            names.TryGetValue(id, out var n) && n != "" ? n : Personas.Fallback(id)));
    }

    /// <summary>The server says it listens. Only now is its address handed out.</summary>
    public async Task<NoteResult> ReadyAsync(string matchId, byte[] body, string? signature, CancellationToken ct)
    {
        var match = await db.Matches.FirstOrDefaultAsync(m => m.Id == matchId, ct);
        if (match?.ReportKey is null || !ServerSignature.Check(match.ReportKey, body, signature))
        {
            log.LogWarning("A ready note for {Match} was refused: {Why}", matchId, match is null ? "no such match" : "bad signature");
            return new NoteResult(401, "refused");
        }
        if (match.State != MatchState.Provisioning)
        {
            return new NoteResult(200, "already " + match.State.ToString().ToLowerInvariant());
        }
        var info = await servers.GetAsync(match.ServerName!, ct);
        if (info?.Address is null)
        {
            // ACI gives the group its IP as it comes up; the server asks again.
            return new NoteResult(503, "no address yet");
        }
        match.State = MatchState.Ready;
        match.ReadyAt = clock.GetUtcNow();
        match.Address = info.Address;
        db.ServerNotes.Add(Note(matchId, "ready", body));
        await db.SaveChangesAsync(ct);
        log.LogInformation("Match {Match} is ready at {Address} after {Seconds:F0} s", matchId, info.Address,
            (match.ReadyAt.Value - match.CreatedAt).TotalSeconds);
        return new NoteResult(200, "ready");
    }

    /// <summary>The server's result (scripts/online/dedicated_host.gd _report_for). Taken once; a repeat is thanked.</summary>
    public async Task<NoteResult> ResultAsync(string matchId, byte[] body, string? signature, CancellationToken ct)
    {
        var match = await db.Matches.Include(m => m.Players).FirstOrDefaultAsync(m => m.Id == matchId, ct);
        if (match is null)
        {
            return new NoteResult(401, "refused");
        }
        if (!match.IsLive)
        {
            // Already taken (its keys are gone with it): the server's retry after a lost answer.
            return new NoteResult(200, "already taken");
        }
        if (match.ReportKey is null || !ServerSignature.Check(match.ReportKey, body, signature))
        {
            log.LogWarning("A result for {Match} was refused: bad signature", matchId);
            return new NoteResult(401, "refused");
        }
        JsonElement r;
        try
        {
            r = JsonDocument.Parse(body).RootElement;
        }
        catch (JsonException)
        {
            return new NoteResult(400, "not JSON");
        }
        if (Str(r, "match") != matchId)
        {
            return new NoteResult(400, "another match");
        }
        var reason = Str(r, "reason");
        match.Cause = Trim(Str(r, "cause"), 200);
        match.Winner = Str(r, "winner") is "A" or "B" ? Str(r, "winner") : "";
        if (r.TryGetProperty("score", out var score) && score.ValueKind == JsonValueKind.Array && score.GetArrayLength() == 2)
        {
            match.ScoreA = score[0].TryGetInt32(out var a) ? a : null;
            match.ScoreB = score[1].TryGetInt32(out var b) ? b : null;
        }
        match.Digest = Trim(Str(r, "digest"), 64);
        match.Seconds = r.TryGetProperty("seconds", out var s) && s.TryGetInt32(out var secs) ? secs : null;
        match.World = Trim(Str(r, "world"), 200);
        if (r.TryGetProperty("players", out var players) && players.ValueKind == JsonValueKind.Array)
        {
            foreach (var p in players.EnumerateArray())
            {
                var mp = match.Players.FirstOrDefault(x => x.SteamId == Str(p, "account"));
                if (mp is null)
                {
                    continue;
                }
                var outcome = Str(p, "outcome");
                mp.Outcome = outcome is "win" or "loss" or "left" or "no_show" or "void" or "placed" ? outcome : "void";
                // A Grand Tourney's placing (M27): 1 champion, 2 runner-up, then 3, 4, 8.
                mp.Placing = p.TryGetProperty("placing", out var pl) && pl.TryGetInt32(out var place) && place is >= 1 and <= 32 ? place : null;
                var knight = Str(p, "knight");
                mp.Knight = knight == "" ? null : Trim(knight, 16);
            }
        }
        End(match, reason == "void" ? MatchState.Void : MatchState.Concluded, reason is "complete" or "forfeit" or "void" ? reason : "void", match.Cause);
        db.ServerNotes.Add(Note(matchId, "result", body));
        // Ranked moves ratings in the same save as the result (M26): both or neither.
        if (ranked is not null)
        {
            await ranked.ApplyAsync(match, ct);
        }
        await db.SaveChangesAsync(ct);
        log.LogInformation("Match {Match} {Reason}: {A}-{B}, {Cause}", matchId, match.Reason, match.ScoreA, match.ScoreB, match.Cause);
        // The server is left to linger and quit by itself: a casual rematch (M26) lives in that window.
        // The janitor removes it once it has.
        return new NoteResult(200, "taken");
    }

    /// <summary>
    /// A casual server's two players both pressed REMATCH (M26): a new match on the same server, its
    /// next leg. Signed with the server's report key, which a casual match keeps until its server is
    /// gone. Asked twice for the same leg, it answers the same.
    /// </summary>
    public async Task<(NoteResult Note, string? Match, string? ReportUrl)> RematchAsync(string firstLeg, byte[] body, string? signature,
        CancellationToken ct)
    {
        var first = await db.Matches.Include(m => m.Players).FirstOrDefaultAsync(m => m.Id == firstLeg && m.Leg == 1, ct);
        if (first?.ReportKey is null || !ServerSignature.Check(first.ReportKey, body, signature))
        {
            log.LogWarning("A rematch for {Match} was refused: {Why}", firstLeg, first is null ? "no such match" : "bad signature or key gone");
            return (new NoteResult(401, "refused"), null, null);
        }
        if (first.Origin != "casual")
        {
            // Ranked never rematches (decided at planning), so ratings cannot be farmed; nor does a test server.
            return (new NoteResult(409, "no rematch for this match"), null, null);
        }
        int leg;
        try
        {
            leg = System.Text.Json.JsonDocument.Parse(body).RootElement.GetProperty("leg").GetInt32();
        }
        catch (Exception e) when (e is System.Text.Json.JsonException or KeyNotFoundException or InvalidOperationException or FormatException)
        {
            return (new NoteResult(400, "no leg"), null, null);
        }
        var id = MatchIds.Leg(firstLeg, leg);
        var url = $"{qsj.Value.PublicUrl.TrimEnd('/')}/v1/matches/{id}/result";
        if (await db.Matches.AnyAsync(m => m.Id == id, ct))
        {
            return (new NoteResult(200, "already"), id, url);
        }
        var previous = await db.Matches.AsNoTracking().FirstOrDefaultAsync(m => m.Id == MatchIds.Leg(firstLeg, leg - 1), ct);
        if (leg < 2 || leg > 99 || previous is null || previous.IsLive || clock.GetUtcNow() > first.ExpiresAt)
        {
            return (new NoteResult(409, "no rematch now"), null, null);
        }
        var now = clock.GetUtcNow();
        db.Matches.Add(new Match
        {
            Id = id,
            Mode = first.Mode,
            Origin = first.Origin,
            TeamSize = first.TeamSize,
            Build = first.Build,
            State = MatchState.Ready,
            CreatedBy = first.CreatedBy,
            CreatedAt = now,
            ReadyAt = now,
            ExpiresAt = first.ExpiresAt,
            ServerName = first.ServerName,
            Address = first.Address,
            Wins = first.Wins,
            Leg = leg,
            FirstLeg = firstLeg,
            ReportKey = first.ReportKey,
            Players = first.Players.Select(p => new MatchPlayer
            {
                MatchId = id, SteamId = p.SteamId, Side = p.Side, Target = p.Target, Seat = p.Seat,
            }).ToList(),
        });
        db.ServerNotes.Add(Note(firstLeg, "rematch", body));
        await db.SaveChangesAsync(ct);
        log.LogInformation("Match {Match} rides again as {Leg}", firstLeg, id);
        return (new NoteResult(200, "rematch"), id, url);
    }

    /// <summary>
    /// An admin stops a server, or the matchmaker drops one nobody accepted: its match is void, whatever
    /// was happening.
    /// </summary>
    public async Task<bool> StopAsync(string matchId, string by, CancellationToken ct, string? cause = null)
    {
        var match = await db.Matches.Include(m => m.Players).FirstOrDefaultAsync(m => m.Id == matchId, ct);
        if (match is null)
        {
            return false;
        }
        if (match.ServerName is not null)
        {
            await servers.DeleteAsync(match.ServerName, ct);
        }
        if (match.IsLive)
        {
            End(match, MatchState.Void, "void", cause ?? $"stopped by {by}");
        }
        // Its server is gone, and every leg's key with it.
        foreach (var leg in await db.Matches.Where(m => m.ServerName == match.ServerName && m.ReportKey != null).ToListAsync(ct))
        {
            leg.ReportKey = null;
        }
        await db.SaveChangesAsync(ct);
        return true;
    }

    /// <summary>
    /// The service's sweep, while it is up: matches whose servers died without a word are voided, and
    /// servers whose matches are over are removed. Returns what it did, for the log and the tests.
    /// </summary>
    public async Task<SweepResult> SweepAsync(CancellationToken ct)
    {
        var now = clock.GetUtcNow();
        var result = new SweepResult();
        var running = (await servers.ListAsync(ct)).ToDictionary(s => s.Name);

        var live = await db.Matches.Include(m => m.Players)
            .Where(m => m.State == MatchState.Provisioning || m.State == MatchState.Ready).ToListAsync(ct);
        foreach (var m in live)
        {
            // By name: a listed container group carries no instance view, so it cannot say it has finished.
            var info = m.ServerName is null ? null : await servers.GetAsync(m.ServerName, ct);
            // A server that never said it was ready in the join window (and a margin) never came up.
            var neverUp = m.State == MatchState.Provisioning && now - m.CreatedAt > TimeSpan.FromSeconds(_o.JoinSec + 300);
            var past = now > m.ExpiresAt.AddSeconds(_o.GraceSec);
            // Gone, or finished, with no result: its report had its chance (the server retries before it quits).
            var gone = (info is null || info.IsOver) && now - m.CreatedAt > TimeSpan.FromSeconds(120);
            if (neverUp)
            {
                End(m, MatchState.Failed, "void", "server never came up");
            }
            else if (past || gone)
            {
                End(m, MatchState.Void, "void", "server lost");
            }
            else
            {
                continue;
            }
            result.Voided.Add(m.Id);
            if (info is not null)
            {
                await servers.DeleteAsync(info.Name, ct);
                result.Removed.Add(info.Name);
                running.Remove(info.Name);
            }
        }
        await db.SaveChangesAsync(ct);

        // What is left running belongs to no live match: over, or orphaned.
        var liveNames = live.Where(m => m.IsLive).Select(m => m.ServerName).ToHashSet();
        foreach (var info in running.Values.Where(s => !liveNames.Contains(s.Name)))
        {
            // The last leg to end on it (M26: a casual server may ride rematches).
            var ended = await db.Matches.AsNoTracking().Where(m => m.ServerName == info.Name).MaxAsync(m => m.EndedAt, ct);
            var lingering = ended is { } at && now - at < TimeSpan.FromSeconds(_o.LingerSec + 60) && !info.IsOver;
            if (lingering)
            {
                continue;
            }
            await servers.DeleteAsync(info.Name, ct);
            result.Removed.Add(info.Name);
        }
        // A casual match keeps its report key while its server may ask for a rematch; once the server
        // is gone, the key opens nothing and goes.
        var stillRunning = (await servers.ListAsync(ct)).Select(s => s.Name).ToHashSet();
        foreach (var m in await db.Matches.Where(m => m.ReportKey != null && m.State != MatchState.Provisioning && m.State != MatchState.Ready)
            .ToListAsync(ct))
        {
            if (m.ServerName is null || !stillRunning.Contains(m.ServerName))
            {
                m.ReportKey = null;
            }
        }
        await db.SaveChangesAsync(ct);
        if (result.Voided.Count + result.Removed.Count > 0)
        {
            log.LogInformation("Sweep: voided {Voided}, removed {Removed}", string.Join(",", result.Voided), string.Join(",", result.Removed));
        }
        return result;
    }

    private void End(Match m, MatchState state, string reason, string? cause)
    {
        m.State = state;
        m.Reason = reason;
        m.Cause = cause;
        m.EndedAt = clock.GetUtcNow();
        // The keys open nothing once the match is over; they are not kept. The one exception (M26): a
        // concluded match from the casual queue keeps its report key while its server lingers, since
        // that server may ask for a rematch with it. The sweep drops it once the server is gone.
        m.TicketKey = null;
        if (!(state == MatchState.Concluded && m.Origin == "casual"))
        {
            m.ReportKey = null;
        }
        if (state is MatchState.Void or MatchState.Failed)
        {
            foreach (var p in m.Players.Where(p => p.Outcome == "pending"))
            {
                p.Outcome = "void";
            }
        }
    }

    private ServerNote Note(string matchId, string kind, byte[] body) => new()
    {
        MatchId = matchId,
        Kind = kind,
        ReceivedAt = clock.GetUtcNow(),
        Verified = true,
        Body = System.Text.Encoding.UTF8.GetString(body),
    };

    private static string Str(JsonElement e, string name) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString()! : "";

    private static string Trim(string s, int max) => s.Length > max ? s[..max] : s;
}

public sealed class SweepResult
{
    public List<string> Voided { get; } = [];
    public List<string> Removed { get; } = [];
}

/// <summary>
/// The janitor (a scheduled Container Apps Job on Azure, `--janitor`): removes servers that have
/// finished or outlived their lifetime, reading only what each server carries (its tags). It never
/// opens the database, so a sweep every quarter hour never wakes a paused SQL database. The service's
/// own sweep settles the records when it next runs.
/// </summary>
public static class Janitor
{
    public static async Task<List<string>> SweepAsync(IServerProvisioner servers, TimeProvider clock, int graceSec,
        ILogger log, CancellationToken ct)
    {
        var now = clock.GetUtcNow();
        var removed = new List<string>();
        var listedAll = await servers.ListAsync(ct);
        foreach (var listed in listedAll)
        {
            // A listed group carries no instance view; ask for it by name before calling it finished.
            var info = await servers.GetAsync(listed.Name, ct) ?? listed;
            var expired = info.ExpiresAt is { } at && now > at.AddSeconds(graceSec);
            if (info.IsOver || expired)
            {
                await servers.DeleteAsync(info.Name, ct);
                removed.Add(info.Name);
                log.LogInformation("Janitor removed {Name} ({Why})", info.Name, info.IsOver ? info.State : "expired");
            }
        }
        log.LogInformation("Janitor: {Count} server(s) looked at, {Removed} removed", listedAll.Count, removed.Count);
        return removed;
    }
}

/// <summary>Runs the service's sweep every few minutes while it is up.</summary>
public sealed class FleetSweeper(IServiceScopeFactory scopes, IOptions<ServerOptions> options, ILogger<FleetSweeper> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(Math.Max(10, options.Value.SweepSec)));
        while (await timer.WaitForNextTickAsync(stop))
        {
            try
            {
                using var scope = scopes.CreateScope();
                await scope.ServiceProvider.GetRequiredService<Fleet>().SweepAsync(stop);
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "Sweep failed; trying again next time");
            }
        }
    }
}
