using System.Text.Json;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.Time.Testing;
using Qsj.Service.Queue;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

namespace Qsj.Service.Tests;

/// <summary>The queues (M26), with a fake fleet and clients that write down what they are told.</summary>
public sealed class MatchmakerTests
{
    private const string Build = "0.26.0";
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    private sealed class Client : IQueueClient
    {
        public List<JsonElement> Said { get; } = [];
        public string? ClosedWhy { get; private set; }

        public void Send(object message) =>
            Said.Add(JsonSerializer.SerializeToElement(message, new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower }));

        public void Close(string why, string line)
        {
            ClosedWhy = why;
            Send(new { op = "closed", why, message = line });
        }

        public IEnumerable<JsonElement> Ops(string op) => Said.Where(m => m.GetProperty("op").GetString() == op);
        public JsonElement Last(string op) => Ops(op).Last();
        public bool Heard(string op) => Ops(op).Any();
    }

    private sealed class Host : IMatchHost
    {
        public Dictionary<string, QueueProfile> Profiles { get; } = [];
        public Dictionary<string, QueueSwitch> Switches { get; } = new() { ["casual"] = new(true, ""), ["ranked"] = new(true, ""), ["grand"] = new(false, "Not open yet.") };
        public List<FoundSpec> Started { get; } = [];
        public List<(string Match, string Cause)> Cancelled { get; } = [];
        public HashSet<string> Ready { get; } = [];
        public int BusyFor { get; set; }

        public Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct) =>
            Task.FromResult(Profiles.GetValueOrDefault(steamId) ?? Profile(25, 0));

        public Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct) =>
            Task.FromResult<IReadOnlyDictionary<string, QueueSwitch>>(new Dictionary<string, QueueSwitch>(Switches));

        public Task<string> StartAsync(FoundSpec spec, CancellationToken ct)
        {
            if (BusyFor > 0)
            {
                BusyFor--;
                throw new FleetException("busy", "Servers busy.");
            }
            Started.Add(spec);
            return Task.FromResult($"m-{Started.Count:D10}");
        }

        public Task CancelAsync(string matchId, string cause, CancellationToken ct)
        {
            Cancelled.Add((matchId, cause));
            return Task.CompletedTask;
        }

        public Task<ServerReady?> ReadyAsync(string matchId, CancellationToken ct)
        {
            if (!Ready.Contains(matchId))
            {
                return Task.FromResult<ServerReady?>(null);
            }
            var spec = Started[int.Parse(matchId[2..]) - 1];
            return Task.FromResult<ServerReady?>(new ServerReady(matchId, "10.0.0.9:47910", spec.Accounts.ToDictionary(a => a, a => "ticket-for-" + a)));
        }

        public static QueueProfile Profile(double mu, int games, string? ban = null)
        {
            var skill = new Skill(mu, games >= 5 ? 2 : 8);
            var s = Ladder.Place(skill, games);
            return new QueueProfile("P" + mu, skill, games, s, Ladder.FillTier(s), ban);
        }
    }

    private readonly FakeTimeProvider _clock = new(DateTimeOffset.FromUnixTimeSeconds(1_800_000_000));
    private readonly Host _host = new();
    private readonly Matchmaker _mm;

    public MatchmakerTests()
    {
        _mm = new Matchmaker(_host, Options.Create(new QueueOptions()), Options.Create(new GameOptions { Build = Build }), _clock,
            NullLogger<Matchmaker>.Instance);
    }

    private async Task<Client> Join(string id, params string[] queues)
    {
        var c = new Client();
        await _mm.AttachAsync(id, "P" + id, Build, c, Ct);
        if (queues.Length > 0)
        {
            await _mm.JoinAsync(id, queues, Ct);
        }
        return c;
    }

    private async Task Tick(double seconds = 0.5)
    {
        _clock.Advance(TimeSpan.FromSeconds(seconds));
        await _mm.TickAsync(Ct);
    }

    [Fact]
    public async Task Casual_pairs_first_come_first_served_and_starts_a_server_at_once()
    {
        var a = await Join("1", "casual");
        _clock.Advance(TimeSpan.FromSeconds(1));
        var b = await Join("2", "casual");
        _clock.Advance(TimeSpan.FromSeconds(1));
        var c = await Join("3", "casual");
        await Tick();
        Assert.True(a.Heard("found") && b.Heard("found"));
        Assert.False(c.Heard("found"));
        Assert.Equal("casual", a.Last("found").GetProperty("mode").GetString());
        Assert.Equal(15, a.Last("found").GetProperty("seconds").GetInt32());
        // The server is asked for during the prompt, not after it.
        Assert.Single(_host.Started);
        Assert.Equal(["1", "2"], _host.Started[0].Accounts.Order());
        Assert.Equal("knight", _host.Started[0].FillTiers["1"]);
    }

    [Fact]
    public async Task Both_accept_and_each_gets_the_address_and_their_own_ticket_once_the_server_listens()
    {
        var a = await Join("1", "ranked");
        var b = await Join("2", "ranked");
        await Tick();
        _mm.Accept("1");
        Assert.Equal(1, b.Last("accepted").GetProperty("count").GetInt32());
        _mm.Accept("2");
        await Tick();
        Assert.False(a.Heard("ready"));
        _host.Ready.Add("m-0000000001");
        await Tick(1);
        Assert.Equal("10.0.0.9:47910", a.Last("ready").GetProperty("address").GetString());
        Assert.Equal("ticket-for-1", a.Last("ready").GetProperty("ticket").GetString());
        Assert.Equal("ticket-for-2", b.Last("ready").GetProperty("ticket").GetString());
        Assert.Equal("ranked", b.Last("ready").GetProperty("mode").GetString());
        // A reconnect in the handover hears it again; one after a match does not.
        var again = new Client();
        await _mm.AttachAsync("2", "P2", Build, again, Ct);
        Assert.Equal("ticket-for-2", again.Last("ready").GetProperty("ticket").GetString());
        await Tick(60);
        var later = new Client();
        await _mm.AttachAsync("2", "P2", Build, later, Ct);
        Assert.False(later.Heard("ready"));
    }

    [Fact]
    public async Task A_decline_takes_the_decliner_out_and_puts_the_other_back_at_the_front()
    {
        var a = await Join("1", "casual");
        _clock.Advance(TimeSpan.FromSeconds(30));
        var b = await Join("2", "casual");
        await Tick();
        _mm.Accept("1");
        _mm.Decline("2");
        Assert.Equal("Removed from queue.", b.Last("removed").GetProperty("message").GetString());
        Assert.Equal("Opponent didn't accept. Back in queue.", a.Last("requeued").GetProperty("message").GetString());
        await Tick();
        Assert.Equal([("m-0000000001", "not accepted")], _host.Cancelled);
        // No cooldown (settled at Start M26): the decliner may queue again at once.
        await _mm.JoinAsync("2", ["casual"], Ct);
        var c = await Join("3", "casual");
        await Tick();
        // The one put back kept their wait, so they are first in line, and pair before the newcomers.
        Assert.Equal(2, a.Ops("found").Count());
        Assert.Equal(2, _host.Started.Count);
        Assert.Contains("1", _host.Started[1].Accounts);
        Assert.False(c.Heard("found"));
    }

    [Fact]
    public async Task A_prompt_nobody_answers_takes_both_out_after_fifteen_seconds()
    {
        var a = await Join("1", "casual");
        var b = await Join("2", "casual");
        await Tick();
        _mm.Accept("1");
        await Tick(14);
        Assert.False(b.Heard("removed"));
        await Tick(1.5);
        Assert.Equal("timeout", b.Last("removed").GetProperty("why").GetString());
        Assert.True(a.Heard("requeued"));
        Assert.Single(_host.Cancelled);
    }

    [Fact]
    public async Task Ranked_pairs_the_closest_and_waits_for_a_wide_gap_until_the_window_opens()
    {
        _host.Profiles["1"] = Host.Profile(25, 20);
        _host.Profiles["2"] = Host.Profile(37, 20);
        _host.Profiles["3"] = Host.Profile(26.5, 20);
        _host.Profiles["4"] = Host.Profile(45, 20);
        var a = await Join("1", "ranked");
        var b = await Join("2", "ranked");
        var c = await Join("3", "ranked");
        await Tick();
        Assert.True(a.Heard("found") && c.Heard("found"));
        var d = await Join("4", "ranked");
        // 37 against 45 is a gap of 8: the window is 3, then 6 at 15 s, 10 at 30 s.
        await Tick(14);
        Assert.False(b.Heard("found"));
        await Tick(1);
        Assert.False(b.Heard("found"));
        await Tick(15);
        Assert.True(b.Heard("found") && d.Heard("found"));
        Assert.Equal(double.MaxValue, _mm.Window(TimeSpan.FromSeconds(60)));
    }

    [Fact]
    public async Task Both_queues_at_once_and_the_first_found_takes_them_out_of_the_other()
    {
        var a = await Join("1", "casual", "ranked");
        Assert.Equal(["casual", "ranked"], a.Last("status").GetProperty("queued").EnumerateArray().Select(x => x.GetString()));
        var b = await Join("2", "ranked");
        var c = await Join("3", "casual");
        await Tick();
        // Ranked pairs first.
        Assert.Equal("ranked", a.Last("found").GetProperty("mode").GetString());
        Assert.False(c.Heard("found"));
        Assert.Equal(0, c.Last("status").GetProperty("searching").GetProperty("ranked").GetInt32());
        // Turned down: back in both.
        _mm.Decline("2");
        Assert.Equal(["casual", "ranked"], a.Last("requeued").GetProperty("queues").EnumerateArray().Select(x => x.GetString()));
        await Tick();
        Assert.Equal("casual", a.Last("found").GetProperty("mode").GetString());
    }

    [Fact]
    public async Task Servers_busy_says_so_and_tries_again()
    {
        _host.BusyFor = 2;
        var a = await Join("1", "casual");
        await Join("2", "casual");
        await Tick();
        Assert.Equal("Servers busy. Waiting...", a.Last("busy").GetProperty("message").GetString());
        Assert.Empty(_host.Started);
        await Tick(2);
        Assert.Empty(_host.Started);
        await Tick(5);
        await Tick(5);
        Assert.Single(_host.Started);
    }

    [Fact]
    public async Task Only_the_servers_build_queues()
    {
        var old = new Client();
        await _mm.AttachAsync("1", "P1", "0.25.0", old, Ct);
        Assert.False(old.Last("hello").GetProperty("can_queue").GetBoolean());
        Assert.Equal("Update the game.", old.Last("hello").GetProperty("why").GetString());
        await _mm.JoinAsync("1", ["casual"], Ct);
        Assert.Equal("build", old.Last("error").GetProperty("code").GetString());
        Assert.Equal("Servers are on 0.26.0.", _mm.BuildRefusal("0.27.1"));
        Assert.Equal("Update the game.", _mm.BuildRefusal("nonsense"));
    }

    [Fact]
    public async Task A_closed_queue_refuses_and_closing_one_sends_its_waiters_away()
    {
        _host.Switches["ranked"] = new(false, "Ranked rests tonight.");
        var a = await Join("1", "ranked");
        Assert.Equal("Ranked rests tonight.", a.Last("error").GetProperty("message").GetString());
        await _mm.JoinAsync("1", ["casual"], Ct);
        _host.Switches["casual"] = new(false, "");
        await Tick();
        Assert.Equal("closed", a.Last("removed").GetProperty("why").GetString());
        Assert.Equal("Not open yet.", a.Last("removed").GetProperty("message").GetString());
    }

    [Fact]
    public async Task A_ban_kicks_and_a_banned_account_cannot_connect()
    {
        var a = await Join("1", "casual");
        _mm.Kick("1", "Cheating.");
        Assert.Equal("banned", a.ClosedWhy);
        Assert.Equal("Banned. Cheating.", a.Last("closed").GetProperty("message").GetString());
        _host.Profiles["2"] = Host.Profile(25, 0, ban: "Abuse.");
        var b = new Client();
        await _mm.AttachAsync("2", "P2", Build, b, Ct);
        Assert.Equal("banned", b.ClosedWhy);
    }

    [Fact]
    public async Task A_second_connection_takes_over_and_a_lost_one_keeps_its_place_for_a_grace()
    {
        var first = await Join("1", "casual");
        var second = new Client();
        await _mm.AttachAsync("1", "P1", Build, second, Ct);
        Assert.Equal("elsewhere", first.ClosedWhy);
        Assert.Equal(["casual"], second.Last("status").GetProperty("queued").EnumerateArray().Select(x => x.GetString()));
        _mm.Detach("1", second);
        await Tick(19);
        var back = new Client();
        await _mm.AttachAsync("1", "P1", Build, back, Ct);
        Assert.Equal(["casual"], back.Last("status").GetProperty("queued").EnumerateArray().Select(x => x.GetString()));
        _mm.Detach("1", back);
        await Tick(21);
        var late = new Client();
        await _mm.AttachAsync("1", "P1", Build, late, Ct);
        Assert.Empty(late.Last("status").GetProperty("queued").EnumerateArray());
    }

    [Fact]
    public async Task A_reconnect_mid_prompt_hears_the_prompt_again()
    {
        await Join("1", "casual");
        var b = await Join("2", "casual");
        await Tick();
        _mm.Detach("2", b);
        await Tick(3);
        var back = new Client();
        await _mm.AttachAsync("2", "P2", Build, back, Ct);
        Assert.Equal(12, back.Last("found").GetProperty("seconds").GetInt32());
    }

    [Fact]
    public async Task An_idle_service_never_reads_its_settings()
    {
        var counting = new CountingHost(_host);
        var mm = new Matchmaker(counting, Options.Create(new QueueOptions()), Options.Create(new GameOptions { Build = Build }), _clock,
            NullLogger<Matchmaker>.Instance);
        await mm.TickAsync(Ct);
        await mm.TickAsync(Ct);
        Assert.Equal(0, counting.Reads);
        Assert.True(mm.Idle);
    }

    private sealed class CountingHost(IMatchHost inner) : IMatchHost
    {
        public int Reads { get; private set; }
        public Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct) => inner.ProfileAsync(steamId, ct);

        public Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct)
        {
            Reads++;
            return inner.SwitchesAsync(ct);
        }

        public Task<string> StartAsync(FoundSpec spec, CancellationToken ct) => inner.StartAsync(spec, ct);
        public Task CancelAsync(string matchId, string cause, CancellationToken ct) => inner.CancelAsync(matchId, cause, ct);
        public Task<ServerReady?> ReadyAsync(string matchId, CancellationToken ct) => inner.ReadyAsync(matchId, ct);
    }
}
