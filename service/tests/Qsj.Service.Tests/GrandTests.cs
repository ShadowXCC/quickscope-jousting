using System.Text.Json;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.Time.Testing;
using Qsj.Service.Grand;
using Qsj.Service.Queue;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

namespace Qsj.Service.Tests;

/// <summary>The Grand Tourney's lobbies (M27), with a fake fleet and clients that write down what they are told.</summary>
public sealed class GrandTests
{
    private const string Build = "0.27.0";
    private static CancellationToken Ct => TestContext.Current.CancellationToken;
    private static readonly JsonSerializerOptions Snake = new() { PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower };

    private sealed class Client : IQueueClient
    {
        public List<JsonElement> Said { get; } = [];

        public void Send(object message) => Said.Add(JsonSerializer.SerializeToElement(message, Snake));

        public void Close(string why, string line) => Send(new { op = "closed", why, message = line });

        public IEnumerable<JsonElement> Ops(string op) => Said.Where(m => m.GetProperty("op").GetString() == op);
        public JsonElement Last(string op) => Ops(op).Last();
        public bool Heard(string op) => Ops(op).Any();
    }

    private sealed class Host : IGrandHost, IMatchHost
    {
        public Dictionary<string, QueueProfile> Profiles { get; } = [];
        public Dictionary<string, QueueSwitch> Switches { get; } = new() { ["casual"] = new(true, ""), ["ranked"] = new(true, ""), ["grand"] = new(true, "") };
        public List<GrandSpec> Started { get; } = [];
        public List<string> Cancelled { get; } = [];
        public HashSet<string> Ready { get; } = [];
        public int BusyFor { get; set; }

        public Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct) =>
            Task.FromResult(Profiles.GetValueOrDefault(steamId) ?? Profile(""));

