using Microsoft.Extensions.Options;
using Qsj.Service.Game;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

namespace Qsj.Service.Queue;

/// <summary>One connected player's way to be told things: a WebSocket, or a test's recorder.</summary>
public interface IQueueClient
{
    /// <summary>Queue a message to be sent. Never blocks.</summary>
    void Send(object message);

    /// <summary>Say why, then end the connection.</summary>
    void Close(string why, string line);
}

/// <summary>What the queue needs to know of a player when they connect: read once, from the database.</summary>
public sealed record QueueProfile(string Persona, Skill Skill, int Games, Standing Standing, string FillTier, string? BanReason)
{
    /// <summary>The 2v2 ladder (M28), its own rating, placements and tier.</summary>
    public Skill Skill2 { get; init; } = OpenSkill.Fresh;

    public int Games2 { get; init; }
    public Standing Standing2 { get; init; } = Ladder.Place(OpenSkill.Fresh, 0);

    /// <summary>A 2v2 stand-in's, and a knight second's, tier: the 2v2 tier, Knight for the unranked.</summary>
    public string FillTier2 => Ladder.FillTier(Standing2);
}

/// <summary>
/// A match the matchmaker found, as the server is asked for it. A 2v2 (M28) carries its table: each
/// person's chair by role, a couch pair's two, and the knights'.
/// </summary>
public sealed record FoundSpec(string Mode, IReadOnlyList<string> Accounts, IReadOnlyDictionary<string, string> FillTiers)
{
    public int Team { get; init; } = 1;
    public IReadOnlyList<Orders.Seat>? Seats { get; init; }
    public IReadOnlyList<Orders.KnightSeat>? Knights { get; init; }
}

/// <summary>A server that said it listens: where to go, and a ticket each.</summary>
public sealed record ServerReady(string MatchId, string Address, IReadOnlyDictionary<string, string> Tickets);

/// <summary>Everything the matchmaker asks of the rest of the service. The fleet and the database behind it; a fake in the tests.</summary>
public interface IMatchHost
{
    Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct);
    Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct);

    /// <summary>Start a server; its match id. Throws <see cref="FleetException"/> "busy" at the cap.</summary>
    Task<string> StartAsync(FoundSpec spec, CancellationToken ct);

    Task CancelAsync(string matchId, string cause, CancellationToken ct);

    /// <summary>Null until the server has said it listens. Throws <see cref="FleetException"/> once it never will.</summary>
    Task<ServerReady?> ReadyAsync(string matchId, CancellationToken ct);
}

/// <summary>The queue's numbers. Section "Queue".</summary>
public sealed class QueueOptions
{
    /// <summary>The accept prompt (decided at planning).</summary>
    public int AcceptSec { get; set; } = 15;

    /// <summary>How long a queued player whose connection dropped keeps their place while it comes back.</summary>
    public int GraceSec { get; set; } = 20;

    /// <summary>How often a found pair asks again for a server while the fleet is at its cap.</summary>
    public int RetrySec { get; set; } = 5;

    /// <summary>
    /// Ranked's skill window, as the gap in mu it allows, widening every <see cref="WindowStepSec"/>
    /// and then gone: anyone at all (decided at planning: "widens until it finds anyone, about every
    /// 15 s"). 3 is about 0.7 of OpenSkill's beta, a 60-40 match.
    /// </summary>
    public double[] Windows { get; set; } = [3, 6, 10, 16];

    public int WindowStepSec { get; set; } = 15;

    /// <summary>After both accept, how long a server may take to say it listens before the pair is put back.</summary>
    public int ServerWaitSec { get; set; } = 240;

    /// <summary>Settled at Start M26: casual is first to 3 (a Duel's length), ranked first to 5.</summary>
    public int CasualWins { get; set; } = 3;

    public int RankedWins { get; set; } = 5;

    /// <summary>How often everyone connected is told the queue's numbers.</summary>
    public int StatusSec { get; set; } = 2;

    /// <summary>Settled at Start M28: a solo's role is firm for their first 30 s, then anyone.</summary>
    public int RoleFirmSec { get; set; } = 30;

    /// <summary>Settled at Start M28: a duo meets a duo if one turns up within 30 s, then paired solos.</summary>
    public int DuoWaitSec { get; set; } = 30;

    /// <summary>Decided at planning: in casual 2v2, a solo with no partner after 60 s gets a knight second.</summary>
    public int KnightSec { get; set; } = 60;
}

