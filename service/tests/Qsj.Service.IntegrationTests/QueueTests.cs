using System.Net;
using System.Net.Http.Json;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using Microsoft.Data.SqlClient;
using Qsj.Service.Game;
using Qsj.Service.Ratings;

namespace Qsj.Service.IntegrationTests;

/// <summary>
/// Casual and Ranked Joust (M26) end to end: two players over the queue's real WebSocket, the found
/// prompt, a server from the fake fleet, the signed ready note and result, ratings in SQL Server, the
/// ladder, history, a casual rematch on the same server, and the top 100 without the banned.
/// </summary>
public sealed class QueueTests(ApiFixture api) : IClassFixture<ApiFixture>
{
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    private static async Task<JsonElement> Json(HttpResponseMessage res) => await res.Content.ReadFromJsonAsync<JsonElement>(Ct);

    /// <summary>One player's queue connection: send an op, wait for one.</summary>
    private sealed class Line(WebSocket ws) : IAsyncDisposable
    {
        public List<JsonElement> Heard { get; } = [];

        public Task Say(object message) =>
            ws.SendAsync(JsonSerializer.SerializeToUtf8Bytes(message), WebSocketMessageType.Text, true, Ct);

        public async Task<JsonElement> Wait(string op, int seconds = 20)
        {
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(Ct);
            limit.CancelAfter(TimeSpan.FromSeconds(seconds));
            var buffer = new byte[8192];
            while (true)
            {
                var r = await ws.ReceiveAsync(buffer, limit.Token);
                if (r.MessageType == WebSocketMessageType.Close)
                {
                    throw new InvalidOperationException($"closed while waiting for {op}");
                }
                var m = JsonDocument.Parse(Encoding.UTF8.GetString(buffer, 0, r.Count)).RootElement.Clone();
                Heard.Add(m);
                if (m.GetProperty("op").GetString() == op)
                {
                    return m;
                }
            }
        }

