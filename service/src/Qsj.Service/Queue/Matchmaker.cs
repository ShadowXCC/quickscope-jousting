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
public sealed record QueueProfile(string Persona, Skill Skill, int Games, Standing Standing, string FillTier, string? BanReason);

/// <summary>A pair the matchmaker found, as the server is asked for it.</summary>
public sealed record FoundSpec(string Mode, IReadOnlyList<string> Accounts, IReadOnlyDictionary<string, string> FillTiers);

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
public sealed class Matchmaker(IMatchHost host, IOptions<QueueOptions> options, IOptions<GameOptions> game, TimeProvider clock,
    ILogger<Matchmaker> log)
{
    public static readonly string[] Queues = ["casual", "ranked"];

    private readonly object _gate = new();
    private readonly QueueOptions _o = options.Value;
    private readonly Dictionary<string, Seeker> _seekers = [];
    private readonly List<Found> _found = [];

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
    }

    private sealed class Found
    {
        public required string Id { get; init; }
        public required string Mode { get; init; }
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
                // The Grand Tourney's switch too (M27), for its page.
                queues = switches.Where(q => Queues.Contains(q.Key) || q.Key == "grand")
                    .ToDictionary(q => q.Key, q => new { open = q.Value.Open, message = q.Value.Message }),
            });
            Status(s, Counts());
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
                if (!s.Waiting && s.Pending is null)
                {
                    _seekers.Remove(steamId);
                }
            }
        }
    }

    // ── What a player asks ──

    public async Task JoinAsync(string steamId, IEnumerable<string> queues, CancellationToken ct)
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
                if (!switches.TryGetValue(q, out var sw) || !sw.Open)
                {
                    s.Client.Send(Error("closed", sw?.Message is { Length: > 0 } m ? m : SettingsStore.ClosedLine, q));
                    return;
                }
            }
            if (s.Queues.Count == 0)
            {
                s.Since = clock.GetUtcNow();
            }
            s.Queues.UnionWith(asked);
            log.LogInformation("{SteamId} queues for {Queues}", steamId, string.Join("+", s.Queues.Order()));
            Status(s, Counts());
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
            if (named.Count == 0)
            {
                s.Queues.Clear();
            }
            else
            {
                s.Queues.ExceptWith(named);
            }
            if (s.Client is not null)
            {
                Status(s, Counts());
            }
            else if (!s.Waiting && s.Pending is null)
            {
                _seekers.Remove(steamId);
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
            // Gone too long: their place goes.
            foreach (var s in _seekers.Values.Where(s => s.Client is null && s.Pending is null && s.LostAt is { } at
                && (now - at).TotalSeconds >= _o.GraceSec).ToList())
            {
                log.LogInformation("{SteamId} left the queue: connection lost", s.SteamId);
                _seekers.Remove(s.SteamId);
            }
            // A queue closed while they waited.
            if (switches is not null)
            {
                foreach (var s in _seekers.Values.Where(s => s.Waiting))
                {
                    var closed = s.Queues.Where(q => !switches.TryGetValue(q, out var sw) || !sw.Open).ToList();
                    if (closed.Count == 0)
                    {
                        continue;
                    }
                    s.Queues.ExceptWith(closed);
                    var sw0 = switches.GetValueOrDefault(closed[0]);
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
                s.Client?.Send(new { op = "removed", why, message = why == "banned" ? "Banned." : "Removed from queue." });
                if (s.Client is null)
                {
                    _seekers.Remove(s.SteamId);
                }
                continue;
            }
            var (queues, since) = p.Restore[s.SteamId];
            s.Queues.UnionWith(queues);
            // The front: their wait, and with it their widened window, is kept.
            s.Since = since;
            var line = why == "server" ? "Server failed. Back in queue." : "Opponent didn't accept. Back in queue.";
            s.Client?.Send(new { op = "requeued", why, message = line, queues = s.Queues.Order().ToArray() });
        }
        log.LogInformation("{Found} failed: {Why}", p.Id, why);
    }

    /// <summary>Ranked first (the closest mu in the wider of the two windows), then casual, first come first served.</summary>
    private void Pair(DateTimeOffset now, List<Found> starts)
    {
        var free = _seekers.Values.Where(s => s.Waiting && s.Client is not null).OrderBy(s => s.Since).ThenBy(s => s.SteamId, StringComparer.Ordinal).ToList();
        var taken = new HashSet<string>();
        var ranked = free.Where(s => s.Queues.Contains("ranked")).ToList();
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
        var casual = free.Where(s => !taken.Contains(s.SteamId) && s.Queues.Contains("casual")).ToList();
        for (var i = 0; i + 1 < casual.Count; i += 2)
        {
            starts.Add(Make("casual", [casual[i], casual[i + 1]], now));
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
        var p = new Found
        {
            Id = $"f-{Interlocked.Increment(ref _next)}",
            Mode = mode,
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
        log.LogInformation("{Found}: {Mode} {A} vs {B}", p.Id, mode, pair[0].SteamId, pair[1].SteamId);
        return p;
    }

    private object FoundMessage(Found p, Seeker s) => new
    {
        op = "found",
        id = p.Id,
        mode = p.Mode,
        seconds = Math.Max(0, (int)Math.Ceiling((p.Deadline - clock.GetUtcNow()).TotalSeconds)),
        count = p.Accepted.Count,
        of = p.Players.Count,
        you = p.Accepted.Contains(s.SteamId),
        busy = p.Busy,
    };

    // ── The server, outside the lock ──

    private async Task StartServerAsync(Found p, CancellationToken ct)
    {
        FoundSpec spec;
        lock (_gate)
        {
            spec = new FoundSpec(p.Mode, p.Players.Select(s => s.SteamId).ToList(), p.Players.ToDictionary(s => s.SteamId, s => s.Profile.FillTier));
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
                }).ToList(),
                found = _found.Select(p => new
                {
                    id = p.Id,
                    mode = p.Mode,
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
                return _seekers.Count == 0 && _found.Count == 0;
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