        public Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct) =>
            Task.FromResult<IReadOnlyDictionary<string, QueueSwitch>>(new Dictionary<string, QueueSwitch>(Switches));

        public Task<string> StartGrandAsync(GrandSpec spec, CancellationToken ct)
        {
            if (BusyFor > 0)
            {
                BusyFor--;
                throw new FleetException("busy", "Servers busy.");
            }
            Started.Add(spec);
            return Task.FromResult($"m-{Started.Count:D10}");
        }

        public Task<string> StartAsync(FoundSpec spec, CancellationToken ct) => throw new NotSupportedException();

        public Task CancelAsync(string matchId, string cause, CancellationToken ct)
        {
            Cancelled.Add(matchId);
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

        /// <summary>A player at <paramref name="tier"/> ("" for unranked).</summary>
        public static QueueProfile Profile(string tier, string? ban = null)
        {
            var s = tier == "" ? new Standing("", 0, -1, 0) : new Standing(tier, tier == "champion" ? 0 : 2, 0, 5);
            return new QueueProfile("P", OpenSkill.Fresh, tier == "" ? 0 : 20, s, Ladder.FillTier(s), ban);
        }
    }

    private readonly FakeTimeProvider _clock = new(DateTimeOffset.FromUnixTimeSeconds(1_800_000_000));
    private readonly Host _host = new();
    private readonly Matchmaker _mm;
    private readonly GrandLobbies _lobbies;

    public GrandTests()
    {
        _mm = new Matchmaker(_host, Options.Create(new QueueOptions()), Options.Create(new GameOptions { Build = Build }), _clock,
            NullLogger<Matchmaker>.Instance);
        _lobbies = new GrandLobbies(_host, _mm, Options.Create(new GrandOptions()), _clock, NullLogger<GrandLobbies>.Instance);
        _mm.InLobby = _lobbies.Has;
    }

    private async Task<Client> Find(string id, string build = Build)
    {
        var c = new Client();
        await _mm.AttachAsync(id, "P" + id, build, c, Ct);
        await _lobbies.FindAsync(id, "P" + id, build, c, Ct);
        return c;
    }

    private async Task Tick(double seconds = 0.5)
    {
        _clock.Advance(TimeSpan.FromSeconds(seconds));
        await _lobbies.TickAsync(Ct);
    }

    private static string[] Members(Client c) =>
        c.Last("grand_lobby").GetProperty("members").EnumerateArray().Select(m => m.GetProperty("steam_id").GetString()!).ToArray();

    [Fact]
    public async Task Find_fills_one_public_lobby_to_eight_then_opens_another()
    {
        var clients = new List<Client>();
        for (var i = 1; i <= 9; i++)
        {
            clients.Add(await Find(i.ToString()));
            _clock.Advance(TimeSpan.FromSeconds(1));
        }
        Assert.Equal(8, Members(clients[0]).Length);
        Assert.Equal("public", clients[0].Last("grand_lobby").GetProperty("kind").GetString());
        Assert.Equal(["9"], Members(clients[8]));
        Assert.NotEqual(clients[0].Last("grand_lobby").GetProperty("id").GetString(), clients[8].Last("grand_lobby").GetProperty("id").GetString());
    }

    [Fact]
    public async Task Everyone_ready_starts_the_draw_at_once_and_rides_when_the_server_says_so()
    {
        var a = await Find("1");
        var b = await Find("2");
        _lobbies.Ready("1", true);
        await Tick();
        Assert.False(a.Heard("grand_draw"));
        _lobbies.Ready("2", true);
        await Tick();
        // The draw, at once, to both: the same seed, both as entrants in join order, the public rules.
        var draw = a.Last("grand_draw");
        Assert.Equal(draw.GetProperty("seed").GetInt32(), b.Last("grand_draw").GetProperty("seed").GetInt32());
        Assert.Equal(["1", "2"], draw.GetProperty("entrants").EnumerateArray().Select(e => e.GetProperty("account").GetString()).ToArray());
        var config = draw.GetProperty("config");
        Assert.Equal(2, config.GetProperty("online").GetInt32());
        Assert.True(config.GetProperty("final_bo5").GetBoolean());
        Assert.False(config.GetProperty("third").GetBoolean());
        Assert.Equal("county", config.GetProperty("grade").GetString());
        // A server asked for on the next tick; nobody rides until it says it listens.
        await Tick();
        Assert.Single(_host.Started);
        Assert.Equal(["1", "2"], _host.Started[0].Accounts);
        await Tick(2);
        Assert.False(a.Heard("grand_ride"));
        _host.Ready.Add("m-0000000001");
        await Tick(2);
        Assert.Equal("ticket-for-1", a.Last("grand_ride").GetProperty("ticket").GetString());
        Assert.Equal("ticket-for-2", b.Last("grand_ride").GetProperty("ticket").GetString());
        Assert.Equal("10.0.0.9:47910", a.Last("grand_ride").GetProperty("address").GetString());
        // The lobby is gone; a reconnect in the handover hears the ride again.
        Assert.False(_lobbies.Has("1"));
        var again = new Client();
        _lobbies.Attach("1", again);
        Assert.True(again.Heard("grand_ride"));
    }

    [Fact]
    public async Task One_person_ready_alone_waits_for_somebody()
    {
        var a = await Find("1");
        _lobbies.Ready("1", true);
        await Tick(120);
        Assert.False(a.Heard("grand_draw"));
        Assert.True(_lobbies.Has("1"));
    }

    [Fact]
    public async Task Public_removes_anyone_unready_60_s_after_the_rest_and_then_starts()
    {
        var a = await Find("1");
        var b = await Find("2");
        var c = await Find("3");
        _lobbies.Ready("1", true);
        _clock.Advance(TimeSpan.FromSeconds(10));
        _lobbies.Ready("2", true);
        // The straggler's deadline is 60 s after the last of the rest readied, and they are told when.
        var mine = c.Last("grand_lobby").GetProperty("members").EnumerateArray().First(m => m.GetProperty("you").GetBoolean());
        Assert.Equal(_clock.GetUtcNow().AddSeconds(60).ToUnixTimeMilliseconds(), mine.GetProperty("deadline").GetInt64());
        await Tick(59);
        Assert.True(_lobbies.Has("3"));
        await Tick(1.5);
        Assert.False(_lobbies.Has("3"));
        Assert.Equal("Removed: not ready in time.", c.Last("grand_left").GetProperty("message").GetString());
        // Two left, both ready: the draw.
        await Tick();
        Assert.True(a.Heard("grand_draw"));
        Assert.True(b.Heard("grand_draw"));
        Assert.False(c.Heard("grand_draw"));
    }

    [Fact]
    public async Task Private_takes_a_code_never_removes_the_unready_and_the_leader_sets_the_rules()
    {
        var leader = new Client();
        await _lobbies.OpenAsync("1", "Ann", Build, leader, Ct);
        var lobby = leader.Last("grand_lobby");
        Assert.Equal("private", lobby.GetProperty("kind").GetString());
        Assert.True(lobby.GetProperty("lead").GetBoolean());
        var code = lobby.GetProperty("code").GetString()!;
        Assert.Matches("^[0-9A-Z]{4}-[0-9A-Z]{4}$", code);

        var bo = new Client();
        await _lobbies.JoinAsync("2", "Bo", Build, code.ToLowerInvariant().Replace("-", " "), bo, Ct);
        Assert.Equal(["1", "2"], Members(bo));
        Assert.False(bo.Last("grand_lobby").GetProperty("lead").GetBoolean());

        // A typo, and a code nobody holds.
        var cy = new Client();
        var typo = code[..8] + (code[8] == '0' ? '1' : '0');
        await _lobbies.JoinAsync("3", "Cy", Build, typo, cy, Ct);
        Assert.Equal("That code has a typo.", cy.Last("error").GetProperty("message").GetString());

        // Only the leader sets the rules, and a change unreadies everybody.
        _lobbies.Ready("2", true);
        _lobbies.Rules("2", JsonDocument.Parse("""{"grade":"kings"}""").RootElement);
        Assert.Equal("county", bo.Last("grand_lobby").GetProperty("rules").GetProperty("grade").GetString());
        _lobbies.Rules("1", JsonDocument.Parse("""{"grade":"kings","third":true,"weather":"storm","rounds":99,"ammo":7}""").RootElement);
        var rules = bo.Last("grand_lobby").GetProperty("rules");
        Assert.Equal("kings", rules.GetProperty("grade").GetString());
        Assert.True(rules.GetProperty("third").GetBoolean());
        Assert.Equal("storm", rules.GetProperty("weather").GetString());
        Assert.Equal(7, rules.GetProperty("rounds").GetInt32());
        Assert.Equal(0, rules.GetProperty("ammo").GetInt32());
        Assert.All(bo.Last("grand_lobby").GetProperty("members").EnumerateArray(), m => Assert.False(m.GetProperty("ready").GetBoolean()));

        // Unready for ever is fine in a private lobby.
        _lobbies.Ready("1", true);
        await Tick(300);
        Assert.True(_lobbies.Has("2"));
        _lobbies.Ready("2", true);
        await Tick();
        var draw = leader.Last("grand_draw").GetProperty("config");
        Assert.Equal("kings", draw.GetProperty("grade").GetString());
        Assert.True(draw.GetProperty("third").GetBoolean());
        // Started: nobody else comes in.
        await _lobbies.JoinAsync("3", "Cy", Build, code, cy, Ct);
        Assert.Equal("That lobby has started.", cy.Last("error").GetProperty("message").GetString());
    }

    [Fact]
    public async Task The_leader_shows_the_door_and_leaving_hands_the_lead_on()
    {
        var leader = new Client();
        await _lobbies.OpenAsync("1", "Ann", Build, leader, Ct);
        var code = leader.Last("grand_lobby").GetProperty("code").GetString()!;
        var bo = new Client();
        await _lobbies.JoinAsync("2", "Bo", Build, code, bo, Ct);
        var cy = new Client();
        await _lobbies.JoinAsync("3", "Cy", Build, code, cy, Ct);
        _lobbies.Kick("2", "3");
        Assert.True(_lobbies.Has("3"));
        _lobbies.Kick("1", "3");
        Assert.False(_lobbies.Has("3"));
        Assert.Equal("Removed from the lobby.", cy.Last("grand_left").GetProperty("message").GetString());
        _lobbies.Leave("1");
        Assert.True(bo.Last("grand_lobby").GetProperty("lead").GetBoolean());
    }

    [Fact]
    public async Task A_lobby_and_the_joust_queues_dont_mix()
    {
        var c = new Client();
        await _mm.AttachAsync("1", "P1", Build, c, Ct);
        await _mm.JoinAsync("1", ["casual"], Ct);
        Assert.Equal(["casual"], c.Last("status").GetProperty("queued").EnumerateArray().Select(q => q.GetString()).ToArray());
        await _lobbies.FindAsync("1", "P1", Build, c, Ct);
        Assert.Empty(c.Last("status").GetProperty("queued").EnumerateArray());
        await _mm.JoinAsync("1", ["casual"], Ct);
        Assert.Equal("Leave the lobby to queue.", c.Last("error").GetProperty("message").GetString());
    }

    [Fact]
    public async Task Closed_banned_and_another_build_are_refused()
    {
        _host.Switches["grand"] = new(false, "");
        var a = await Find("1");
        Assert.Equal("Not open yet.", a.Last("error").GetProperty("message").GetString());
        _host.Switches["grand"] = new(true, "");
        _host.Profiles["2"] = Host.Profile("", "spam");
        var b = new Client();
        await _lobbies.FindAsync("2", "P2", Build, b, Ct);
        Assert.Equal("Banned. spam", b.Last("error").GetProperty("message").GetString());
        var c = new Client();
        await _lobbies.FindAsync("3", "P3", "0.26.0", c, Ct);
        Assert.Equal("Update the game.", c.Last("error").GetProperty("message").GetString());
    }

    [Fact]
    public async Task A_dropped_connection_keeps_the_place_for_the_grace_then_loses_it()
    {
        var a = await Find("1");
        _lobbies.Detach("1", a);
        await Tick(15);
        Assert.True(_lobbies.Has("1"));
        var back = new Client();
        _lobbies.Attach("1", back);
        Assert.True(back.Heard("grand_lobby"));
        _lobbies.Detach("1", back);
        await Tick(21);
        Assert.False(_lobbies.Has("1"));
    }

    [Fact]
    public async Task Servers_busy_waits_and_a_server_that_never_comes_reopens_the_lobby()
    {
        _host.BusyFor = 1;
        var a = await Find("1");
        await Find("2");
        _lobbies.Ready("1", true);
        _lobbies.Ready("2", true);
        await Tick();
        await Tick();
        Assert.Equal("Servers busy. Waiting...", a.Last("grand_said").GetProperty("message").GetString());
        await Tick(5);
        Assert.Single(_host.Started);
        await Tick(240);
        Assert.Equal(["m-0000000001"], _host.Cancelled);
        Assert.Equal("Server failed. Back in the lobby.", a.Last("grand_said").GetProperty("message").GetString());
        Assert.Equal("open", a.Last("grand_lobby").GetProperty("state").GetString());
        Assert.All(a.Last("grand_lobby").GetProperty("members").EnumerateArray(), m => Assert.False(m.GetProperty("ready").GetBoolean()));
    }

    [Theory]
    [InlineData(new[] { "" }, "county")]
    [InlineData(new[] { "", "", "page" }, "county")]
    [InlineData(new[] { "page", "squire" }, "fair")]
    [InlineData(new[] { "page", "champion" }, "fair")]
    [InlineData(new[] { "banneret", "champion", "champion" }, "kings")]
    [InlineData(new[] { "banneret", "banneret", "knight", "champion" }, "royal")]
    [InlineData(new[] { "hedge_knight", "champion" }, "county")]
    public void A_public_grade_is_the_middle_persons_tier_the_unranked_as_knight(string[] tiers, string grade)
    {
        Assert.Equal(grade, GrandRules.GradeFor(tiers.Select(t => Host.Profile(t).Standing)));
    }

    [Fact]
    public async Task The_lobby_grade_follows_who_is_in_it()
    {
        _host.Profiles["1"] = Host.Profile("champion");
        _host.Profiles["2"] = Host.Profile("champion");
        var a = await Find("1");
        await Find("2");
        Assert.Equal("kings", a.Last("grand_lobby").GetProperty("rules").GetProperty("grade").GetString());
    }

    [Fact]
    public void A_code_reads_as_open_fields_and_catches_a_typo()
    {
        for (var i = 0; i < 500; i++)
        {
            var code = GrandCodes.New();
            Assert.True(GrandCodes.IsValid(code));
            Assert.Equal(code, GrandCodes.Normalize(GrandCodes.Show(code).ToLowerInvariant()));
            var swapped = code[..7] + GrandCodes.Alphabet[(GrandCodes.Alphabet.IndexOf(code[7]) + 1) % 32];
            Assert.False(GrandCodes.IsValid(swapped));
        }
        // The same check as scripts/online/lobby_code.gd: "7Q9W2MA" + its check, as the game writes it.
        Assert.True(GrandCodes.IsValid("7Q9W2MA" + GrandCodes.Check("7Q9W2MA")));
    }
}