        public async ValueTask DisposeAsync()
        {
            try
            {
                if (ws.State == WebSocketState.Open)
                {
                    await ws.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "done", CancellationToken.None);
                }
            }
            catch (Exception e) when (e is IOException or ObjectDisposedException or WebSocketException)
            {
                // The test server may have torn the connection down first.
            }
            ws.Dispose();
        }
    }

    private async Task<(Line Line, HttpClient Http, string Id)> Connect(string persona, string build = "0.25.0")
    {
        var id = ApiFixture.NewSteamId();
        var (http, body) = await api.SignInAsync(id, persona);
        var token = body.GetProperty("token").GetString();
        var client = api.Factory.Server.CreateWebSocketClient();
        client.ConfigureRequest = r => r.Headers.Authorization = $"Bearer {token}";
        var ws = await client.ConnectAsync(new Uri($"ws://localhost/v1/queue?build={build}"), Ct);
        var line = new Line(ws);
        var hello = await line.Wait("hello");
        Assert.Equal(id, hello.GetProperty("steam_id").GetString());
        return (line, http, id);
    }

    /// <summary>The server is asked for during the prompt, by the queue's own tick: wait for it.</summary>
    private static async Task<T> Soon<T>(Func<T?> look, int seconds = 10) where T : class
    {
        for (var i = 0; i < seconds * 20; i++)
        {
            if (look() is { } found)
            {
                return found;
            }
            await Task.Delay(50, Ct);
        }
        throw new TimeoutException("never came");
    }

    private static async Task<object> Soon(Func<Task<object?>> look, int seconds = 10)
    {
        for (var i = 0; i < seconds * 10; i++)
        {
            if (await look() is { } found)
            {
                return found;
            }
            await Task.Delay(100, Ct);
        }
        throw new TimeoutException("never came");
    }

    private (Servers.ServerSpec Spec, Servers.ServerInfo Info)? ServerFor(string account) =>
        api.Servers.Servers.Values.Where(s => s.Spec.OrdersJson.Contains(account)).Select(s => ((Servers.ServerSpec, Servers.ServerInfo)?)s).FirstOrDefault();

    private async Task Open(params string[] queues)
    {
        var admin = await api.AdminAsync();
        foreach (var q in queues)
        {
            (await admin.PutAsJsonAsync($"/v1/admin/queues/{q}", new { open = true, message = "" }, Ct)).EnsureSuccessStatusCode();
        }
    }

    private async Task<string> ReadyServer(string matchId)
    {
        var (spec, _) = api.Servers.Servers[MatchIds.ServerName(matchId)];
        var key = B64Url.Decode(spec.ReportKey);
        var body = Encoding.UTF8.GetBytes($$"""{"match":"{{matchId}}","build":"0.25.0","port":47910}""");
        Assert.Equal(HttpStatusCode.OK, (await Post($"/v1/servers/{matchId}/ready", body, ServerSignature.For(key, body))).StatusCode);
        return spec.ReportKey;
    }

    private Task<HttpResponseMessage> Result(string reportUrlPath, string matchId, string reportKey, string mode, string winner, int a, int b,
        (string Id, string Outcome) laneA, (string Id, string Outcome) laneB)
    {
        var body = Encoding.UTF8.GetBytes($$"""
            {"match":"{{matchId}}","build":"0.25.0","mode":"{{mode}}","reason":"complete","cause":"","winner":"{{winner}}","score":[{{a}},{{b}}],
             "digest":"d","players":[{"account":"{{laneA.Id}}","lane":"A","seat":"primary","outcome":"{{laneA.Outcome}}"},
             {"account":"{{laneB.Id}}","lane":"B","seat":"primary","outcome":"{{laneB.Outcome}}"}],"seconds":90,"world":"w","tickets_refused":0,"sent_at":1}
            """);
        return Post(reportUrlPath, body, ServerSignature.For(B64Url.Decode(reportKey), body));
    }

    [Fact]
    public async Task A_ranked_match_is_found_accepted_ridden_and_rated()
    {
        await Open("ranked");
        var (ann, annHttp, annId) = await Connect("Ann");
        var (bo, boHttp, boId) = await Connect("Bo");
        await using var _a = ann;
        await using var _b = bo;
        Assert.Equal("Unranked · 0/5", ann.Heard[0].GetProperty("standing").GetProperty("label").GetString());

        await ann.Say(new { op = "join", queues = new[] { "ranked" } });
        await bo.Say(new { op = "join", queues = new[] { "ranked" } });
        var found = await ann.Wait("found");
        Assert.Equal("ranked", found.GetProperty("mode").GetString());
        await bo.Wait("found");
        await ann.Say(new { op = "accept" });
        await bo.Say(new { op = "accept" });
        await bo.Wait("accepted");

        // The server was asked for at once; it says it listens; both are sent there, each with their own ticket.
        var server = (await Soon(() => ServerFor(annId) is { } x ? (object)x : null) as (Servers.ServerSpec Spec, Servers.ServerInfo Info)?)!.Value;
        var orders = JsonDocument.Parse(server.Spec.OrdersJson).RootElement;
        var matchId = orders.GetProperty("match").GetString()!;
        Assert.Equal(5, orders.GetProperty("wins").GetInt32());
        Assert.False(orders.TryGetProperty("rematch_url", out _));
        Assert.All(orders.GetProperty("seats").EnumerateArray(), s => Assert.Equal("knight", s.GetProperty("tier").GetString()));
        var key = await ReadyServer(matchId);
        var annReady = await ann.Wait("ready");
        var boReady = await bo.Wait("ready");
        Assert.Equal(matchId, annReady.GetProperty("match").GetString());
        Assert.Equal(server.Info.Address, annReady.GetProperty("address").GetString());
        Assert.Equal(annId, JoinTickets.Peek(annReady.GetProperty("ticket").GetString()!)["sub"].GetString());
        Assert.Equal(boId, JoinTickets.Peek(boReady.GetProperty("ticket").GetString()!)["sub"].GetString());

        // Bo rode lane B or A by the toss; whoever is on A loses 2-5.
        var aIsAnn = orders.GetProperty("seats")[0].GetProperty("account").GetString() == annId;
        var (laneA, laneB) = aIsAnn ? (annId, boId) : (boId, annId);
        Assert.Equal(HttpStatusCode.OK, (await Result($"/v1/matches/{matchId}/result", matchId, key, "ranked", "B", 2, 5,
            (laneA, "loss"), (laneB, "win"))).StatusCode);

        // Rated in the same save as the result: fresh against fresh, as openskill.py has it.
        var (winner, loser) = new OpenSkill().Duel(OpenSkill.Fresh, OpenSkill.Fresh);
        await using var sql = new SqlConnection(api.AdminConnection);
        await sql.OpenAsync(Ct);
        await using var cmd = new SqlCommand("SELECT Mu, Sigma, Games, Wins, Losses FROM Ratings WHERE SteamId = @id AND Ladder = 'ranked'", sql);
        cmd.Parameters.AddWithValue("@id", laneB);
        await using (var r = await cmd.ExecuteReaderAsync(Ct))
        {
            Assert.True(await r.ReadAsync(Ct));
            Assert.Equal(winner.Mu, r.GetDouble(0), 1e-6);
            Assert.Equal(winner.Sigma, r.GetDouble(1), 1e-6);
            Assert.Equal((1, 1, 0), (r.GetInt32(2), r.GetInt32(3), r.GetInt32(4)));
        }

        var winnerHttp = laneB == annId ? annHttp : boHttp;
        var mine = await Json(await winnerHttp.GetAsync($"/v1/matches/{matchId}", Ct));
        var rating = mine.GetProperty("rating");
        Assert.True(rating.GetProperty("up").GetBoolean());
        Assert.Equal(1, rating.GetProperty("placement").GetInt32());
        Assert.Equal("Unranked · 1/5", rating.GetProperty("after").GetString());
        var me = await Json(await winnerHttp.GetAsync("/v1/ranked/me", Ct));
        Assert.Equal("Unranked · 1/5", me.GetProperty("label").GetString());
        Assert.Equal(1, me.GetProperty("ranked").GetProperty("wins").GetInt32());
        var history = await Json(await winnerHttp.GetAsync("/v1/history?mode=ranked", Ct));
        var h = history.GetProperty("matches")[0];
        Assert.Equal(matchId, h.GetProperty("match").GetString());
        Assert.Equal([5, 2], h.GetProperty("score").EnumerateArray().Select(x => x.GetInt32()));
        Assert.Equal(laneB == annId ? "Bo" : "Ann", h.GetProperty("opponents")[0].GetString());
        Assert.True(h.GetProperty("rating").GetProperty("up").GetBoolean());

        // Ranked never rematches.
        var note = Encoding.UTF8.GetBytes($$"""{"match":"{{matchId}}","leg":2}""");
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post($"/v1/servers/{matchId}/rematch", note, ServerSignature.For(B64Url.Decode(key), note))).StatusCode);
    }

    [Fact]
    public async Task A_ranked_2v2_rates_on_its_own_ladder_and_spares_a_leavers_partner()
    {
        await Open("ranked");
        var (ann, annHttp, annId) = await Connect("Ann");
        var (bo, _, boId) = await Connect("Bo");
        var (cy, cyHttp, cyId) = await Connect("Cy");
        var (di, _, diId) = await Connect("Di");
        await using var _a = ann;
        await using var _b = bo;
        await using var _c = cy;
        await using var _d = di;
        // Two duos, by code (M28): Ann leads Bo, Cy leads Di.
        await ann.Say(new { op = "party_open" });
        var code = (await ann.Wait("party")).GetProperty("code").GetString();
        await bo.Say(new { op = "party_join", code });
        Assert.Equal(2, (await bo.Wait("party")).GetProperty("members").GetArrayLength());
        await cy.Say(new { op = "party_open" });
        var code2 = (await cy.Wait("party")).GetProperty("code").GetString();
        await di.Say(new { op = "party_join", code = code2 });
        await di.Wait("party");
        await bo.Say(new { op = "join", queues = new[] { "ranked_2v2" } });
        await di.Say(new { op = "join", queues = new[] { "ranked_2v2" } });
        foreach (var l in new[] { ann, bo, cy, di })
        {
            var found = await l.Wait("found");
            Assert.Equal(2, found.GetProperty("team").GetInt32());
            await l.Say(new { op = "accept" });
        }
        var server = (await Soon(() => ServerFor(annId) is { } x ? (object)x : null) as (Servers.ServerSpec Spec, Servers.ServerInfo Info)?)!.Value;
        var orders = JsonDocument.Parse(server.Spec.OrdersJson).RootElement;
        var matchId = orders.GetProperty("match").GetString()!;
        Assert.Equal(2, orders.GetProperty("team").GetInt32());
        Assert.Equal(5, orders.GetProperty("wins").GetInt32());
        var seats = orders.GetProperty("seats").EnumerateArray().ToDictionary(x => x.GetProperty("account").GetString()!, x => x.GetProperty("target").GetInt32());
        Assert.Equal((seats[annId] / 2) * 2, seats[annId]);
        Assert.Equal(seats[annId] + 1, seats[boId]);
        Assert.Equal(seats[cyId] + 1, seats[diId]);
        var key = await ReadyServer(matchId);
        foreach (var l in new[] { ann, bo, cy, di })
        {
            Assert.Equal(2, (await l.Wait("ready")).GetProperty("team").GetInt32());
        }

        // Di leaves and Cy rides on short; Ann and Bo win.
        var annLane = seats[annId] < 2 ? "A" : "B";
        var cyLane = annLane == "A" ? "B" : "A";
        var body = Encoding.UTF8.GetBytes($$"""
            {"match":"{{matchId}}","build":"0.25.0","mode":"ranked","reason":"complete","cause":"","winner":"{{annLane}}","score":[5,3],
             "digest":"d","players":[
              {"account":"{{annId}}","lane":"{{annLane}}","seat":"primary","outcome":"win"},
              {"account":"{{boId}}","lane":"{{annLane}}","seat":"second","outcome":"win"},
              {"account":"{{cyId}}","lane":"{{cyLane}}","seat":"primary","outcome":"loss"},
              {"account":"{{diId}}","lane":"{{cyLane}}","seat":"second","outcome":"left"}],
             "seconds":300,"world":"w","tickets_refused":0,"sent_at":1}
            """);
        Assert.Equal(HttpStatusCode.OK, (await Post($"/v1/matches/{matchId}/result", body, ServerSignature.For(B64Url.Decode(key), body))).StatusCode);

        // The 2v2 ladder as openskill.py has it, fresh pairs; Cy spared (no games), the 1v1 ladder untouched.
        var after = new OpenSkill().Rate([[OpenSkill.Fresh, OpenSkill.Fresh], [OpenSkill.Fresh, OpenSkill.Fresh]], [0, 1]);
        await using var sql = new SqlConnection(api.AdminConnection);
        await sql.OpenAsync(Ct);
        async Task<(double Mu, double Sigma, int Games)?> Row(string id, string ladder)
        {
            await using var cmd = new SqlCommand("SELECT Mu, Sigma, Games FROM Ratings WHERE SteamId = @id AND Ladder = @l", sql);
            cmd.Parameters.AddWithValue("@id", id);
            cmd.Parameters.AddWithValue("@l", ladder);
            await using var r = await cmd.ExecuteReaderAsync(Ct);
            return await r.ReadAsync(Ct) ? (r.GetDouble(0), r.GetDouble(1), r.GetInt32(2)) : null;
        }
        Assert.Equal(after[0][0].Mu, (await Row(annId, "ranked_2v2"))!.Value.Mu, 1e-6);
        Assert.Equal(after[0][1].Sigma, (await Row(boId, "ranked_2v2"))!.Value.Sigma, 1e-6);
        Assert.Equal(after[1][1].Mu, (await Row(diId, "ranked_2v2"))!.Value.Mu, 1e-6);
        var cyRow = await Row(cyId, "ranked_2v2");
        Assert.True(cyRow is null || (cyRow.Value.Games == 0 && Math.Abs(cyRow.Value.Mu - OpenSkill.Mu0) < 1e-9));
        Assert.Null(await Row(annId, "ranked"));

        var cyMatch = await Json(await cyHttp.GetAsync($"/v1/matches/{matchId}", Ct));
        Assert.True(cyMatch.GetProperty("spared").GetBoolean());
        Assert.Equal(JsonValueKind.Null, cyMatch.GetProperty("rating").ValueKind);
        var me = await Json(await annHttp.GetAsync("/v1/ranked/me", Ct));
        Assert.Equal("Unranked · 1/5", me.GetProperty("label_2v2").GetString());
        Assert.Equal("Unranked · 0/5", me.GetProperty("label").GetString());
        var history = await Json(await cyHttp.GetAsync("/v1/history?mode=ranked&team=2", Ct));
        var h = history.GetProperty("matches")[0];
        Assert.True(h.GetProperty("spared").GetBoolean());
        Assert.Equal(["Di"], h.GetProperty("partners").EnumerateArray().Select(x => x.GetString()));
    }

    [Fact]
    public async Task A_casual_decline_puts_the_other_back_and_a_rematch_rides_the_same_server()
    {
        await Open("casual");
        var (cy, cyHttp, cyId) = await Connect("Cy");
        var (di, _, diId) = await Connect("Di");
        await using var _c = cy;
        await using var _d = di;
        await cy.Say(new { op = "join", queues = new[] { "casual" } });
        await di.Say(new { op = "join", queues = new[] { "casual" } });
        await cy.Wait("found");
        await di.Wait("found");
        await cy.Say(new { op = "decline" });
        Assert.Equal("Removed from queue.", (await cy.Wait("removed")).GetProperty("message").GetString());
        Assert.Equal("Opponent didn't accept. Back in queue.", (await di.Wait("requeued")).GetProperty("message").GetString());
        // The server started for the prompt is voided, and removed, once the prompt fails.
        var admin = await api.AdminAsync();
        var voided = await Soon(async () => (await Json(await admin.GetAsync($"/v1/admin/players/{cyId}", Ct))).GetProperty("matches")
            .EnumerateArray().FirstOrDefault(m => m.GetProperty("state").GetString() == "void") is { ValueKind: JsonValueKind.Object } m ? (object)m : null);
        var first = ((JsonElement)voided).GetProperty("match").GetString()!;
        Assert.False(api.Servers.Servers.ContainsKey(MatchIds.ServerName(first)));

        // No cooldown: Cy queues again at once and is paired with Di.
        await cy.Say(new { op = "join", queues = new[] { "casual" } });
        await cy.Wait("found");
        await di.Wait("found");
        await cy.Say(new { op = "accept" });
        await di.Say(new { op = "accept" });
        var server = (await Soon(() => ServerFor(cyId) is { } x ? (object)x : null) as (Servers.ServerSpec Spec, Servers.ServerInfo Info)?)!.Value;
        var orders = JsonDocument.Parse(server.Spec.OrdersJson).RootElement;
        var matchId = orders.GetProperty("match").GetString()!;
        Assert.Equal(3, orders.GetProperty("wins").GetInt32());
        Assert.Equal($"http://service.test/v1/servers/{matchId}/rematch", orders.GetProperty("rematch_url").GetString());
        var key = await ReadyServer(matchId);
        await cy.Wait("ready");
        await di.Wait("ready");
        var aIsCy = orders.GetProperty("seats")[0].GetProperty("account").GetString() == cyId;
        var (laneA, laneB) = aIsCy ? (cyId, diId) : (diId, cyId);
        Assert.Equal(HttpStatusCode.OK, (await Result($"/v1/matches/{matchId}/result", matchId, key, "casual", "A", 3, 1,
            (laneA, "win"), (laneB, "loss"))).StatusCode);

        // Both pressed REMATCH: the server asks for the next leg, signed with the key it still holds.
        var note = Encoding.UTF8.GetBytes($$"""{"match":"{{matchId}}","leg":2}""");
        var leg = await Json(await Post($"/v1/servers/{matchId}/rematch", note, ServerSignature.For(B64Url.Decode(key), note)));
        Assert.Equal($"{matchId}-2", leg.GetProperty("match").GetString());
        Assert.Equal($"http://service.test/v1/matches/{matchId}-2/result", leg.GetProperty("report_url").GetString());
        var twice = await Json(await Post($"/v1/servers/{matchId}/rematch", note, ServerSignature.For(B64Url.Decode(key), note)));
        Assert.Equal("already", twice.GetProperty("why").GetString());
        // Unsigned, or a leg that skips ahead, is refused.
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post($"/v1/servers/{matchId}/rematch", note, null)).StatusCode);
        var skip = Encoding.UTF8.GetBytes($$"""{"match":"{{matchId}}","leg":4}""");
        Assert.Equal(HttpStatusCode.Conflict, (await Post($"/v1/servers/{matchId}/rematch", skip, ServerSignature.For(B64Url.Decode(key), skip))).StatusCode);

        Assert.Equal(HttpStatusCode.OK, (await Result($"/v1/matches/{matchId}-2/result", $"{matchId}-2", key, "casual", "B", 2, 3,
            (laneA, "loss"), (laneB, "win"))).StatusCode);
        var history = await Json(await cyHttp.GetAsync("/v1/history?mode=casual", Ct));
        Assert.Equal([$"{matchId}-2", matchId], history.GetProperty("matches").EnumerateArray().Take(2).Select(m => m.GetProperty("match").GetString()));
        Assert.Equal(JsonValueKind.Null, history.GetProperty("matches")[0].GetProperty("rating").ValueKind);
        var me = await Json(await cyHttp.GetAsync("/v1/ranked/me", Ct));
        Assert.Equal(1, me.GetProperty("casual").GetProperty("wins").GetInt32());
        Assert.Equal(1, me.GetProperty("casual").GetProperty("losses").GetInt32());
        // Casual moves no rating.
        Assert.Equal(0, me.GetProperty("ranked").GetProperty("games").GetInt32());
    }

    [Fact]
    public async Task An_old_build_connects_but_cannot_queue()
    {
        await Open("casual");
        var id = ApiFixture.NewSteamId();
        var (_, body) = await api.SignInAsync(id, "Old");
        var client = api.Factory.Server.CreateWebSocketClient();
        client.ConfigureRequest = r => r.Headers.Authorization = $"Bearer {body.GetProperty("token").GetString()}";
        await using var line = new Line(await client.ConnectAsync(new Uri("ws://localhost/v1/queue?build=0.24.9"), Ct));
        var hello = await line.Wait("hello");
        Assert.False(hello.GetProperty("can_queue").GetBoolean());
        await line.Say(new { op = "join", queues = new[] { "casual" } });
        Assert.Equal("Update the game.", (await line.Wait("error")).GetProperty("message").GetString());
    }

    [Fact]
    public async Task The_top_100_is_best_first_names_its_champions_by_place_and_hides_the_banned()
    {
        var ids = Enumerable.Range(0, 4).Select(_ => ApiFixture.NewSteamId()).ToList();
        await using (var sql = new SqlConnection(api.AdminConnection))
        {
            await sql.OpenAsync(Ct);
            var rows = new (double Mu, double Sigma, int Games)[] { (45, 1.5, 40), (30, 2, 20), (50, 1, 90), (28, 3, 3) };
            for (var i = 0; i < ids.Count; i++)
            {
                await using var cmd = new SqlCommand("""
                    INSERT INTO Players (SteamId, Persona, FirstSeen, LastSeen, LastBuild) VALUES (@id, @p, SYSDATETIMEOFFSET(), SYSDATETIMEOFFSET(), '0.25.0');
                    INSERT INTO Ratings (SteamId, Ladder, Mu, Sigma, Games, Wins, Losses, LastPlayed) VALUES (@id, 'ranked', @mu, @sigma, @g, @g, 0, SYSDATETIMEOFFSET());
                    """, sql);
                cmd.Parameters.AddWithValue("@id", ids[i]);
                cmd.Parameters.AddWithValue("@p", $"Board{i}");
                cmd.Parameters.AddWithValue("@mu", rows[i].Mu);
                cmd.Parameters.AddWithValue("@sigma", rows[i].Sigma);
                cmd.Parameters.AddWithValue("@g", rows[i].Games);
                await cmd.ExecuteNonQueryAsync(Ct);
            }
        }
        var admin = await api.AdminAsync();
        (await admin.PostAsJsonAsync("/v1/admin/bans", new { steam_id = ids[2], reason = "Board test." }, Ct)).EnsureSuccessStatusCode();
        var (http, _) = await api.SignInAsync(ids[1], "Board1");
        var top = await Json(await http.GetAsync("/v1/ranked/top", Ct));
        var names = top.GetProperty("top").EnumerateArray().Select(r => r.GetProperty("persona").GetString()).ToList();
        // Board2 is banned, Board3 still in placements.
        Assert.Equal(["Board0", "Board1"], names.Where(n => n!.StartsWith("Board")));
        Assert.Equal("Champion · 1st", top.GetProperty("top")[0].GetProperty("label").GetString());
        Assert.Equal("Board1", top.GetProperty("me").GetProperty("persona").GetString());
        Assert.Equal(2, top.GetProperty("me").GetProperty("place").GetInt32());
        var me = await Json(await http.GetAsync("/v1/ranked/me", Ct));
        // mu 30, sigma 2: an estimate of 24, the twelfth step.
        Assert.Equal("Knight I", me.GetProperty("label").GetString());
    }

    private Task<HttpResponseMessage> Post(string path, byte[] body, string? signature)
    {
        var req = new HttpRequestMessage(HttpMethod.Post, path) { Content = new ByteArrayContent(body) };
        req.Content.Headers.ContentType = new System.Net.Http.Headers.MediaTypeHeaderValue("application/json");
        if (signature is not null)
        {
            req.Headers.Add(ServerSignature.Header, signature);
        }
        return api.Client().SendAsync(req, Ct);
    }
}
