using System.Text;
using System.Text.Json;
using Qsj.Service.Game;

namespace Qsj.Service.Tests;

/// <summary>What the service shares with the game server: tickets, signatures, orders, ids.</summary>
public sealed class GameTests
{
    // Vectors from tools/mint_ticket.py (the second implementation), for key bytes 0..31.
    private static readonly byte[] Key = Enumerable.Range(0, 32).Select(i => (byte)i).ToArray();

    private const string PythonTicket =
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJxc2oiLCJtaWQiOiJtLTAxMjM0NTY3ODkiLCJzdWIiOiI3NjU2MTE5MDAwMDAwMDAwMSIsIm5hbWUiOiJBbm4iLCJpYXQiOjE4MDAwMDAwMDAsImV4cCI6MTgwMDAwMDEyMCwianRpIjoiMDAxMTIyMzNhYWJiY2NkZCIsImJsZCI6IjAuMjUuMCJ9.EzXbpuniukbFyH4tf_Sse93_rNd2KL_UJ-qxQWoOAH8";

    [Fact]
    public void A_ticket_is_byte_for_byte_the_python_minters()
    {
        var claims = new Dictionary<string, object>
        {
            ["iss"] = "qsj", ["mid"] = "m-0123456789", ["sub"] = "76561190000000001", ["name"] = "Ann",
            ["iat"] = 1800000000L, ["exp"] = 1800000120L, ["jti"] = "00112233aabbccdd", ["bld"] = "0.25.0",
        };
        Assert.Equal(PythonTicket, JoinTickets.Sign(Key, claims));
    }

    [Fact]
    public void A_minted_ticket_carries_the_servers_claims_and_two_minutes()
    {
        var now = DateTimeOffset.FromUnixTimeSeconds(1_800_000_000);
        var t = JoinTickets.Mint(Key, "m-abcdefghjk", "76561190000000002", "Bo", "0.25.0", now);
        var c = JoinTickets.Peek(t);
        Assert.Equal("qsj", c["iss"].GetString());
        Assert.Equal("m-abcdefghjk", c["mid"].GetString());
        Assert.Equal("76561190000000002", c["sub"].GetString());
        Assert.Equal("Bo", c["name"].GetString());
        Assert.Equal("0.25.0", c["bld"].GetString());
        Assert.Equal(120, c["exp"].GetInt64() - c["iat"].GetInt64());
        Assert.Equal(16, c["jti"].GetString()!.Length);
        // Two tickets for the same seat differ by their nonce.
        Assert.NotEqual(c["jti"].GetString(), JoinTickets.Peek(JoinTickets.Mint(Key, "m-abcdefghjk", "76561190000000002", "Bo", "0.25.0", now))["jti"].GetString());
        var head = JsonDocument.Parse(B64Url.Decode(t.Split('.')[0])).RootElement;
        Assert.Equal("HS256", head.GetProperty("alg").GetString());
    }

    [Fact]
    public void A_server_signature_is_the_python_minters()
    {
        var body = Encoding.UTF8.GetBytes("{\"match\":\"m-0123456789\",\"reason\":\"complete\"}");
        const string python = "sha256=52caced069f14912442b04a876f794b6b4d51eebe5a7f970ac89719dbe3045f1";
        Assert.Equal(python, ServerSignature.For(Key, body));
        Assert.True(ServerSignature.Check(Key, body, python));
        Assert.False(ServerSignature.Check(Key, body, python.Replace('5', '6')));
        Assert.False(ServerSignature.Check(Key, body, null));
        Assert.False(ServerSignature.Check(Key, body, ""));
        Assert.False(ServerSignature.Check(JoinTickets.NewKey(), body, python));
        Assert.False(ServerSignature.Check(Key, Encoding.UTF8.GetBytes("{\"match\":\"m-0123456789\",\"reason\":\"forfeit\"}"), python));
    }

    [Fact]
    public void Keys_round_trip_through_base64url_including_a_leading_dash()
    {
        // M24 found a key beginning with '-' read as an option on a command line one run in 64.
        var raw = new byte[32];
        raw[0] = 0xF8; // encodes to '-'
        var text = B64Url.Encode(raw);
        Assert.StartsWith("-", text);
        Assert.Equal(raw, B64Url.Decode(text));
        Assert.DoesNotContain('=', text);
        Assert.Equal(43, text.Length);
    }

