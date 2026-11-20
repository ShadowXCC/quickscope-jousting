using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Extensions.Options;
using Qsj.Service.Queue;
using Qsj.Service.Servers;

namespace Qsj.Service.Grand;

/// <summary>
/// A Grand Tourney the lobby started (M27): who rides, as entrants in join order, and the draw's seed
/// and rules. A 2v2's (M28) people carry their <see cref="Places"/>: their team and seat.
/// </summary>
public sealed record GrandSpec(string Origin, IReadOnlyList<string> Accounts, IReadOnlyList<string> Names,
    IReadOnlyDictionary<string, string> Tiers, Dictionary<string, object> Config, int Seed)
{
    public int Team { get; init; } = 1;
    public IReadOnlyDictionary<string, GrandPlace>? Places { get; init; }
}

/// <summary>Where a person rides in a 2v2 Grand Tourney (M28): their team, their seat, and a couch pair's second.</summary>
public sealed record GrandPlace(int Team, string Seat, string? Guest);

/// <summary>Everything the lobbies ask of the rest of the service: the fleet and the database behind it, a fake in the tests.</summary>
public interface IGrandHost
{
    Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct);
    Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct);

    /// <summary>Start a tourney's server; its match id. Throws <see cref="FleetException"/> "busy" at the cap.</summary>
    Task<string> StartGrandAsync(GrandSpec spec, CancellationToken ct);

    Task CancelAsync(string matchId, string cause, CancellationToken ct);
    Task<ServerReady?> ReadyAsync(string matchId, CancellationToken ct);
}

/// <summary>The lobbies' numbers. Section "Grand".</summary>
public sealed class GrandOptions
{
    /// <summary>Decided at planning: "8 entrants only". A 2v2's entrants are teams (M28), so up to sixteen people.</summary>
    public int MaxPeople { get; set; } = 8;

    /// <summary>Decided at planning: the draw starts with 2+ people, public or private.</summary>
    public int MinPeople { get; set; } = 2;

    /// <summary>Decided at planning: a public lobby removes anyone still unready 60 s after the rest.</summary>
    public int UnreadySec { get; set; } = 60;

    /// <summary>How long a member whose connection dropped keeps their place, as the queue's grace.</summary>
    public int GraceSec { get; set; } = 20;

    public int RetrySec { get; set; } = 5;
    public int PollSec { get; set; } = 2;

    /// <summary>After the draw, how long a server may take to say it listens before the lobby opens again.</summary>
    public int ServerWaitSec { get; set; } = 240;
}

