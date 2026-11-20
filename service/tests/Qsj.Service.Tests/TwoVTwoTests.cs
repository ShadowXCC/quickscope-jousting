using System.Text.Json;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.Time.Testing;
using Qsj.Service.Game;
using Qsj.Service.Queue;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

namespace Qsj.Service.Tests;

/// <summary>2v2's queues and parties (M28, settled at Start M28), with a fake fleet.</summary>
public sealed class TwoVTwoTests
{
    private const string Build = "0.28.0";
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    private sealed class Client : IQueueClient
    {
        public List<JsonElement> Said { get; } = [];

        public void Send(object message) =>
            Said.Add(JsonSerializer.SerializeToElement(message, new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower }));

        public void Close(string why, string line) => Send(new { op = "closed", why, message = line });

        public IEnumerable<JsonElement> Ops(string op) => Said.Where(m => m.GetProperty("op").GetString() == op);
        public JsonElement Last(string op) => Ops(op).Last();
        public bool Heard(string op) => Ops(op).Any();
    }

    private sealed class Host : IMatchHost
    {
        public Dictionary<string, QueueProfile> Profiles { get; } = [];
        public List<FoundSpec> Started { get; } = [];
        public List<(string Match, string Cause)> Cancelled { get; } = [];

        public Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct) =>
            Task.FromResult(Profiles.GetValueOrDefault(steamId) ?? Profile(25, 0));

        public Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct) =>
            Task.FromResult<IReadOnlyDictionary<string, QueueSwitch>>(new Dictionary<string, QueueSwitch>
            {
                ["casual"] = new(true, ""), ["ranked"] = new(true, ""), ["grand"] = new(false, ""),
            });

        public Task<string> StartAsync(FoundSpec spec, CancellationToken ct)
        {
            Started.Add(spec);
            return Task.FromResult($"m-{Started.Count:D10}");
        }

        public Task CancelAsync(string matchId, string cause, CancellationToken ct)
        {
            Cancelled.Add((matchId, cause));
            return Task.CompletedTask;
        }

        public Task<ServerReady?> ReadyAsync(string matchId, CancellationToken ct) => Task.FromResult<ServerReady?>(null);

        public static QueueProfile Profile(double mu2, int games2)
        {
            var skill2 = new Skill(mu2, games2 >= 5 ? 2 : 8);
            return new QueueProfile("P", OpenSkill.Fresh, 0, Ladder.Place(OpenSkill.Fresh, 0), "knight", null)
            {
                Skill2 = skill2,
                Games2 = games2,
                Standing2 = Ladder.Place(skill2, games2),
            };
        }
    }

    private readonly FakeTimeProvider _clock = new(DateTimeOffset.FromUnixTimeSeconds(1_800_000_000));
    private readonly Host _host = new();
    private readonly Matchmaker _mm;

    public TwoVTwoTests()
    {
        _mm = new Matchmaker(_host, Options.Create(new QueueOptions()), Options.Create(new GameOptions { Build = Build }), _clock,
            NullLogger<Matchmaker>.Instance);
    }

    private async Task<Client> Connect(string id)
    {
        var c = new Client();
        await _mm.AttachAsync(id, "P" + id, Build, c, Ct);
        return c;
    }

    private async Task<Client> Solo(string id, string role, params string[] queues)
    {
        var c = await Connect(id);
        await _mm.JoinAsync(id, queues, Ct, role);
        return c;
    }

    /// <summary>Two people in a party, <paramref name="a"/> riding primary.</summary>
    private async Task<(Client A, Client B)> Duo(string a, string b)
    {
        var ca = await Connect(a);
        var cb = await Connect(b);
        _mm.PartyOpen(a);
        var code = ca.Last("party").GetProperty("code").GetString();
        _mm.PartyJoin(b, code);
        return (ca, cb);
    }

    private async Task Tick(double seconds = 0.5)
    {
        _clock.Advance(TimeSpan.FromSeconds(seconds));
        await _mm.TickAsync(Ct);
    }

    private async Task Wait(double seconds)
    {
        for (var t = 0.0; t < seconds; t += 0.5)
        {
            await Tick();
        }
    }

    private static string? At(FoundSpec spec, int target) =>
        spec.Seats!.FirstOrDefault(s => s.Target == target) is { } seat ? seat.Account + (seat.Slot > 0 ? "/1" : "")
        : spec.Knights!.Any(k => k.Target == target) ? "knight" : null;

    private static int SideOf(FoundSpec spec, string account) => Orders.SideOf(spec.Seats!.First(s => s.Account == account).Target);

    // ── Parties ──

    [Fact]
    public async Task A_party_opens_under_a_code_is_joined_by_it_and_swapped_by_either()
    {
        var (a, b) = await Duo("1", "2");
        var party = b.Last("party");
        Assert.Matches("^[0-9A-Z]{4}-[0-9A-Z]{4}$", party.GetProperty("code").GetString());
        var members = party.GetProperty("members").EnumerateArray().ToList();
        Assert.Equal(["1", "2"], members.Select(m => m.GetProperty("steam_id").GetString()));
        Assert.Equal("primary", members[0].GetProperty("seat").GetString());
        Assert.True(members[1].GetProperty("you").GetBoolean());

        _mm.PartySwap("2");
        Assert.Equal("2", a.Last("party").GetProperty("members")[0].GetProperty("steam_id").GetString());
        Assert.Equal(["1", "2"], _mm.PartyOf("1").Order());

        // Full, and a typo, are refused before anything changes.
        var c = await Connect("3");
        _mm.PartyJoin("3", a.Last("party").GetProperty("code").GetString());
        Assert.Equal("That party is full.", c.Last("error").GetProperty("message").GetString());
        _mm.PartyJoin("3", "ZZZZ-ZZZZ");
        Assert.Equal("That code has a typo.", c.Last("error").GetProperty("message").GetString());

        // Leaving: the other keeps the party (and its code), and is told.
        _mm.PartyLeave("2");
        Assert.Equal("", b.Last("party").GetProperty("code").GetString());
        Assert.Equal("Your partner left.", a.Last("party_said").GetProperty("message").GetString());
        Assert.Single(a.Last("party").GetProperty("members").EnumerateArray());
    }

    [Fact]
    public async Task A_pair_queues_2v2_only_and_either_member_queues_or_cancels_for_both()
    {
        var (a, b) = await Duo("1", "2");
        await _mm.JoinAsync("2", ["casual"], Ct);
        Assert.Equal("A pair queues 2v2 only.", b.Last("error").GetProperty("message").GetString());
        await _mm.JoinAsync("2", ["casual_2v2", "ranked_2v2"], Ct);
        Assert.Equal(["casual_2v2", "ranked_2v2"], a.Last("status").GetProperty("queued").EnumerateArray().Select(q => q.GetString()));
        _mm.Leave("1", ["ranked_2v2"]);
        Assert.Equal(["casual_2v2"], b.Last("status").GetProperty("queued").EnumerateArray().Select(q => q.GetString()));
        _mm.Leave("1", []);
        Assert.Empty(b.Last("status").GetProperty("queued").EnumerateArray());
    }

    // ── Teams ──

    [Fact]
    public async Task A_duo_waits_30_s_for_a_duo_then_rides_against_two_solos_with_their_roles()
    {
        var (a, _) = await Duo("1", "2");
        await _mm.JoinAsync("1", ["ranked_2v2"], Ct);
        await Solo("3", "second", "ranked_2v2");
        await Solo("4", "primary", "ranked_2v2");
        await Wait(25);
        Assert.Empty(_host.Started);
        await Wait(6);
        var spec = Assert.Single(_host.Started);
        Assert.Equal(2, spec.Team);
        Assert.Equal("ranked", spec.Mode);
        Assert.Empty(spec.Knights!);
        // The duo rides as its party says; the solos as they picked.
        var duo = SideOf(spec, "1");
        Assert.Equal("1", At(spec, duo * 2));
        Assert.Equal("2", At(spec, duo * 2 + 1));
        Assert.Equal("4", At(spec, (1 - duo) * 2));
        Assert.Equal("3", At(spec, (1 - duo) * 2 + 1));
        Assert.Equal("primary", a.Last("found").GetProperty("seat").GetString());
        Assert.Equal("P", a.Last("found").GetProperty("partner").GetString());
    }

    [Fact]
    public async Task Two_duos_meet_at_once()
    {
        var (a, _) = await Duo("1", "2");
        var (c, _) = await Duo("3", "4");
        await _mm.JoinAsync("1", ["casual_2v2"], Ct);
        await _mm.JoinAsync("4", ["casual_2v2"], Ct);
        await Tick();
        var spec = Assert.Single(_host.Started);
        Assert.NotEqual(SideOf(spec, "1"), SideOf(spec, "3"));
        Assert.Equal(SideOf(spec, "1"), SideOf(spec, "2"));
        Assert.Equal(4, a.Last("found").GetProperty("of").GetInt32());
        Assert.True(c.Heard("found"));
    }

    [Fact]
    public async Task Two_primaries_are_not_teamed_for_30_s_then_the_longer_waiter_rides_primary()
    {
        await Solo("1", "primary", "ranked_2v2");
        _clock.Advance(TimeSpan.FromSeconds(1));
        await Solo("2", "primary", "ranked_2v2");
        await Solo("3", "primary", "ranked_2v2");
        await Solo("4", "primary", "ranked_2v2");
        await Wait(28);
        Assert.Empty(_host.Started);
        await Wait(4);
        var spec = Assert.Single(_host.Started);
        // 1 waited longest: they have their pick.
        Assert.Equal(Orders.SideOf(spec.Seats!.First(s => s.Account == "1").Target) * 2, spec.Seats!.First(s => s.Account == "1").Target);
    }

    [Fact]
    public async Task Fitting_solos_ride_at_once()
    {
        await Solo("1", "primary", "casual_2v2");
        await Solo("2", "second", "casual_2v2");
        await Solo("3", "either", "casual_2v2");
        await Solo("4", "second", "casual_2v2");
        await Tick();
        var spec = Assert.Single(_host.Started);
        Assert.Equal(SideOf(spec, "1"), SideOf(spec, "2"));
        Assert.Equal("1", At(spec, SideOf(spec, "1") * 2));
        Assert.Equal("4", At(spec, SideOf(spec, "3") * 2 + 1));
    }

    [Fact]
    public async Task Casual_gives_a_lone_solo_a_knight_second_after_60_s_against_a_waiting_duo()
    {
        await Duo("1", "2");
        await _mm.JoinAsync("2", ["casual_2v2"], Ct);
        var solo = await Solo("3", "second", "casual_2v2");
        await Wait(58);
        Assert.Empty(_host.Started);
        await Wait(3);
        var spec = Assert.Single(_host.Started);
        var side = SideOf(spec, "3");
        // They picked SECOND, so the knight rides primary, at their 2v2 tier (Knight, unranked).
        Assert.Equal("knight", At(spec, side * 2));
        Assert.Equal("3", At(spec, side * 2 + 1));
        Assert.Equal("knight", Assert.Single(spec.Knights!).Tier);
        Assert.Equal("a knight", solo.Last("found").GetProperty("partner").GetString());
    }

    [Fact]
    public async Task Two_lone_solos_face_each_other_with_knights_after_60_s()
    {
        await Solo("1", "either", "casual_2v2");
        await Solo("2", "either", "casual_2v2");
        await Wait(59);
        Assert.Empty(_host.Started);
        await Wait(2);
        var spec = Assert.Single(_host.Started);
        Assert.NotEqual(SideOf(spec, "1"), SideOf(spec, "2"));
        Assert.Equal(2, spec.Knights!.Count);
        // EITHER rides primary beside a knight.
        Assert.Equal("1", At(spec, SideOf(spec, "1") * 2));
    }

    [Fact]
    public async Task Ranked_never_gives_a_knight_and_a_lone_duo_never_faces_knights()
    {
        await Solo("1", "either", "ranked_2v2");
        await Solo("2", "either", "ranked_2v2");
        await Wait(120);
        Assert.Empty(_host.Started);

        await Duo("5", "6");
        await _mm.JoinAsync("5", ["casual_2v2"], Ct);
        await Wait(120);
        Assert.DoesNotContain(_host.Started, s => s.Mode == "casual");
    }

    [Fact]
    public async Task A_couch_pair_is_one_account_in_two_chairs_casual_only()
    {
        var c = await Connect("1");
        await _mm.JoinAsync("1", ["ranked_2v2"], Ct, "either", "Bo");
        Assert.Equal("Ranked needs a Steam account each.", c.Last("error").GetProperty("message").GetString());
        await _mm.JoinAsync("1", ["casual", "casual_2v2"], Ct, "either", "Bo");
        Assert.Equal("A couch pair queues casual 2v2.", c.Last("error").GetProperty("message").GetString());
        await _mm.JoinAsync("1", ["casual_2v2"], Ct, "either", "Bo");
        Assert.Equal("Bo", c.Last("status").GetProperty("couch").GetString());

        var (d, _) = await Duo("3", "4");
        await _mm.JoinAsync("3", ["casual_2v2"], Ct);
        await Tick();
        var spec = Assert.Single(_host.Started);
        var side = SideOf(spec, "1");
        Assert.Equal("1", At(spec, side * 2));
        Assert.Equal("1/1", At(spec, side * 2 + 1));
        Assert.Equal("Bo", spec.Seats!.First(s => s.Slot == 1).Name);
        Assert.Equal(["1", "3", "4"], spec.Accounts.Order());
        Assert.Equal("pair", c.Last("found").GetProperty("seat").GetString());
        Assert.Equal("Bo", c.Last("found").GetProperty("partner").GetString());
        Assert.Equal(3, d.Last("found").GetProperty("of").GetInt32());
    }

    [Fact]
    public async Task A_decline_takes_the_partner_out_and_the_rest_back_to_the_front()
    {
        var (a, b) = await Duo("1", "2");
        await _mm.JoinAsync("1", ["casual_2v2"], Ct);
        var (c, d) = await Duo("3", "4");
        await _mm.JoinAsync("3", ["casual_2v2"], Ct);
        await Tick();
        Assert.Single(_host.Started);
        _mm.Decline("2");
        Assert.Equal("Removed from queue.", b.Last("removed").GetProperty("message").GetString());
        Assert.Equal("Partner didn't accept.", a.Last("removed").GetProperty("message").GetString());
        Assert.Equal("A rider didn't accept. Back in queue.", c.Last("requeued").GetProperty("message").GetString());
        Assert.Equal(["casual_2v2"], d.Last("requeued").GetProperty("queues").EnumerateArray().Select(q => q.GetString()));
        await Tick();
        Assert.Single(_host.Cancelled);
    }

    [Fact]
    public async Task A_solo_in_1v1_and_2v2_at_once_is_taken_by_the_first_found()
    {
        var a = await Solo("1", "either", "casual", "casual_2v2");
        await Solo("2", "either", "casual");
        await Tick();
        var spec = Assert.Single(_host.Started);
        Assert.Equal(1, spec.Team);
        Assert.Equal(1, a.Last("found").GetProperty("team").GetInt32());
        await Solo("3", "either", "casual_2v2");
        await Wait(70);
        // 1 left the 2v2 queue when found: 3 waits alone (and never meets a pair of knights).
        Assert.Single(_host.Started);
    }

    [Fact]
    public async Task Ranked_2v2_teams_are_weighed_by_mean_mu_in_the_widening_window()
    {
        _host.Profiles["1"] = Host.Profile(42, 20);
        _host.Profiles["2"] = Host.Profile(42, 20);
        _host.Profiles["3"] = Host.Profile(25, 20);
        _host.Profiles["4"] = Host.Profile(25, 20);
        await Duo("1", "2");
        await _mm.JoinAsync("1", ["ranked_2v2"], Ct);
        await Duo("3", "4");
        await _mm.JoinAsync("3", ["ranked_2v2"], Ct);
        // A gap of 17 in mean mu: past every window but the last (anyone, from 60 s).
        await Wait(55);
        Assert.Empty(_host.Started);
        await Wait(10);
        Assert.Single(_host.Started);
    }

    [Fact]
    public void A_stayer_beside_a_leaver_is_spared_a_loss()
    {
        var side = new List<Data.MatchPlayer>
        {
            new() { MatchId = "m", SteamId = "1", Outcome = "loss" },
            new() { MatchId = "m", SteamId = "2", Outcome = "left" },
        };
        Assert.True(RankedBoard.Spared(side[0], side));
        Assert.False(RankedBoard.Spared(side[1], side));
        side[1].Outcome = "loss";
        Assert.False(RankedBoard.Spared(side[0], side));
    }
}