/// <summary>
/// Casual and Ranked Joust's queues (M26, docs/DESIGN.md "Online play"). In memory, so the service
/// runs one replica (M25), and a restart empties them: every client reconnects and queues again.
///
/// <list type="bullet">
/// <item><b>Casual</b> pairs first come, first served. <b>Ranked</b> pairs the closest mu within a
/// window that widens until it finds anyone.</item>
/// <item><b>Both at once</b> (settled at Start M26): a player may sit in both; the first match found
/// takes them out of the other. Ranked pairs first each tick.</item>
/// <item><b>Found:</b> a 15 s prompt, and the server is asked for at once, so the prompt hides part of
/// the cold start. Whoever does not accept is taken out of the queue - no cooldown (settled at Start
/// M26) - and the other goes back to the front, their wait kept. A decline cancels the server.</item>
/// <item><b>Both accept:</b> "Preparing the lists...", or "Servers busy" at the cap, until the server
/// says it listens; then each gets its address and their own ticket.</item>
/// <item><b>Builds:</b> only the build the servers run may queue, so a pair is always one build.</item>
/// </list>
/// </summary>
public sealed partial class Matchmaker(IMatchHost host, IOptions<QueueOptions> options, IOptions<GameOptions> game, TimeProvider clock,
    ILogger<Matchmaker> log)
{
    /// <summary>The joust queues: 1v1 (M26) and 2v2 (M28). A 2v2 queue rides its mode's switch.</summary>
    public static readonly string[] Queues = ["casual", "ranked", "casual_2v2", "ranked_2v2"];

    /// <summary>A solo's pick of seat in 2v2 (decided at planning: Primary, Second or Either).</summary>
    public static readonly string[] Roles = ["either", "primary", "second"];

    /// <summary>casual or ranked: the queue's mode, and the switch it rides.</summary>
    public static string ModeOf(string queue) => queue.StartsWith("ranked", StringComparison.Ordinal) ? "ranked" : "casual";

    public static int TeamOf(string queue) => queue.EndsWith("_2v2", StringComparison.Ordinal) ? 2 : 1;

    private readonly object _gate = new();
    private readonly QueueOptions _o = options.Value;
    private readonly Dictionary<string, Seeker> _seekers = [];
    private readonly List<Found> _found = [];

    /// <summary>Duos by code (M28), in memory like the queues.</summary>
    private readonly Dictionary<string, Party> _parties = [];

    /// <summary>Servers to cancel at the next tick: a prompt that failed after its server was asked for.</summary>
    private readonly List<(string Match, string Cause)> _cancels = [];

    /// <summary>Pairs whose server is ready, kept 45 s for a client that reconnects mid-handover to hear it again.</summary>
    private readonly Dictionary<string, (object Message, DateTimeOffset Until)> _recent = [];

    private int _next;
    private DateTimeOffset _lastStatus;

    /// <summary>Whether a player sits in a Grand Tourney lobby (M27): set by <see cref="Grand.GrandLobbies"/>'s owner.</summary>
    public Func<string, bool>? InLobby { get; set; }
    private bool _serversBusy;

    private sealed class Seeker(string steamId)
    {
        public string SteamId { get; } = steamId;
        public required QueueProfile Profile { get; set; }
        public string Build { get; set; } = "";
        public HashSet<string> Queues { get; } = [];
        public DateTimeOffset Since { get; set; }
        public IQueueClient? Client { get; set; }
        public DateTimeOffset? LostAt { get; set; }
        public Found? Pending { get; set; }
        public bool Waiting => Pending is null && Queues.Count > 0;

        /// <summary>A solo's pick of seat in 2v2 (M28).</summary>
        public string Role { get; set; } = "either";

        /// <summary>A couch pair's second player's name (M28): this account brings two people to casual 2v2.</summary>
        public string? Couch { get; set; }

        /// <summary>The party they are in (M28), alone or with a partner.</summary>
        public Party? Party { get; set; }

        /// <summary>In a party of two: they queue, and are matched, together.</summary>
        public bool Paired => Party is { Members.Count: 2 };

        public Seeker? Partner => Paired ? Party!.Members.First(m => !ReferenceEquals(m, this)) : null;
    }

    /// <summary>A duo (M28): two people under a code, the first riding primary.</summary>
    private sealed class Party
    {
        public required string Code { get; init; }
        public List<Seeker> Members { get; } = [];
    }

    private sealed class Found
    {
        public required string Id { get; init; }
        public required string Mode { get; init; }
        public int Team { get; init; } = 1;
        public required FoundSpec Spec { get; init; }
        public required List<Seeker> Players { get; init; }
        public required Dictionary<string, (HashSet<string> Queues, DateTimeOffset Since)> Restore { get; init; }
        public required DateTimeOffset Deadline { get; init; }
        public HashSet<string> Accepted { get; } = [];
        public string? MatchId { get; set; }
        public bool Starting { get; set; }
        public bool Busy { get; set; }
        public int Failures { get; set; }
        public DateTimeOffset LastTry { get; set; }
        public bool Polling { get; set; }
        public DateTimeOffset LastPoll { get; set; }
        public DateTimeOffset? AllAcceptedAt { get; set; }
        public ServerReady? Ready { get; set; }
        public bool Over { get; set; }
        public bool AllAccepted => Accepted.Count == Players.Count;
    }

    // ── Connections ──

    /// <summary>
    /// A player connected. A second connection for the same account takes over and the first is closed
    /// ("Signed in elsewhere."). Returns the hello: who they are, their standing, and whether they may queue.
    /// </summary>
    public async Task AttachAsync(string steamId, string persona, string build, IQueueClient client, CancellationToken ct)
    {
        var profile = await host.ProfileAsync(steamId, ct);
        if (profile.BanReason is not null)
        {
            client.Close("banned", Banned(profile.BanReason));
            return;
        }
        var switches = await host.SwitchesAsync(ct);
        var why = BuildRefusal(build);
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s))
            {
                s = new Seeker(steamId) { Profile = profile };
                _seekers[steamId] = s;
            }
            else
            {
                s.Profile = profile with { Persona = persona != "" ? persona : profile.Persona };
                if (s.Client is not null && !ReferenceEquals(s.Client, client))
                {
                    s.Client.Close("elsewhere", "Signed in elsewhere.");
                }
            }
            s.Build = build;
            s.Client = client;
            s.LostAt = null;
            client.Send(new
            {
                op = "hello",
                steam_id = steamId,
                persona = s.Profile.Persona,
                build = game.Value.Build,
                can_queue = why is null,
                why,
                standing = StandingJson(profile.Standing),
                // The 2v2 ladder's (M28), and how long a casual solo waits for a knight second.
                standing_2v2 = StandingJson(profile.Standing2),
                knight_sec = _o.KnightSec,
                // The Grand Tourney's switch too (M27), for its page.
                queues = switches.Where(q => Queues.Contains(q.Key) || q.Key == "grand")
                    .ToDictionary(q => q.Key, q => new { open = q.Value.Open, message = q.Value.Message }),
            });
            Status(s, Counts());
            if (s.Party is { } party)
            {
                TellParty(party);
            }
            // Back mid-prompt, or after the server came up: say it again.
            if (s.Pending is { Over: false } p)
            {
                client.Send(FoundMessage(p, s));
            }
            else if (_recent.TryGetValue(steamId, out var r) && r.Until > clock.GetUtcNow())
            {
                client.Send(r.Message);
            }
        }
        log.LogInformation("{SteamId} connected to the queue on {Build}", steamId, build);
    }

    /// <summary>The connection went. A queued player keeps their place for a grace while it comes back.</summary>
    public void Detach(string steamId, IQueueClient client)
    {
        lock (_gate)
        {
            if (_seekers.TryGetValue(steamId, out var s) && ReferenceEquals(s.Client, client))
            {
                s.Client = null;
                s.LostAt = clock.GetUtcNow();
                if (!s.Waiting && s.Pending is null && s.Party is null)
                {
                    _seekers.Remove(steamId);
                }
                else if (s.Party is { } party)
                {
                    TellParty(party);
                }
            }
        }
    }

    // ── What a player asks ──

    /// <summary>
    /// Queue for <paramref name="queues"/>. In 2v2 (M28) a solo names a <paramref name="role"/>; a couch
    /// pair names its second player (<paramref name="couch"/>) and queues casual 2v2 alone; a party of
    /// two queues 2v2 together, whichever of them asked.
    /// </summary>
    public async Task JoinAsync(string steamId, IEnumerable<string> queues, CancellationToken ct, string? role = null, string? couch = null)
    {
        var asked = queues.Distinct().ToList();
        var switches = await host.SwitchesAsync(ct);
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s) || s.Client is null)
            {
                return;
            }
            if (asked.Count == 0 || asked.Any(q => !Queues.Contains(q)))
            {
                s.Client.Send(Error("queue", "No such queue."));
                return;
            }
            if (role is not null && !Roles.Contains(role))
            {
                s.Client.Send(Error("role", "No such seat."));
                return;
            }
            couch = couch?.Trim();
            if (couch is { Length: 0 })
            {
                couch = null;
            }
            if (couch is not null)
            {
                // Couch pairs may queue casual 2v2 only (decided at planning).
                if (asked.Contains("ranked_2v2") || asked.Contains("ranked"))
                {
                    s.Client.Send(Error("couch", "Ranked needs a Steam account each."));
                    return;
                }
                if (asked.Count != 1 || asked[0] != "casual_2v2" || s.Paired)
                {
                    s.Client.Send(Error("couch", "A couch pair queues casual 2v2."));
                    return;
                }
            }
            var partner = s.Partner;
            if (partner is not null)
            {
                if (asked.Any(q => TeamOf(q) != 2))
                {
                    s.Client.Send(Error("party", "A pair queues 2v2 only."));
                    return;
                }
                if (partner.Client is null || partner.Pending is not null || InLobby?.Invoke(partner.SteamId) == true)
                {
                    s.Client.Send(Error("party", "Your partner isn't free."));
                    return;
                }
            }
            if (BuildRefusal(s.Build) is { } why)
            {
                s.Client.Send(Error("build", why));
                return;
            }
            if (s.Pending is not null)
            {
                s.Client.Send(Error("found", "Match found already."));
                return;
            }
            // A Grand Tourney lobby and the joust queues don't mix (settled at Start M27).
            if (InLobby?.Invoke(steamId) == true)
            {
                s.Client.Send(Error("lobby", "Leave the lobby to queue."));
                return;
            }
            foreach (var q in asked)
            {
                if (!switches.TryGetValue(ModeOf(q), out var sw) || !sw.Open)
                {
                    s.Client.Send(Error("closed", sw?.Message is { Length: > 0 } m ? m : SettingsStore.ClosedLine, q));
                    return;
                }
            }
            if (role is not null)
            {
                s.Role = role;
            }
            if (couch is not null)
            {
                s.Queues.Clear();
            }
            else if (s.Couch is not null)
            {
                // The second player went: a solo again, starting over.
                s.Queues.Clear();
            }
            s.Couch = couch;
            foreach (var x in partner is null ? [s] : new[] { s, partner })
            {
                if (x.Queues.Count == 0)
                {
                    x.Since = clock.GetUtcNow();
                }
                x.Queues.UnionWith(asked);
                log.LogInformation("{SteamId} queues for {Queues}{Couch}", x.SteamId, string.Join("+", x.Queues.Order()),
                    x.Couch is null ? "" : " with a couch partner");
            }
            // A pair waits from the same moment, so neither is ahead of the other.
            if (partner is not null)
            {
                var since = s.Since < partner.Since ? s.Since : partner.Since;
                s.Since = partner.Since = since;
            }
            var counts = Counts();
            foreach (var x in partner is null ? [s] : new[] { s, partner })
            {
                Status(x, counts);
            }
        }
    }

    /// <summary>Leave <paramref name="queues"/>, or every queue when it is empty.</summary>
    public void Leave(string steamId, IEnumerable<string> queues)
    {
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s))
            {
                return;
            }
            var named = queues.ToList();
            // A pair queues together, so it leaves together (M28).
            foreach (var x in s.Partner is { } p ? new[] { s, p } : [s])
            {
                if (named.Count == 0)
                {
                    x.Queues.Clear();
                }
                else
                {
                    x.Queues.ExceptWith(named);
                }
                if (x.Client is not null)
                {
                    Status(x, Counts());
                }
                else if (!x.Waiting && x.Pending is null && x.Party is null)
                {
                    _seekers.Remove(x.SteamId);
                }
            }
        }
    }

    public void Accept(string steamId)
    {
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s) || s.Pending is not { Over: false } p || !p.Accepted.Add(steamId))
            {
                return;
            }
            log.LogInformation("{SteamId} accepted {Found}", steamId, p.Id);
            if (p.AllAccepted)
            {
                p.AllAcceptedAt = clock.GetUtcNow();
            }
            foreach (var x in p.Players)
            {
                x.Client?.Send(new { op = "accepted", id = p.Id, count = p.Accepted.Count, of = p.Players.Count, you = p.Accepted.Contains(x.SteamId) });
            }
            if (p.AllAccepted)
            {
                Advance(p, clock.GetUtcNow());
            }
        }
    }

    public void Decline(string steamId)
    {
        lock (_gate)
        {
            if (_seekers.TryGetValue(steamId, out var s) && s.Pending is { Over: false } p)
            {
                log.LogInformation("{SteamId} declined {Found}", steamId, p.Id);
                Fail(p, [s], "declined");
            }
        }
    }

    /// <summary>An admin banned them: out of every queue and off the line.</summary>
    public void Kick(string steamId, string reason)
    {
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s))
            {
                return;
            }
            if (s.Pending is { Over: false } p)
            {
                Fail(p, [s], "banned");
            }
            s.Queues.Clear();
            LeaveParty(s, "");
            s.Client?.Close("banned", Banned(reason));
            _seekers.Remove(steamId);
        }
    }

    /// <summary>A server said it listens: look at once rather than at the next poll.</summary>
    public void Nudge(string matchId)
    {
        lock (_gate)
        {
            foreach (var p in _found.Where(f => f.MatchId == matchId))
            {
                p.LastPoll = default;
            }
        }
    }

    // ── The tick ──

    /// <summary>Time out prompts, hear from servers, pair, and tell everyone. Every half second (<see cref="MatchmakerLoop"/>).</summary>
    public async Task TickAsync(CancellationToken ct)
    {
        IReadOnlyDictionary<string, QueueSwitch>? switches = null;
        bool anyone;
        lock (_gate)
        {
            anyone = _seekers.Values.Any(s => s.Waiting);
        }
        // Only with somebody waiting: an idle service never reads the settings, so a paused database stays paused.
        if (anyone)
        {
            switches = await host.SwitchesAsync(ct);
        }

        var starts = new List<Found>();
        var polls = new List<Found>();
        var cancels = new List<(string Match, string Cause)>();
        lock (_gate)
        {
            var now = clock.GetUtcNow();
            foreach (var key in _recent.Where(r => r.Value.Until <= now).Select(r => r.Key).ToList())
            {
                _recent.Remove(key);
            }
            // Gone too long: their place goes, and their seat in a party (M28).
            foreach (var s in _seekers.Values.Where(s => s.Client is null && s.Pending is null && s.LostAt is { } at
                && (now - at).TotalSeconds >= _o.GraceSec).ToList())
            {
                log.LogInformation("{SteamId} left the queue: connection lost", s.SteamId);
                if (s.Partner is { } partner)
                {
                    partner.Queues.Clear();
                }
                LeaveParty(s, "Your partner left.");
                _seekers.Remove(s.SteamId);
            }
            // A queue closed while they waited.
            if (switches is not null)
            {
                foreach (var s in _seekers.Values.Where(s => s.Waiting))
                {
                    var closed = s.Queues.Where(q => !switches.TryGetValue(ModeOf(q), out var sw) || !sw.Open).ToList();
                    if (closed.Count == 0)
                    {
                        continue;
                    }
                    s.Queues.ExceptWith(closed);
                    var sw0 = switches.GetValueOrDefault(ModeOf(closed[0]));
                    s.Client?.Send(new { op = "removed", why = "closed", message = sw0?.Message is { Length: > 0 } m ? m : SettingsStore.ClosedLine, queues = closed });
                }
            }

            foreach (var p in _found.ToList())
            {
                Step(p, now, starts, polls, cancels);
            }
            Pair(now, starts);
            // Every prompt that failed since the last tick, here or between ticks.
            cancels.AddRange(_cancels);
            _cancels.Clear();

            if ((now - _lastStatus).TotalSeconds >= _o.StatusSec)
            {
                _lastStatus = now;
                var counts = Counts();
                foreach (var s in _seekers.Values.Where(s => s.Client is not null))
                {
                    Status(s, counts);
                }
            }
        }

        foreach (var p in starts)
        {
            await StartServerAsync(p, ct);
        }
        foreach (var p in polls)
        {
            await PollServerAsync(p, ct);
        }
        foreach (var (match, cause) in cancels)
        {
            await CancelServerAsync(match, cause, ct);
        }
    }

    private void Step(Found p, DateTimeOffset now, List<Found> starts, List<Found> polls, List<(string, string)> cancels)
    {
        if (p.Over)
        {
            return;
        }
        if (!p.AllAccepted && now >= p.Deadline)
        {
            Fail(p, p.Players.Where(x => !p.Accepted.Contains(x.SteamId)).ToList(), "timeout");
        }
        else if (p.AllAccepted && p.Ready is null && p.AllAcceptedAt is { } at && (now - at).TotalSeconds >= _o.ServerWaitSec)
        {
            log.LogWarning("{Found}: no server after {Seconds} s; both back in the queue", p.Id, _o.ServerWaitSec);
            Fail(p, [], "server");
        }
        if (p.Over)
        {
            return;
        }
        if (p.MatchId is null && !p.Starting && (now - p.LastTry).TotalSeconds >= (p.Busy ? _o.RetrySec : 0))
        {
            p.Starting = true;
            p.LastTry = now;
            starts.Add(p);
        }
        if (p.MatchId is not null && p.Ready is null && !p.Polling && (now - p.LastPoll).TotalSeconds >= 1)
        {
            p.Polling = true;
            p.LastPoll = now;
            polls.Add(p);
        }
        Advance(p, now);
    }

    /// <summary>Both accepted: say what is happening, and send them off once the server is up.</summary>
    private void Advance(Found p, DateTimeOffset now)
    {
        if (p.Over || !p.AllAccepted)
        {
            return;
        }
        if (p.Ready is null)
        {
            return;
        }
        p.Over = true;
        _found.Remove(p);
        foreach (var s in p.Players)
        {
            s.Pending = null;
            var message = new
            {
                op = "ready",
                id = p.Id,
                mode = p.Mode,
                team = p.Team,
                // A couch pair (M28) brings both its players to the server on the one ticket.
                players = p.Spec.Seats?.Count(x => x.Account == s.SteamId) is > 1 ? 2 : 1,
                match = p.Ready.MatchId,
                address = p.Ready.Address,
                ticket = p.Ready.Tickets.GetValueOrDefault(s.SteamId, ""),
            };
            // Long enough for a reconnect in the handover, and short of a match: a client back on the
            // queue page after riding must not be sent to the same server again.
            _recent[s.SteamId] = (message, now.AddSeconds(45));
            s.Client?.Send(message);
            if (s.Client is null)
            {
                _seekers.Remove(s.SteamId);
            }
        }
        log.LogInformation("{Found} is off to {Match} at {Address}", p.Id, p.Ready.MatchId, p.Ready.Address);
    }

    /// <summary>The prompt failed: <paramref name="out_"/> leave the queue, everyone else goes back to its front.</summary>
    private void Fail(Found p, IReadOnlyCollection<Seeker> out_, string why)
    {
        if (p.Over)
        {
            return;
        }
        // A pair queued together, so it leaves together (settled at Start M28): the partner of whoever
        // did not accept goes out with them.
        var partners = p.Players.Where(x => !out_.Contains(x) && out_.Any(o => ReferenceEquals(o.Partner, x))).ToList();
        out_ = [.. out_, .. partners];
        p.Over = true;
        _found.Remove(p);
        if (p.MatchId is not null)
        {
            _cancels.Add((p.MatchId, why == "server" ? "server never ready" : "not accepted"));
        }
        foreach (var s in p.Players)
        {
            s.Pending = null;
            if (out_.Contains(s))
            {
                s.Queues.Clear();
                var removed = why == "banned" && !partners.Contains(s) ? "Banned." : partners.Contains(s) ? "Partner didn't accept." : "Removed from queue.";
                s.Client?.Send(new { op = "removed", why = partners.Contains(s) ? "partner" : why, message = removed });
                if (s.Client is null && s.Party is null)
                {
                    _seekers.Remove(s.SteamId);
                }
                continue;
            }
            var (queues, since) = p.Restore[s.SteamId];
            s.Queues.UnionWith(queues);
            // The front: their wait, and with it their widened window, is kept.
            s.Since = since;
            var line = why == "server" ? "Server failed. Back in queue."
                : p.Team == 2 ? "A rider didn't accept. Back in queue." : "Opponent didn't accept. Back in queue.";
            s.Client?.Send(new { op = "requeued", why, message = line, queues = s.Queues.Order().ToArray() });
        }
        log.LogInformation("{Found} failed: {Why}", p.Id, why);
    }

    /// <summary>
    /// Ranked first (the closest mu in the wider of the two windows), then casual, first come first
    /// served; each 1v1 and then 2v2 (M28). Whoever is found leaves every other queue.
    /// </summary>
    private void Pair(DateTimeOffset now, List<Found> starts)
    {
        var free = _seekers.Values.Where(s => s.Waiting && s.Client is not null).OrderBy(s => s.Since).ThenBy(s => s.SteamId, StringComparer.Ordinal).ToList();
        var taken = new HashSet<string>();
        Pair1(free, "ranked", now, taken, starts);
        Pair2(free, "ranked_2v2", now, taken, starts);
        Pair1(free, "casual", now, taken, starts);
        Pair2(free, "casual_2v2", now, taken, starts);
    }

    /// <summary>A 1v1 queue: solos only - a pair or a couch pair never sits in one.</summary>
    private void Pair1(List<Seeker> all, string queue, DateTimeOffset now, HashSet<string> taken, List<Found> starts)
    {
        var free = all.Where(s => !taken.Contains(s.SteamId) && s.Queues.Contains(queue) && !s.Paired && s.Couch is null).ToList();
        if (queue == "casual")
        {
            for (var i = 0; i + 1 < free.Count; i += 2)
            {
                taken.Add(free[i].SteamId);
                taken.Add(free[i + 1].SteamId);
                starts.Add(Make("casual", [free[i], free[i + 1]], now));
            }
            return;
        }
        var ranked = free;
        foreach (var a in ranked)
        {
            if (taken.Contains(a.SteamId))
            {
                continue;
            }
            Seeker? best = null;
            var bestGap = double.MaxValue;
            foreach (var b in ranked)
            {
                if (ReferenceEquals(a, b) || taken.Contains(b.SteamId))
                {
                    continue;
                }
                var gap = Math.Abs(a.Profile.Skill.Mu - b.Profile.Skill.Mu);
                if (gap <= Math.Max(Window(a, now), Window(b, now)) && gap < bestGap)
                {
                    best = b;
                    bestGap = gap;
                }
            }
            if (best is not null)
            {
                taken.Add(a.SteamId);
                taken.Add(best.SteamId);
                starts.Add(Make("ranked", [a, best], now));
            }
        }
    }

    /// <summary>The gap in mu <paramref name="s"/> will take by now.</summary>
    public double Window(TimeSpan waited)
    {
        var step = (int)(waited.TotalSeconds / Math.Max(1, _o.WindowStepSec));
        return step < _o.Windows.Length ? _o.Windows[step] : double.MaxValue;
    }

    private double Window(Seeker s, DateTimeOffset now) => Window(now - s.Since);

    private Found Make(string mode, List<Seeker> pair, DateTimeOffset now)
    {
        // Who rides lane A is a coin toss.
        if (Random.Shared.Next(2) == 1)
        {
            pair.Reverse();
        }
        var spec = new FoundSpec(mode, pair.Select(s => s.SteamId).ToList(), pair.ToDictionary(s => s.SteamId, s => s.Profile.FillTier));
        return Open(mode, 1, spec, pair, now);
    }

    /// <summary>A match found: everyone out of every queue and asked to accept, and the server asked for at once.</summary>
    private Found Open(string mode, int team, FoundSpec spec, List<Seeker> people, DateTimeOffset now)
    {
        var pair = people;
        var p = new Found
        {
            Id = $"f-{Interlocked.Increment(ref _next)}",
            Mode = mode,
            Team = team,
            Spec = spec,
            Players = pair,
            Restore = pair.ToDictionary(s => s.SteamId, s => (new HashSet<string>(s.Queues), s.Since)),
            Deadline = now.AddSeconds(_o.AcceptSec),
            Starting = true,
            LastTry = now,
        };
        _found.Add(p);
        foreach (var s in pair)
        {
            s.Pending = p;
            // Out of every queue while the prompt is up: both at once means the first found wins.
            s.Queues.Clear();
            s.Client?.Send(FoundMessage(p, s));
        }
        log.LogInformation("{Found}: {Mode} {Team}v{Team} {Table}", p.Id, mode, team, team, Describe(spec));
        return p;
    }

    private static string Describe(FoundSpec spec) => spec.Seats is null
        ? string.Join(" vs ", spec.Accounts)
        : string.Join(" ", spec.Seats.Select(x => $"{x.Target}:{x.Account}{(x.Slot > 0 ? "/couch" : "")}")
            .Concat((spec.Knights ?? []).Select(k => $"{k.Target}:knight@{k.Tier}")).Order(StringComparer.Ordinal));

    private object FoundMessage(Found p, Seeker s) => new
    {
        op = "found",
        id = p.Id,
        mode = p.Mode,
        team = p.Team,
        seconds = Math.Max(0, (int)Math.Ceiling((p.Deadline - clock.GetUtcNow()).TotalSeconds)),
        count = p.Accepted.Count,
        of = p.Players.Count,
        you = p.Accepted.Contains(s.SteamId),
        busy = p.Busy,
        // A 2v2's (M28): the seat they ride, and who beside them.
        seat = SeatOf(p.Spec, s.SteamId),
        partner = PartnerOf(p, s),
    };

    private static string SeatOf(FoundSpec spec, string steamId)
    {
        var mine = spec.Seats?.Where(x => x.Account == steamId).ToList();
        return mine is null || mine.Count == 0 ? "primary" : mine.Count > 1 ? "pair" : Orders.SeatName(mine[0].Target);
    }

    /// <summary>The name of whoever rides beside <paramref name="s"/> in a 2v2: a person, the couch's second, or "a knight". Empty in a 1v1.</summary>
    private static string PartnerOf(Found p, Seeker s)
    {
        if (p.Team != 2 || p.Spec.Seats is null)
        {
            return "";
        }
        var mine = p.Spec.Seats.Where(x => x.Account == s.SteamId).ToList();
        if (mine.Count == 0)
        {
            return "";
        }
        if (mine.Count > 1)
        {
            return mine.First(x => x.Slot == 1).Name ?? "";
        }
        var side = Orders.SideOf(mine[0].Target);
        var other = p.Spec.Seats.FirstOrDefault(x => x.Account != s.SteamId && Orders.SideOf(x.Target) == side);
        if (other is null)
        {
            return "a knight";
        }
        return p.Players.FirstOrDefault(x => x.SteamId == other.Account)?.Profile.Persona ?? "";
    }

    // ── The server, outside the lock ──

    private async Task StartServerAsync(Found p, CancellationToken ct)
    {
        FoundSpec spec;
        lock (_gate)
        {
            spec = p.Spec;
        }
        string? id = null;
        string? busyOrError = null;
        try
        {
            id = await host.StartAsync(spec, ct);
        }
        catch (FleetException e)
        {
            busyOrError = e.Code;
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            log.LogError(e, "{Found}: starting a server failed", p.Id);
            busyOrError = "server";
        }
        var cancel = false;
        lock (_gate)
        {
            p.Starting = false;
            _serversBusy = busyOrError == "busy";
            if (id is not null)
            {
                p.Busy = false;
                if (p.Over)
                {
                    cancel = true;
                }
                else
                {
                    p.MatchId = id;
                }
            }
            else if (busyOrError == "busy")
            {
                if (!p.Busy)
                {
                    foreach (var s in p.Players)
                    {
                        s.Client?.Send(new { op = "busy", id = p.Id, message = "Servers busy. Waiting..." });
                    }
                }
                p.Busy = true;
            }
            else if (++p.Failures >= 3)
            {
                Fail(p, [], "server");
            }
        }
        if (cancel)
        {
            await CancelServerAsync(id!, "not accepted", ct);
        }
    }

    private async Task PollServerAsync(Found p, CancellationToken ct)
    {
        string? id;
        lock (_gate)
        {
            id = p.MatchId;
        }
        ServerReady? ready = null;
        var failed = false;
        try
        {
            ready = id is null ? null : await host.ReadyAsync(id, ct);
        }
        catch (FleetException)
        {
            failed = true;
        }
        lock (_gate)
        {
            p.Polling = false;
            if (failed)
            {
                Fail(p, [], "server");
            }
            else if (ready is not null && !p.Over)
            {
                p.Ready = ready;
                Advance(p, clock.GetUtcNow());
            }
        }
    }

    private async Task CancelServerAsync(string matchId, string cause, CancellationToken ct)
    {
        try
        {
            await host.CancelAsync(matchId, cause, ct);
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            log.LogWarning(e, "Could not cancel {Match}; the sweep will", matchId);
        }
    }

    // ── What is said ──

    private Dictionary<string, int> Counts() =>
        Queues.ToDictionary(q => q, q => _seekers.Values.Count(s => s.Waiting && s.Queues.Contains(q)));

    private void Status(Seeker s, Dictionary<string, int> counts) => s.Client?.Send(new
    {
        op = "status",
        queued = s.Queues.Order().ToArray(),
        since = s.Queues.Count > 0 ? s.Since.ToUnixTimeMilliseconds() : 0,
        now = clock.GetUtcNow().ToUnixTimeMilliseconds(),
        searching = counts,
        servers_busy = _serversBusy,
        found = s.Pending is { Over: false },
        role = s.Role,
        couch = s.Couch ?? "",
    });

    private static object Error(string code, string message, string? queue = null) => new { op = "error", code, message, queue };

    public static string Banned(string reason) => reason == "" ? "Banned." : $"Banned. {reason}";

    /// <summary>Whether <paramref name="build"/> may queue: only the build the servers run.</summary>
    public string? BuildRefusal(string build)
    {
        var servers = game.Value.Build;
        if (build == servers)
        {
            return null;
        }
        return Builds.IsValid(build) && Builds.AtLeast(build, servers) ? $"Servers are on {servers}." : "Update the game.";
    }

    public static object StandingJson(Standing s) => new
    {
        tier = s.Tier,
        division = s.Division,
        step = s.Step,
        placements = s.Placements,
        of = Ladder.Placements,
        label = s.Label,
    };

    // ── For the admin and the checks ──

    public object Snapshot()
    {
        lock (_gate)
        {
            var now = clock.GetUtcNow();
            return new
            {
                waiting = _seekers.Values.Where(s => s.Waiting).OrderBy(s => s.Since).Select(s => new
                {
                    steam_id = s.SteamId,
                    persona = s.Profile.Persona,
                    queues = s.Queues.Order().ToArray(),
                    seconds = (int)(now - s.Since).TotalSeconds,
                    standing = s.Profile.Standing.Label,
                    connected = s.Client is not null,
                    role = s.Role,
                    party = s.Party?.Code ?? "",
                    couch = s.Couch ?? "",
                }).ToList(),
                found = _found.Select(p => new
                {
                    id = p.Id,
                    mode = p.Mode,
                    team = p.Team,
                    table = Describe(p.Spec),
                    players = p.Players.Select(s => s.SteamId).ToArray(),
                    accepted = p.Accepted.Count,
                    match = p.MatchId,
                    busy = p.Busy,
                    seconds = (int)(now - (p.Deadline.AddSeconds(-_o.AcceptSec))).TotalSeconds,
                }).ToList(),
                connected = _seekers.Values.Count(s => s.Client is not null),
                servers_busy = _serversBusy,
            };
        }
    }

    /// <summary>Whether anybody is connected, queued or mid-prompt: the loop does nothing otherwise.</summary>
    public bool Idle
    {
        get
        {
            lock (_gate)
            {
                return _seekers.Count == 0 && _found.Count == 0 && _parties.Count == 0;
            }
        }
    }
}

/// <summary>Ticks the matchmaker and the Grand Tourney's lobbies (M27) twice a second while the service is up.</summary>
public sealed class MatchmakerLoop(Matchmaker matchmaker, Grand.GrandLobbies lobbies, ILogger<MatchmakerLoop> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(500));
        while (await timer.WaitForNextTickAsync(stop))
        {
            try
            {
                if (!matchmaker.Idle)
                {
                    await matchmaker.TickAsync(stop);
                }
                if (!lobbies.Idle)
                {
                    await lobbies.TickAsync(stop);
                }
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "A queue tick failed");
            }
        }
    }
}