/// <summary>
/// The GRAND TOURNEY's lobbies (M27, docs/DESIGN.md "Online play"). In memory beside the queues, so
/// the service runs one replica (M25), and spoken over the queue's WebSocket.
///
/// <list type="bullet">
/// <item><b>Public</b> lobbies are filled by FIND A TOURNEY: the oldest open one of this build with
/// room. Its grade is the middle person's tier (settled at Start M27), its rules the plan's.</item>
/// <item><b>Private</b> lobbies are opened with a code; the leader has the single-player setup's rows
/// and may show people the door.</item>
/// <item><b>Ready-up starts the draw at once</b> (decided at planning: "Lobbies autoqueue when all
/// players ready up, bots fill in the gaps"): 2+ people, all ready. A public lobby removes anyone
/// still unready 60 s after the rest.</item>
/// <item><b>The draw is shown while the server starts</b> (settled at Start M27): the seed goes to
/// every client the moment the lobby starts, and the server draws the same bracket from its orders.</item>
/// </list>
/// </summary>
public sealed class GrandLobbies(IGrandHost host, Matchmaker queues, IOptions<GrandOptions> options, TimeProvider clock,
    ILogger<GrandLobbies> log)
{
    private readonly object _gate = new();
    private readonly GrandOptions _o = options.Value;
    private readonly List<Lobby> _lobbies = [];

    /// <summary>A ride sent, kept 45 s for a client that reconnects in the handover to hear it again.</summary>
    private readonly Dictionary<string, (object Message, DateTimeOffset Until)> _recent = [];

    private int _next;

    private enum State { Open, Starting }

    private sealed class Member
    {
        public required string SteamId { get; init; }
        public required string Name { get; set; }
        public required QueueProfile Profile { get; set; }
        public bool Ready { get; set; }
        public DateTimeOffset Joined { get; init; }
        public IQueueClient? Client { get; set; }
        public DateTimeOffset? LostAt { get; set; }

        /// <summary>A 2v2 solo's pick of seat (M28).</summary>
        public string Role { get; set; } = "either";

        /// <summary>A couch pair's second player's name (M28): this account is a team of its own.</summary>
        public string? Couch { get; set; }
    }

    /// <summary>One entrant of a 2v2 lobby as it would be drawn now: its primary and second, a person or null for a knight.</summary>
    private sealed record Pairing(Member? Primary, Member? Second, bool Couch);

    private sealed class Lobby
    {
        public required string Id { get; init; }
        public required bool Private { get; init; }
        public string? Code { get; init; }
        public required string Build { get; init; }
        public string Leader { get; set; } = "";
        public List<Member> Members { get; } = [];
        public GrandRules Rules { get; set; } = new();

        /// <summary>A public lobby's 1v1 or 2v2 (M28); a private one's is its rules'.</summary>
        public int PublicTeam { get; init; } = 1;

        public int Team => Private ? Rules.Teams : PublicTeam;
        public State State { get; set; }
        public DateTimeOffset LastReadyAt { get; set; }
        public DateTimeOffset Created { get; init; }

        // Once started.
        public GrandSpec? Spec { get; set; }
        public DateTimeOffset StartedAt { get; set; }
        public string? MatchId { get; set; }
        public bool Starting { get; set; }
        public bool Busy { get; set; }
        public int Failures { get; set; }
        public DateTimeOffset LastTry { get; set; }
        public bool Polling { get; set; }
        public DateTimeOffset LastPoll { get; set; }
        public bool Over { get; set; }
    }

    // ── Connections ──

    /// <summary>A player's queue connection came up: back in their lobby, or back to hear their ride.</summary>
    public void Attach(string steamId, IQueueClient client)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is not null)
            {
                m.Client = client;
                m.LostAt = null;
                Tell(l!, m);
            }
            else if (_recent.TryGetValue(steamId, out var r) && r.Until > clock.GetUtcNow())
            {
                client.Send(r.Message);
            }
        }
    }

    /// <summary>The connection went: their place is kept for a grace while it comes back.</summary>
    public void Detach(string steamId, IQueueClient client)
    {
        lock (_gate)
        {
            var (_, m) = Find(steamId);
            if (m is not null && ReferenceEquals(m.Client, client))
            {
                m.Client = null;
                m.LostAt = clock.GetUtcNow();
            }
        }
    }

    /// <summary>Whether <paramref name="steamId"/> is in a lobby: the joust queues refuse them meanwhile.</summary>
    public bool Has(string steamId)
    {
        lock (_gate)
        {
            return Find(steamId).Member is not null;
        }
    }

    // ── What a player asks ──

    /// <summary>
    /// FIND A TOURNEY: the oldest open public lobby of this build, of 1v1 or 2v2 (M28), with room, or a
    /// new one. A party of two comes in together, as one team, whichever of them asked.
    /// </summary>
    public async Task FindAsync(string steamId, string persona, string build, IQueueClient client, CancellationToken ct, int team = 1)
    {
        if (await ComingAsync(steamId, persona, build, client, ct) is not { } coming)
        {
            return;
        }
        if (coming.Count > 1 && team != 2)
        {
            client.Send(Error("party", "A pair rides 2v2."));
            return;
        }
        lock (_gate)
        {
            if (Rejoin(steamId, client))
            {
                return;
            }
            var now = clock.GetUtcNow();
            var lobby = _lobbies.Where(l => !l.Private && l.State == State.Open && l.Build == build && l.PublicTeam == team && Fits(l, coming))
                .OrderBy(l => l.Created).FirstOrDefault();
            if (lobby is null)
            {
                lobby = new Lobby { Id = NewId(), Private = false, Build = build, Created = now, PublicTeam = team };
                _lobbies.Add(lobby);
                log.LogInformation("Public {Team}v{Team} lobby {Lobby} opened", team, team, lobby.Id);
            }
            Add(lobby, coming, now);
        }
    }

    /// <summary>OPEN A LOBBY: a private lobby, with a code, led by whoever opened it.</summary>
    public async Task OpenAsync(string steamId, string persona, string build, IQueueClient client, CancellationToken ct)
    {
        if (await ComingAsync(steamId, persona, build, client, ct) is not { } coming)
        {
            return;
        }
        lock (_gate)
        {
            if (Rejoin(steamId, client))
            {
                return;
            }
            var now = clock.GetUtcNow();
            string code;
            do
            {
                code = GrandCodes.New();
            } while (_lobbies.Any(l => l.Code == code));
            var lobby = new Lobby { Id = NewId(), Private = true, Code = code, Build = build, Created = now, Leader = steamId };
            // A pair opening one rides 2v2 (M28).
            if (coming.Count > 1)
            {
                lobby.Rules = lobby.Rules with { Teams = 2 };
            }
            _lobbies.Add(lobby);
            log.LogInformation("Private lobby {Lobby} opened by {SteamId}", lobby.Id, steamId);
            Add(lobby, coming, now);
        }
    }

    /// <summary>JOIN BY CODE: a private lobby, by the code its leader shared.</summary>
    public async Task JoinAsync(string steamId, string persona, string build, string? code, IQueueClient client, CancellationToken ct)
    {
        var raw = GrandCodes.Normalize(code);
        if (!GrandCodes.IsValid(raw))
        {
            client.Send(Error("code", "That code has a typo."));
            return;
        }
        if (await ComingAsync(steamId, persona, build, client, ct) is not { } coming)
        {
            return;
        }
        lock (_gate)
        {
            if (Rejoin(steamId, client))
            {
                return;
            }
            var lobby = _lobbies.FirstOrDefault(l => l.Private && l.Code == raw);
            if (lobby is null)
            {
                client.Send(Error("code", "No lobby with that code."));
                return;
            }
            if (lobby.State != State.Open)
            {
                client.Send(Error("started", "That lobby has started."));
                return;
            }
            if (coming.Count > 1 && lobby.Team != 2)
            {
                client.Send(Error("party", "That lobby is 1v1. A pair rides 2v2."));
                return;
            }
            if (!Fits(lobby, coming))
            {
                client.Send(Error("full", "That lobby is full."));
                return;
            }
            if (lobby.Build != build)
            {
                client.Send(Error("build", queues.BuildRefusal(build) ?? "Update the game."));
                return;
            }
            Add(lobby, coming, clock.GetUtcNow());
        }
    }

    public void Ready(string steamId, bool ready)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is null || l!.State != State.Open || m.Ready == ready)
            {
                return;
            }
            m.Ready = ready;
            if (ready)
            {
                l.LastReadyAt = clock.GetUtcNow();
            }
            TellAll(l);
        }
    }

    /// <summary>A private leader changed the rules. Every mark of ready goes with it, so nobody rides rules they did not read.</summary>
    public void Rules(string steamId, JsonElement rules)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is null || !l!.Private || l.Leader != steamId || l.State != State.Open)
            {
                m?.Client?.Send(Error("leader", "Only the leader sets the rules."));
                return;
            }
            var was = l.Rules;
            var next = l.Rules.With(rules);
            if (next == was)
            {
                return;
            }
            // Back to 1v1 (M28): only with nobody here who came as a pair, and room for everyone alone.
            if (next.Teams == 1 && was.Teams == 2 && (Pairings(l).Any(p => p.Couch || (p.Primary is not null && p.Second is not null
                && !ReferenceEquals(p.Primary, p.Second) && InParty(p.Primary, p.Second))) || l.Members.Count > _o.MaxPeople))
            {
                m.Client?.Send(Error("teams", "Pairs are here: 2v2 only."));
                return;
            }
            l.Rules = next;
            foreach (var x in l.Members)
            {
                x.Ready = false;
            }
            TellAll(l);
        }
    }

    /// <summary>A private leader shows someone the door.</summary>
    public void Kick(string steamId, string? target)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is null || !l!.Private || l.Leader != steamId || target == steamId || l.State != State.Open)
            {
                return;
            }
            var them = l.Members.FirstOrDefault(x => x.SteamId == target);
            if (them is null)
            {
                return;
            }
            RemoveTeam(l, them, "kicked", "Removed from the lobby.");
        }
    }

    public void Leave(string steamId)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is not null)
            {
                RemoveTeam(l!, m, "left", "");
            }
        }
    }

    // ── The tick ──

    /// <summary>Drop the long-gone, remove the unready, start the ready, and hear from servers. Every half second.</summary>
    public async Task TickAsync(CancellationToken ct)
    {
        IReadOnlyDictionary<string, QueueSwitch>? switches = null;
        bool anyOpen;
        lock (_gate)
        {
            anyOpen = _lobbies.Any(l => l.State == State.Open);
        }
        if (anyOpen)
        {
            switches = await host.SwitchesAsync(ct);
        }
        var starts = new List<Lobby>();
        var polls = new List<Lobby>();
        var cancels = new List<string>();
        lock (_gate)
        {
            var now = clock.GetUtcNow();
            foreach (var key in _recent.Where(r => r.Value.Until <= now).Select(r => r.Key).ToList())
            {
                _recent.Remove(key);
            }
            foreach (var l in _lobbies.ToList())
            {
                if (l.State == State.Open)
                {
                    StepOpen(l, now, switches);
                }
                else
                {
                    StepStarting(l, now, starts, polls, cancels);
                }
            }
            _lobbies.RemoveAll(l => l.Over || (l.Members.Count == 0 && l.State == State.Open));
        }
        foreach (var l in starts)
        {
            await StartServerAsync(l, ct);
        }
        foreach (var l in polls)
        {
            await PollServerAsync(l, ct);
        }
        foreach (var m in cancels)
        {
            try
            {
                await host.CancelAsync(m, "the lobby gave up on it", ct);
            }
            catch (Exception e) when (e is not OperationCanceledException)
            {
                log.LogWarning(e, "Could not cancel {Match}; the sweep will", m);
            }
        }
    }

    private void StepOpen(Lobby l, DateTimeOffset now, IReadOnlyDictionary<string, QueueSwitch>? switches)
    {
        if (switches is not null && (!switches.TryGetValue("grand", out var sw) || !sw.Open))
        {
            var line = sw?.Message is { Length: > 0 } msg ? msg : SettingsStore.ClosedLine;
            foreach (var m in l.Members.ToList())
            {
                Remove(l, m, "closed", line);
            }
            return;
        }
        foreach (var m in l.Members.Where(m => m.Client is null && m.LostAt is { } at && (now - at).TotalSeconds >= _o.GraceSec).ToList())
        {
            log.LogInformation("{SteamId} left lobby {Lobby}: connection lost", m.SteamId, l.Id);
            if (l.Members.Contains(m))
            {
                RemoveTeam(l, m, "lost", "");
            }
        }
        if (!l.Private)
        {
            foreach (var m in l.Members.Where(m => Deadline(l, m) is { } d && now >= d).ToList())
            {
                log.LogInformation("{SteamId} was not ready in time in {Lobby}", m.SteamId, l.Id);
                if (l.Members.Contains(m))
                {
                    RemoveTeam(l, m, "unready", "Removed: not ready in time.");
                }
            }
        }
        if (l.Members.Count >= _o.MinPeople && l.Members.All(m => m.Ready))
        {
            Start(l, now);
        }
    }

    private void StepStarting(Lobby l, DateTimeOffset now, List<Lobby> starts, List<Lobby> polls, List<string> cancels)
    {
        if (l.MatchId is null)
        {
            if (!l.Starting && (l.LastTry == default || (now - l.LastTry).TotalSeconds >= _o.RetrySec))
            {
                l.Starting = true;
                l.LastTry = now;
                starts.Add(l);
            }
            return;
        }
        if ((now - l.StartedAt).TotalSeconds >= _o.ServerWaitSec)
        {
            cancels.Add(l.MatchId);
            Reopen(l, "Server failed. Back in the lobby.");
            return;
        }
        if (!l.Polling && (now - l.LastPoll).TotalSeconds >= _o.PollSec)
        {
            l.Polling = true;
            l.LastPoll = now;
            polls.Add(l);
        }
    }

    /// <summary>Everyone is ready: the draw, at once, and a server asked for.</summary>
    private void Start(Lobby l, DateTimeOffset now)
    {
        var rules = RulesOf(l);
        var seed = RandomNumberGenerator.GetInt32(1 << 24);
        l.State = State.Starting;
        l.StartedAt = now;
        // The people in the draw's order: each entrant's, primary before second (M28: a 2v2's teams as
        // they are paired now - duos, couch pairs, then solos by the queue's role rule).
        var pairings = Pairings(l);
        var people = new List<Member>();
        var places = new Dictionary<string, GrandPlace>();
        for (var t = 0; t < pairings.Count; t++)
        {
            var p = pairings[t];
            if (p.Primary is { } a)
            {
                people.Add(a);
                places[a.SteamId] = new GrandPlace(t, "primary", p.Couch ? a.Couch : null);
            }
            if (p.Second is { } b && !p.Couch)
            {
                people.Add(b);
                places[b.SteamId] = new GrandPlace(t, "second", null);
            }
        }
        var two = l.Team == 2;
        l.Spec = new GrandSpec(l.Private ? "private" : "public", people.Select(m => m.SteamId).ToList(),
            people.Select(m => m.Name).ToList(), people.ToDictionary(m => m.SteamId, m => two ? m.Profile.FillTier2 : m.Profile.FillTier),
            rules.ToConfig(pairings.Count), seed)
        {
            Team = l.Team,
            Places = two ? places : null,
        };
        log.LogInformation("Lobby {Lobby} starts: {Entrants} entrants of {People} people, {Team}v{Team}, {Grade}, seed {Seed}", l.Id,
            pairings.Count, people.Count, l.Team, l.Team, rules.Grade, seed);
        var draw = new
        {
            op = "grand_draw",
            lobby = l.Id,
            seed,
            config = l.Spec.Config,
            entrants = people.Select(m => new
            {
                account = m.SteamId,
                name = m.Name,
                team = two ? places[m.SteamId].Team : (int?)null,
                seat = two ? places[m.SteamId].Seat : null,
                guest = two ? places[m.SteamId].Guest : null,
            }).ToArray(),
        };
        foreach (var m in l.Members)
        {
            m.Client?.Send(draw);
        }
        TellAll(l);
    }

    /// <summary>The server failed or never came: back to an open lobby, everyone unready.</summary>
    private void Reopen(Lobby l, string line)
    {
        l.State = State.Open;
        l.MatchId = null;
        l.Spec = null;
        l.Busy = false;
        l.Failures = 0;
        l.LastTry = default;
        foreach (var m in l.Members)
        {
            m.Ready = false;
            m.Client?.Send(new { op = "grand_said", message = line });
        }
        TellAll(l);
    }

    // ── The server, outside the lock ──

    private async Task StartServerAsync(Lobby l, CancellationToken ct)
    {
        GrandSpec spec;
        lock (_gate)
        {
            spec = l.Spec!;
        }
        string? id = null;
        string? error = null;
        try
        {
            id = await host.StartGrandAsync(spec, ct);
        }
        catch (FleetException e)
        {
            error = e.Code;
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            log.LogError(e, "Lobby {Lobby}: starting a server failed", l.Id);
            error = "server";
        }
        lock (_gate)
        {
            l.Starting = false;
            if (id is not null)
            {
                l.MatchId = id;
                l.Busy = false;
                l.StartedAt = clock.GetUtcNow();
                log.LogInformation("Lobby {Lobby} rides on {Match}", l.Id, id);
            }
            else if (error == "busy")
            {
                if (!l.Busy)
                {
                    foreach (var m in l.Members)
                    {
                        m.Client?.Send(new { op = "grand_said", message = "Servers busy. Waiting..." });
                    }
                }
                l.Busy = true;
            }
            else if (++l.Failures >= 3)
            {
                Reopen(l, "Server failed. Back in the lobby.");
            }
        }
    }

    private async Task PollServerAsync(Lobby l, CancellationToken ct)
    {
        string? id;
        lock (_gate)
        {
            id = l.MatchId;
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
            l.Polling = false;
            if (failed)
            {
                Reopen(l, "Server failed. Back in the lobby.");
                return;
            }
            if (ready is null || l.Over)
            {
                return;
            }
            var until = clock.GetUtcNow().AddSeconds(45);
            foreach (var account in l.Spec!.Accounts)
            {
                if (!ready.Tickets.TryGetValue(account, out var ticket))
                {
                    continue;
                }
                var ride = new { op = "grand_ride", match = ready.MatchId, address = ready.Address, ticket };
                _recent[account] = (ride, until);
                l.Members.FirstOrDefault(m => m.SteamId == account)?.Client?.Send(ride);
            }
            log.LogInformation("Lobby {Lobby}: {Match} is ready at {Address}", l.Id, ready.MatchId, ready.Address);
            l.Over = true;
            // Gone at once: its people are on their way to the server, and free to queue when they are back.
            _lobbies.Remove(l);
        }
    }

    // ── Inside the lock ──

    private (Lobby? Lobby, Member? Member) Find(string steamId)
    {
        foreach (var l in _lobbies)
        {
            var m = l.Members.FirstOrDefault(m => m.SteamId == steamId);
            if (m is not null)
            {
                return (l, m);
            }
        }
        return (null, null);
    }

    /// <summary>Already in a lobby: that one again, said to them, rather than a second.</summary>
    private bool Rejoin(string steamId, IQueueClient client)
    {
        var (l, m) = Find(steamId);
        if (m is null)
        {
            return false;
        }
        m.Client = client;
        m.LostAt = null;
        Tell(l!, m);
        return true;
    }

    private void Add(Lobby l, List<Coming> coming, DateTimeOffset now)
    {
        foreach (var c in coming)
        {
            // A partner already in another lobby comes away from it with the asker.
            var (was, them) = Find(c.SteamId);
            if (them is not null && !ReferenceEquals(was, l))
            {
                Remove(was!, them, "moved", "");
            }
            else if (them is not null)
            {
                continue;
            }
            var persona = c.Name;
            var name = persona != "" ? persona : c.Profile.Persona != "" ? c.Profile.Persona : Auth.Personas.Fallback(c.SteamId);
            l.Members.Add(new Member
            {
                SteamId = c.SteamId,
                Name = name.Length > 30 ? name[..30] : name,
                Profile = c.Profile,
                Joined = now,
                Client = c.Client,
                Role = c.Role,
            });
            log.LogInformation("{SteamId} joins {Kind} {Team}v{Team} lobby {Lobby} ({Count})", c.SteamId, l.Private ? "private" : "public",
                l.Team, l.Team, l.Id, l.Members.Count);
        }
        TellAll(l);
    }

    /// <summary>Somebody goes, and with them their party's partner (M28: a pair is one team).</summary>
    private void RemoveTeam(Lobby l, Member m, string why, string line)
    {
        var partner = PartnerIn(l, m);
        Remove(l, m, why, line);
        if (partner is not null && l.Members.Contains(partner))
        {
            Remove(l, partner, why == "left" || why == "lost" ? "partner" : why,
                why == "left" || why == "lost" ? "Your partner left the lobby." : line);
        }
    }

    private void Remove(Lobby l, Member m, string why, string line)
    {
        l.Members.Remove(m);
        if (why is not ("left" or "moved"))
        {
            m.Client?.Send(new { op = "grand_left", why, message = line });
        }
        if (l.Private && l.Leader == m.SteamId)
        {
            // The next person in leads (settled at Start M27).
            l.Leader = l.Members.FirstOrDefault()?.SteamId ?? "";
        }
        log.LogInformation("{SteamId} out of lobby {Lobby}: {Why}", m.SteamId, l.Id, why);
        TellAll(l);
    }

    /// <summary>Somebody coming into a lobby: the one who asked, or their party's partner with them (M28).</summary>
    private sealed record Coming(string SteamId, string Name, QueueProfile Profile, IQueueClient? Client, string Role = "either");

    /// <summary>
    /// Who comes in when <paramref name="steamId"/> asks: them, and in a party of two their partner too,
    /// primary first. Null, with the reason said, when they may not. Everyone coming leaves the joust queues.
    /// </summary>
    private async Task<List<Coming>?> ComingAsync(string steamId, string persona, string build, IQueueClient client, CancellationToken ct)
    {
        if (await RefusalAsync(steamId, build, client, ct) is not { } profile)
        {
            return null;
        }
        var coming = new List<Coming> { new(steamId, persona, profile, client) };
        var party = queues.PartyOf(steamId);
        if (party.Count == 2)
        {
            var other = party.First(x => x != steamId);
            if (queues.Who(other) is not { Client: not null } w)
            {
                client.Send(Error("party", "Your partner isn't free."));
                return null;
            }
            var theirs = await host.ProfileAsync(other, ct);
            if (theirs.BanReason is not null)
            {
                client.Send(Error("party", "Your partner can't ride."));
                return null;
            }
            coming.Add(new Coming(other, w.Persona, theirs, w.Client));
            coming = party.Select(id => coming.First(c => c.SteamId == id)).ToList();
        }
        queues.Leave(steamId, []);
        return coming;
    }

    /// <summary>Whether <paramref name="coming"/> fit in <paramref name="l"/>: eight people, or eight teams in a 2v2.</summary>
    private bool Fits(Lobby l, List<Coming> coming)
    {
        var fresh = coming.Where(c => l.Members.All(m => m.SteamId != c.SteamId)).ToList();
        if (l.Team != 2)
        {
            return l.Members.Count + fresh.Count <= _o.MaxPeople;
        }
        var teams = Pairings(l).Count;
        var solos = Pairings(l).Count(p => p.Second is null || p.Primary is null);
        if (fresh.Count == 2)
        {
            return teams + 1 <= _o.MaxPeople;
        }
        // A solo fills a knight's place beside a lone solo, or starts a team.
        return fresh.Count == 0 || solos > 0 || teams + 1 <= _o.MaxPeople;
    }

    private bool InParty(Member a, Member b)
    {
        var party = queues.PartyOf(a.SteamId);
        return party.Count == 2 && party.Contains(b.SteamId);
    }

    /// <summary><paramref name="m"/>'s party partner, when both are in <paramref name="l"/>.</summary>
    private Member? PartnerIn(Lobby l, Member m)
    {
        var party = queues.PartyOf(m.SteamId);
        return party.Count == 2 ? l.Members.FirstOrDefault(x => x.SteamId != m.SteamId && party.Contains(x.SteamId)) : null;
    }

    private static bool Compatible(string a, string b) => a == "either" || b == "either" || a != b;

    /// <summary>Two solos as a team: <paramref name="a"/> came in first, so where their picks clash, theirs stands.</summary>
    private static Pairing SoloPair(Member a, Member b) =>
        a.Role == "primary" || (a.Role == "either" && b.Role != "primary") ? new Pairing(a, b, false) : new Pairing(b, a, false);

    /// <summary>
    /// A 2v2 lobby's entrants as they would be drawn now (settled at Start M28): each duo, each couch
    /// pair, then solos paired by the queue's role rule in the order they came in, compatible first; an
    /// odd solo gets a knight second, who takes the seat they did not pick. A 1v1's are its people.
    /// </summary>
    private List<Pairing> Pairings(Lobby l)
    {
        if (l.Team != 2)
        {
            return l.Members.Select(m => new Pairing(m, null, false)).ToList();
        }
        var used = new HashSet<Member>();
        var teams = new List<Pairing>();
        foreach (var m in l.Members)
        {
            if (used.Contains(m))
            {
                continue;
            }
            if (PartnerIn(l, m) is { } partner)
            {
                var order = queues.PartyOf(m.SteamId);
                var first = order[0] == m.SteamId ? m : partner;
                teams.Add(new Pairing(first, ReferenceEquals(first, m) ? partner : m, false));
                used.Add(m);
                used.Add(partner);
            }
            else if (m.Couch is not null)
            {
                teams.Add(new Pairing(m, m, true));
                used.Add(m);
            }
        }
        var solos = l.Members.Where(m => !used.Contains(m)).ToList();
        foreach (var a in solos)
        {
            if (used.Contains(a))
            {
                continue;
            }
            var b = solos.FirstOrDefault(x => !ReferenceEquals(x, a) && !used.Contains(x) && Compatible(a.Role, x.Role));
            if (b is not null)
            {
                teams.Add(SoloPair(a, b));
                used.Add(a);
                used.Add(b);
            }
        }
        var rest = solos.Where(m => !used.Contains(m)).ToList();
        for (var i = 0; i < rest.Count; i += 2)
        {
            if (i + 1 < rest.Count)
            {
                teams.Add(SoloPair(rest[i], rest[i + 1]));
            }
            else
            {
                teams.Add(rest[i].Role == "second" ? new Pairing(null, rest[i], false) : new Pairing(rest[i], null, false));
            }
        }
        return teams;
    }

    /// <summary>A 2v2 solo's pick of seat in a lobby (M28): PRIMARY, SECOND or EITHER.</summary>
    public void Role(string steamId, string? role)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is null || role is null || !Matchmaker.Roles.Contains(role) || m.Role == role || l!.State != State.Open)
            {
                return;
            }
            m.Role = role;
            TellAll(l);
        }
    }

    /// <summary>
    /// A couch pair in a 2v2 lobby (M28, settled at Start M28): a second pad's player joins this
    /// account as its second, one team; null takes them away again. Not in a party of two.
    /// </summary>
    public void Couch(string steamId, string? name)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is null || l!.State != State.Open)
            {
                return;
            }
            if (name is not null && (l.Team != 2 || PartnerIn(l, m) is not null))
            {
                m.Client?.Send(Error("couch", l.Team != 2 ? "A couch pair rides 2v2." : "Already a pair."));
                return;
            }
            if (m.Couch == name)
            {
                return;
            }
            var was = m.Couch;
            m.Couch = name;
            // Their old partner may be left alone, one entrant more: refused if that is a ninth.
            if (Pairings(l).Count > _o.MaxPeople)
            {
                m.Couch = was;
                m.Client?.Send(Error("full", "That lobby is full."));
                return;
            }
            m.Ready = false;
            TellAll(l);
        }
    }

    private async Task<QueueProfile?> RefusalAsync(string steamId, string build, IQueueClient client, CancellationToken ct)
    {
        var switches = await host.SwitchesAsync(ct);
        if (!switches.TryGetValue("grand", out var sw) || !sw.Open)
        {
            client.Send(Error("closed", sw?.Message is { Length: > 0 } m ? m : SettingsStore.ClosedLine));
            return null;
        }
        if (queues.BuildRefusal(build) is { } why)
        {
            client.Send(Error("build", why));
            return null;
        }
        var profile = await host.ProfileAsync(steamId, ct);
        if (profile.BanReason is not null)
        {
            client.Send(Error("banned", Matchmaker.Banned(profile.BanReason)));
            return null;
        }
        return profile;
    }

    /// <summary>When an unready member of a public lobby is removed: 60 s after they came in or the last of the rest readied, whichever is later - and only once somebody is ready.</summary>
    private DateTimeOffset? Deadline(Lobby l, Member m)
    {
        if (l.Private || m.Ready || l.State != State.Open || !l.Members.Any(x => x.Ready))
        {
            return null;
        }
        var from = m.Joined > l.LastReadyAt ? m.Joined : l.LastReadyAt;
        return from.AddSeconds(_o.UnreadySec);
    }

    private GrandRules RulesOf(Lobby l) => l.Private ? l.Rules
        : GrandRules.Public(GrandRules.GradeFor(l.Members.Select(m => l.Team == 2 ? m.Profile.Standing2 : m.Profile.Standing)), l.PublicTeam);

    private void TellAll(Lobby l)
    {
        foreach (var m in l.Members)
        {
            Tell(l, m);
        }
    }

    private void Tell(Lobby l, Member me) => me.Client?.Send(new
    {
        op = "grand_lobby",
        id = l.Id,
        kind = l.Private ? "private" : "public",
        code = l.Code is null ? "" : GrandCodes.Show(l.Code),
        lead = l.Private && l.Leader == me.SteamId,
        state = l.State == State.Open ? "open" : "starting",
        max = _o.MaxPeople,
        // 2v2 (M28): eight teams, as they would be paired now.
        team = l.Team,
        now = clock.GetUtcNow().ToUnixTimeMilliseconds(),
        members = l.Members.Select(m => new
        {
            steam_id = m.SteamId,
            name = m.Name,
            ready = m.Ready,
            standing = (l.Team == 2 ? m.Profile.Standing2 : m.Profile.Standing).Label,
            leader = l.Private && l.Leader == m.SteamId,
            you = ReferenceEquals(m, me),
            deadline = Deadline(l, m)?.ToUnixTimeMilliseconds() ?? 0,
            role = m.Role,
            couch = m.Couch ?? "",
        }).ToArray(),
        teams = l.Team == 2
            ? Pairings(l).Select(p => new
            {
                primary = p.Primary?.SteamId ?? "",
                second = p.Couch ? "" : p.Second?.SteamId ?? "",
                guest = p.Couch ? p.Primary!.Couch : "",
                pair = p.Couch || (p.Primary is not null && p.Second is not null && InParty(p.Primary, p.Second)),
            }).ToArray()
            : null,
        rules = RulesOf(l).ToJson(),
    });

    private static object Error(string code, string message) => new { op = "error", code, message, queue = "grand" };

    private string NewId() => $"l-{++_next:D4}";

    // ── For the admin and the checks ──

    public object Snapshot()
    {
        lock (_gate)
        {
            var now = clock.GetUtcNow();
            return _lobbies.Select(l => new
            {
                id = l.Id,
                kind = l.Private ? "private" : "public",
                code = l.Code is null ? "" : GrandCodes.Show(l.Code),
                state = l.State == State.Open ? "open" : "starting",
                build = l.Build,
                grade = RulesOf(l).Grade,
                match = l.MatchId,
                busy = l.Busy,
                seconds = (int)(now - l.Created).TotalSeconds,
                members = l.Members.Select(m => new { steam_id = m.SteamId, persona = m.Name, ready = m.Ready, connected = m.Client is not null }).ToArray(),
            }).ToList();
        }
    }

    /// <summary>Whether there is nothing to tick: no lobby, and no ride being repeated.</summary>
    public bool Idle
    {
        get
        {
            lock (_gate)
            {
                return _lobbies.Count == 0 && _recent.Count == 0;
            }
        }
    }
}