/// <summary>The Grand Tourney's 2v2 brackets (M28, settled at Start M28): teams of duos, couch pairs and paired solos.</summary>
public sealed class GrandTeamTests
{
    private const string Build = "0.28.0";
    private static CancellationToken Ct => TestContext.Current.CancellationToken;
    private static readonly JsonSerializerOptions Snake = new() { PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower };

    private sealed class Client : IQueueClient
    {
        public List<JsonElement> Said { get; } = [];
        public void Send(object message) => Said.Add(JsonSerializer.SerializeToElement(message, Snake));
        public void Close(string why, string line) => Send(new { op = "closed", why, message = line });
        public JsonElement Last(string op) => Said.Last(m => m.GetProperty("op").GetString() == op);
        public bool Heard(string op) => Said.Any(m => m.GetProperty("op").GetString() == op);
    }

    private sealed class Host : IGrandHost, IMatchHost
    {
        public List<GrandSpec> Started { get; } = [];

        public Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct) =>
            Task.FromResult(new QueueProfile("P", OpenSkill.Fresh, 0, Ladder.Place(OpenSkill.Fresh, 0), "knight", null));

        public Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct) =>
            Task.FromResult<IReadOnlyDictionary<string, QueueSwitch>>(new Dictionary<string, QueueSwitch>
            {
                ["casual"] = new(true, ""), ["ranked"] = new(true, ""), ["grand"] = new(true, ""),
            });

        public Task<string> StartGrandAsync(GrandSpec spec, CancellationToken ct)
        {
            Started.Add(spec);
            return Task.FromResult($"m-{Started.Count:D10}");
        }

        public Task<string> StartAsync(FoundSpec spec, CancellationToken ct) => throw new NotSupportedException();
        public Task CancelAsync(string matchId, string cause, CancellationToken ct) => Task.CompletedTask;
        public Task<ServerReady?> ReadyAsync(string matchId, CancellationToken ct) => Task.FromResult<ServerReady?>(null);
    }

    private readonly FakeTimeProvider _clock = new(DateTimeOffset.FromUnixTimeSeconds(1_800_000_000));
    private readonly Host _host = new();
    private readonly Matchmaker _mm;
    private readonly GrandLobbies _lobbies;
    private readonly Dictionary<string, Client> _clients = [];

    public GrandTeamTests()
    {
        _mm = new Matchmaker(_host, Options.Create(new QueueOptions()), Options.Create(new GameOptions { Build = Build }), _clock,
            NullLogger<Matchmaker>.Instance);
        _lobbies = new GrandLobbies(_host, _mm, Options.Create(new GrandOptions()), _clock, NullLogger<GrandLobbies>.Instance);
        _mm.InLobby = _lobbies.Has;
    }

    private async Task<Client> Connect(string id)
    {
        var c = new Client();
        await _mm.AttachAsync(id, "P" + id, Build, c, Ct);
        _lobbies.Attach(id, c);
        _clients[id] = c;
        return c;
    }

    private async Task<Client> Find(string id, int team = 2, string role = "either")
    {
        var c = _clients.GetValueOrDefault(id) ?? await Connect(id);
        await _lobbies.FindAsync(id, "P" + id, Build, c, Ct, team);
        _lobbies.Role(id, role);
        return c;
    }

    private async Task Party(string a, string b)
    {
        var ca = await Connect(a);
        await Connect(b);
        _mm.PartyOpen(a);
        _mm.PartyJoin(b, ca.Last("party").GetProperty("code").GetString());
    }

    private static JsonElement[] Teams(Client c) => c.Last("grand_lobby").GetProperty("teams").EnumerateArray().ToArray();

    private async Task ReadyAll()
    {
        foreach (var id in _clients.Keys)
        {
            _lobbies.Ready(id, true);
        }
        // The draw on one tick, the server asked for on the next.
        for (var i = 0; i < 2; i++)
        {
            _clock.Advance(TimeSpan.FromSeconds(0.5));
            await _lobbies.TickAsync(Ct);
        }
    }

    [Fact]
    public async Task A_party_comes_in_as_one_team_and_never_into_a_1v1()
    {
        await Party("1", "2");
        var c = await Find("1", team: 1);
        Assert.Equal("A pair rides 2v2.", c.Last("error").GetProperty("message").GetString());
        await Find("2");
        var team = Assert.Single(Teams(c));
        Assert.Equal("1", team.GetProperty("primary").GetString());
        Assert.Equal("2", team.GetProperty("second").GetString());
        Assert.True(team.GetProperty("pair").GetBoolean());
        Assert.Equal(2, c.Last("grand_lobby").GetProperty("team").GetInt32());
        // One goes, both go.
        _lobbies.Leave("2");
        Assert.Equal("Your partner left the lobby.", c.Last("grand_left").GetProperty("message").GetString());
        Assert.False(_lobbies.Has("1"));
    }

    [Fact]
    public async Task Solos_pair_by_role_then_in_order_and_an_odd_solo_gets_a_knight_second()
    {
        var a = await Find("1", role: "primary");
        await Find("2", role: "primary");
        await Find("3", role: "second");
        await Find("4", role: "second");
        await Find("5", role: "second");
        var teams = Teams(a);
        Assert.Equal(3, teams.Length);
        Assert.Equal(("1", "3"), (teams[0].GetProperty("primary").GetString(), teams[0].GetProperty("second").GetString()));
        Assert.Equal(("2", "4"), (teams[1].GetProperty("primary").GetString(), teams[1].GetProperty("second").GetString()));
        // The odd one picked SECOND: the knight rides primary.
        Assert.Equal(("", "5"), (teams[2].GetProperty("primary").GetString(), teams[2].GetProperty("second").GetString()));

        await ReadyAll();
        var spec = Assert.Single(_host.Started);
        Assert.Equal(2, spec.Team);
        Assert.Equal(3, Convert.ToInt32(spec.Config["online"]));
        Assert.Equal(2, Convert.ToInt32(spec.Config["teams"]));
        Assert.Equal(new GrandPlace(2, "second", null), spec.Places!["5"]);
        Assert.Equal(new GrandPlace(0, "primary", null), spec.Places!["1"]);
        var draw = a.Last("grand_draw");
        Assert.Equal(5, draw.GetProperty("entrants").GetArrayLength());
        Assert.Equal(2, draw.GetProperty("entrants")[4].GetProperty("team").GetInt32());
    }

    [Fact]
    public async Task A_couch_pair_is_a_team_of_its_own()
    {
        var a = await Find("1");
        _lobbies.Couch("1", "Bo");
        await Find("2");
        await Find("3");
        var teams = Teams(a);
        Assert.Equal(2, teams.Length);
        Assert.Equal("Bo", teams[0].GetProperty("guest").GetString());
        await ReadyAll();
        var spec = Assert.Single(_host.Started);
        Assert.Equal(new GrandPlace(0, "primary", "Bo"), spec.Places!["1"]);
        Assert.Equal(["1", "2", "3"], spec.Accounts);
    }

    [Fact]
    public async Task Eight_teams_fill_a_2v2_lobby()
    {
        var first = await Find("1");
        for (var i = 2; i <= 16; i++)
        {
            await Find(i.ToString());
        }
        Assert.Equal(16, first.Last("grand_lobby").GetProperty("members").GetArrayLength());
        Assert.Equal(8, Teams(first).Length);
        var late = await Find("17");
        Assert.NotEqual(first.Last("grand_lobby").GetProperty("id").GetString(), late.Last("grand_lobby").GetProperty("id").GetString());
    }

    [Fact]
    public async Task A_private_lobby_goes_back_to_1v1_only_with_no_pairs_in_it()
    {
        await Party("1", "2");
        var c = _clients["1"];
        await _lobbies.OpenAsync("1", "P1", Build, c, Ct);
        Assert.Equal(2, c.Last("grand_lobby").GetProperty("team").GetInt32());
        _lobbies.Rules("1", JsonDocument.Parse("""{"teams":1}""").RootElement);
        Assert.Equal("Pairs are here: 2v2 only.", c.Last("error").GetProperty("message").GetString());
        Assert.Equal(2, c.Last("grand_lobby").GetProperty("team").GetInt32());
    }
}