    [Theory]
    [InlineData(1, new[] { 0, 2 })]
    [InlineData(2, new[] { 0, 1, 2, 3 })]
    public void Seats_put_side_A_first_then_side_B(int team, int[] targets)
    {
        var accounts = Enumerable.Range(1, team * 2).Select(i => $"7656119000000000{i}").ToList();
        var seats = Orders.SeatsFor(accounts, team);
        Assert.Equal(targets, seats.Select(s => s.Target));
        Assert.Equal(accounts, seats.Select(s => s.Account));
        Assert.Equal(Enumerable.Repeat(0, team).Concat(Enumerable.Repeat(1, team)), seats.Select(s => Orders.SideOf(s.Target)));
    }

    [Fact]
    public void Seats_refuse_the_wrong_count_and_a_repeat()
    {
        Assert.Throws<ArgumentException>(() => Orders.SeatsFor(["76561190000000001"], 1));
        Assert.Throws<ArgumentException>(() => Orders.SeatsFor(["76561190000000001", "76561190000000001"], 1));
        Assert.Throws<ArgumentOutOfRangeException>(() => Orders.SeatsFor(["76561190000000001", "76561190000000002"], 3));
    }

    [Fact]
    public void Orders_use_the_servers_field_names_and_leave_harness_fields_out()
    {
        var o = new Orders
        {
            Match = "m-abcdefghjk", Mode = "ranked", Team = 1, Seats = Orders.SeatsFor(["76561190000000001", "76561190000000002"], 1),
            ReportUrl = "https://x/v1/matches/m-abcdefghjk/result", ReadyUrl = "https://x/v1/servers/m-abcdefghjk/ready",
            Port = 47910, JoinSec = 90, ReadySec = 30, ReturnSec = 60, LifetimeSec = 5400, LingerSec = 30,
        };
        var j = JsonDocument.Parse(o.ToJson()).RootElement;
        // Every name scripts/online/server_orders.gd reads.
        foreach (var name in new[] { "match", "mode", "team", "seats", "fill_tier", "report_url", "ready_url", "port", "join_sec", "ready_sec", "return_sec", "lifetime_sec", "linger_sec" })
        {
            Assert.True(j.TryGetProperty(name, out _), name);
        }
        Assert.False(j.TryGetProperty("wins", out _));
        Assert.False(j.TryGetProperty("world_seed", out _));
        // The keys never travel in the orders.
        Assert.DoesNotContain("key", o.ToJson());
        Assert.Equal(2, j.GetProperty("seats")[1].GetProperty("target").GetInt32());
        Assert.Equal(1, JsonDocument.Parse((new Orders { Match = "m", Mode = "casual", Seats = [], ReportUrl = "", ReadyUrl = "", Wins = 1 }).ToJson())
            .RootElement.GetProperty("wins").GetInt32());
    }

    [Fact]
    public void Match_ids_are_short_valid_and_name_a_legal_container_group()
    {
        var seen = new HashSet<string>();
        for (var i = 0; i < 1000; i++)
        {
            var id = MatchIds.New();
            Assert.True(MatchIds.IsValid(id), id);
            Assert.True(seen.Add(id));
            var name = MatchIds.ServerName(id);
            Assert.Matches("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", name);
        }
        Assert.False(MatchIds.IsValid("m-ABCDEFGHJK"));
        Assert.False(MatchIds.IsValid("m-abcdefghji")); // i is not Crockford
        Assert.False(MatchIds.IsValid(null));
    }

    [Theory]
    [InlineData("0.25.0", "0.25.0", true)]
    [InlineData("0.25.1", "0.25.0", true)]
    [InlineData("0.26.0", "0.25.9", true)]
    [InlineData("0.24.9", "0.25.0", false)]
    [InlineData("0.25", "0.25.0", false)]
    [InlineData("", "0.25.0", false)]
    [InlineData(null, "0.25.0", false)]
    [InlineData("0.25.0-beta", "0.25.0", false)]
    public void Builds_compare_by_number(string? build, string min, bool ok) => Assert.Equal(ok, Builds.AtLeast(build, min));
}
