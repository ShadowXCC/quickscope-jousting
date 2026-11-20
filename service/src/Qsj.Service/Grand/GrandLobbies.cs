using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Extensions.Options;
using Qsj.Service.Queue;
using Qsj.Service.Servers;

namespace Qsj.Service.Grand;

/// <summary>A Grand Tourney the lobby started (M27): who rides, as entrants in join order, and the draw's seed and rules.</summary>
public sealed record GrandSpec(string Origin, IReadOnlyList<string> Accounts, IReadOnlyList<string> Names,
    IReadOnlyDictionary<string, string> Tiers, Dictionary<string, object> Config, int Seed);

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
    /// <summary>Decided at planning: "8 entrants only".</summary>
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
    }

    private sealed class Lobby
    {
        public required string Id { get; init; }
        public required bool Private { get; init; }
        public string? Code { get; init; }
        public required string Build { get; init; }
        public string Leader { get; set; } = "";
        public List<Member> Members { get; } = [];
        public GrandRules Rules { get; set; } = new();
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

    /// <summary>FIND A TOURNEY: the oldest open public lobby of this build with room, or a new one.</summary>
    public async Task FindAsync(string steamId, string persona, string build, IQueueClient client, CancellationToken ct)
    {
        if (await RefusalAsync(steamId, build, client, ct) is not { } profile)
        {
            return;
        }
        queues.Leave(steamId, []);
        lock (_gate)
        {
            if (Rejoin(steamId, client))
            {
                return;
            }
            var now = clock.GetUtcNow();
            var lobby = _lobbies.Where(l => !l.Private && l.State == State.Open && l.Build == build && l.Members.Count < _o.MaxPeople)
                .OrderBy(l => l.Created).FirstOrDefault();
            if (lobby is null)
            {
                lobby = new Lobby { Id = NewId(), Private = false, Build = build, Created = now };
                _lobbies.Add(lobby);
                log.LogInformation("Public lobby {Lobby} opened", lobby.Id);
            }
            Add(lobby, steamId, persona, profile, client, now);
        }
    }

    /// <summary>OPEN A LOBBY: a private lobby, with a code, led by whoever opened it.</summary>
    public async Task OpenAsync(string steamId, string persona, string build, IQueueClient client, CancellationToken ct)
    {
        if (await RefusalAsync(steamId, build, client, ct) is not { } profile)
        {
            return;
        }
        queues.Leave(steamId, []);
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
            _lobbies.Add(lobby);
            log.LogInformation("Private lobby {Lobby} opened by {SteamId}", lobby.Id, steamId);
            Add(lobby, steamId, persona, profile, client, now);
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
        if (await RefusalAsync(steamId, build, client, ct) is not { } profile)
        {
            return;
        }
        queues.Leave(steamId, []);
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
            if (lobby.Members.Count >= _o.MaxPeople)
            {
                client.Send(Error("full", "That lobby is full."));
                return;
            }
            if (lobby.Build != build)
            {
                client.Send(Error("build", queues.BuildRefusal(build) ?? "Update the game."));
                return;
            }
            Add(lobby, steamId, persona, profile, client, clock.GetUtcNow());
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
            l.Rules = l.Rules.With(rules);
            if (l.Rules == was)
            {
                return;
            }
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
            Remove(l, them, "kicked", "Removed from the lobby.");
        }
    }

    public void Leave(string steamId)
    {
        lock (_gate)
        {
            var (l, m) = Find(steamId);
            if (m is not null)
            {
                Remove(l!, m, "left", "");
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
            Remove(l, m, "lost", "");
        }
        if (!l.Private)
        {
            foreach (var m in l.Members.Where(m => Deadline(l, m) is { } d && now >= d).ToList())
            {
                log.LogInformation("{SteamId} was not ready in time in {Lobby}", m.SteamId, l.Id);
                Remove(l, m, "unready", "Removed: not ready in time.");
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
        l.Spec = new GrandSpec(l.Private ? "private" : "public", l.Members.Select(m => m.SteamId).ToList(),
            l.Members.Select(m => m.Name).ToList(), l.Members.ToDictionary(m => m.SteamId, m => m.Profile.FillTier),
            rules.ToConfig(l.Members.Count), seed);
        log.LogInformation("Lobby {Lobby} starts: {People} people, {Grade}, seed {Seed}", l.Id, l.Members.Count, rules.Grade, seed);
        var draw = new
        {
            op = "grand_draw",
            lobby = l.Id,
            seed,
            config = l.Spec.Config,
            entrants = l.Members.Select(m => new { account = m.SteamId, name = m.Name }).ToArray(),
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

    private void Add(Lobby l, string steamId, string persona, QueueProfile profile, IQueueClient client, DateTimeOffset now)
    {
        var name = persona != "" ? persona : profile.Persona != "" ? profile.Persona : Auth.Personas.Fallback(steamId);
        l.Members.Add(new Member { SteamId = steamId, Name = name.Length > 30 ? name[..30] : name, Profile = profile, Joined = now, Client = client });
        log.LogInformation("{SteamId} joins {Kind} lobby {Lobby} ({Count}/{Max})", steamId, l.Private ? "private" : "public", l.Id,
            l.Members.Count, _o.MaxPeople);
        TellAll(l);
    }

    private void Remove(Lobby l, Member m, string why, string line)
    {
        l.Members.Remove(m);
        if (why != "left")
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

    private GrandRules RulesOf(Lobby l) => l.Private ? l.Rules : GrandRules.Public(GrandRules.GradeFor(l.Members.Select(m => m.Profile.Standing)));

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
        now = clock.GetUtcNow().ToUnixTimeMilliseconds(),
        members = l.Members.Select(m => new
        {
            steam_id = m.SteamId,
            name = m.Name,
            ready = m.Ready,
            standing = m.Profile.Standing.Label,
            leader = l.Private && l.Leader == m.SteamId,
            you = ReferenceEquals(m, me),
            deadline = Deadline(l, m)?.ToUnixTimeMilliseconds() ?? 0,
        }).ToArray(),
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
