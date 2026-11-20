using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.Data.SqlClient;
using Qsj.Service.Game;
using Qsj.Service.Servers;

namespace Qsj.Service.IntegrationTests;

/// <summary>
/// The service end to end against SQL Server: sign-in, bans, admin, a test server's whole life
/// (start, ready, result), the caps, the queues' switches, the sweep, and the database user's limits.
/// One class, so the tests run in order against one database.
/// </summary>
public sealed class ServiceTests(ApiFixture api) : IClassFixture<ApiFixture>
{
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    private static async Task<JsonElement> Json(HttpResponseMessage res) => await res.Content.ReadFromJsonAsync<JsonElement>(Ct);

    [Fact]
    public async Task A_steam_sign_in_makes_a_player_and_a_token_that_reads_them()
    {
        var id = ApiFixture.NewSteamId();
        var (me, body) = await api.SignInAsync(id, "Ann");
        Assert.Equal(id, body.GetProperty("steam_id").GetString());
        Assert.Equal("Ann", body.GetProperty("persona").GetString());
        var who = await Json(await me.GetAsync("/v1/me", Ct));
        Assert.Equal(id, who.GetProperty("steam_id").GetString());
        Assert.Equal(0, who.GetProperty("matches").GetArrayLength());
        // A new name on Steam is the new name here.
        await api.SignInAsync(id, "Ann the Bold");
        Assert.Equal("Ann the Bold", (await Json(await me.GetAsync("/v1/me", Ct))).GetProperty("persona").GetString());
    }

    [Fact]
    public async Task An_old_build_is_told_to_update_and_a_bad_ticket_is_refused()
    {
        var old = await api.Client().PostAsJsonAsync("/v1/auth/steam", new { ticket = $"fake:{ApiFixture.NewSteamId()}:Old", build = "0.24.0" }, Ct);
        Assert.Equal((HttpStatusCode)426, old.StatusCode);
        Assert.Equal("Update the game.", (await Json(old)).GetProperty("message").GetString());
        var bad = await api.Client().PostAsJsonAsync("/v1/auth/steam", new { ticket = "14000000aabbccdd", build = "0.25.0" }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, bad.StatusCode);
        Assert.Equal("Steam sign-in failed.", (await Json(bad)).GetProperty("message").GetString());
        Assert.Equal(HttpStatusCode.Unauthorized, (await api.Client().GetAsync("/v1/me", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await api.Client("not.a.token").GetAsync("/v1/me", Ct)).StatusCode);
    }

    [Fact]
    public async Task The_admin_api_wants_the_admin_role_and_a_player_token_is_not_it()
    {
        Assert.Equal(HttpStatusCode.Unauthorized, (await api.Client().GetAsync("/v1/admin/whoami", Ct)).StatusCode);
        var (player, _) = await api.SignInAsync(ApiFixture.NewSteamId(), "Mal");
        Assert.Equal(HttpStatusCode.Unauthorized, (await player.GetAsync("/v1/admin/whoami", Ct)).StatusCode);
        var wrong = await api.Client().PostAsJsonAsync("/v1/admin/dev-token", new { key = "guess" }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, wrong.StatusCode);
        var admin = await api.AdminAsync();
        var who = await Json(await admin.GetAsync("/v1/admin/whoami", Ct));
        Assert.Equal("dev admin", who.GetProperty("name").GetString());
    }

    [Fact]
    public async Task A_ban_stops_a_sign_in_and_lifting_it_lets_them_back_with_both_recorded()
    {
        var id = ApiFixture.NewSteamId();
        await api.SignInAsync(id, "Cad");
        var admin = await api.AdminAsync();
        Assert.Equal(HttpStatusCode.BadRequest, (await admin.PostAsJsonAsync("/v1/admin/bans", new { steam_id = id, reason = "" }, Ct)).StatusCode);
        (await admin.PostAsJsonAsync("/v1/admin/bans", new { steam_id = id, reason = "Aimbot" }, Ct)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await admin.PostAsJsonAsync("/v1/admin/bans", new { steam_id = id, reason = "Again" }, Ct)).StatusCode);

        var refused = await api.Client().PostAsJsonAsync("/v1/auth/steam", new { ticket = $"fake:{id}:Cad", build = "0.25.0" }, Ct);
        Assert.Equal(HttpStatusCode.Forbidden, refused.StatusCode);
        // The reason goes with it (M26), as the queue page shows it.
        Assert.Equal("Banned. Aimbot", (await Json(refused)).GetProperty("message").GetString());
        var listed = await Json(await admin.GetAsync($"/v1/admin/players?q={id}", Ct));
        Assert.True(listed[0].GetProperty("banned").GetBoolean());

        (await admin.DeleteAsync($"/v1/admin/bans/{id}", Ct)).EnsureSuccessStatusCode();
        await api.SignInAsync(id, "Cad");
        var history = await Json(await admin.GetAsync($"/v1/admin/players/{id}", Ct));
        Assert.Equal("dev admin", history.GetProperty("bans")[0].GetProperty("lifted_by").GetString());
        var audit = (await Json(await admin.GetAsync("/v1/admin/audit", Ct))).EnumerateArray()
            .Where(a => a.GetProperty("target").GetString() == id).Select(a => a.GetProperty("action").GetString()).ToList();
        Assert.Equal(["unban", "ban"], audit);
    }

    [Fact]
    public async Task A_test_server_lives_its_whole_life_start_ready_result()
    {
        var ann = ApiFixture.NewSteamId();
        var bo = ApiFixture.NewSteamId();
        var (annClient, _) = await api.SignInAsync(ann, "Ann");
        var admin = await api.AdminAsync();

        var started = await Json(await admin.PostAsJsonAsync("/v1/admin/servers", new { accounts = new[] { ann, bo }, mode = "ranked", wins = 1 }, Ct));
        var id = started.GetProperty("match").GetString()!;
        Assert.True(MatchIds.IsValid(id));
        Assert.Equal("provisioning", started.GetProperty("state").GetString());

        // The server got its orders and its two keys, apart.
        var (spec, _) = api.Servers.Servers[MatchIds.ServerName(id)];
        var orders = JsonDocument.Parse(spec.OrdersJson).RootElement;
        Assert.Equal(id, orders.GetProperty("match").GetString());
        Assert.Equal("ranked", orders.GetProperty("mode").GetString());
        Assert.Equal(1, orders.GetProperty("wins").GetInt32());
        Assert.Equal($"http://service.test/v1/matches/{id}/result", orders.GetProperty("report_url").GetString());
        Assert.Equal($"http://service.test/v1/servers/{id}/ready", orders.GetProperty("ready_url").GetString());
        Assert.Equal([0, 2], orders.GetProperty("seats").EnumerateArray().Select(s => s.GetProperty("target").GetInt32()));
        Assert.DoesNotContain(spec.TicketKey, spec.OrdersJson);
        var ticketKey = B64Url.Decode(spec.TicketKey);
        var reportKey = B64Url.Decode(spec.ReportKey);
        Assert.NotEqual(ticketKey, reportKey);

        // Its tickets are signed with that match's key, name the right people and build.
        var tickets = started.GetProperty("tickets");
        var annTicket = tickets.GetProperty(ann).GetString()!;
        var signing = annTicket[..annTicket.LastIndexOf('.')];
        Assert.Equal(B64Url.Encode(System.Security.Cryptography.HMACSHA256.HashData(ticketKey, Encoding.ASCII.GetBytes(signing))), annTicket.Split('.')[2]);
        Assert.Equal("Ann", JoinTickets.Peek(annTicket)["name"].GetString());
        Assert.Equal("0.25.0", JoinTickets.Peek(annTicket)["bld"].GetString());
        Assert.Equal(Personas(bo), JoinTickets.Peek(tickets.GetProperty(bo).GetString()!)["name"].GetString());

        // Before it is ready, a player is told nothing of where it is.
        var early = await Json(await annClient.GetAsync($"/v1/matches/{id}", Ct));
        Assert.Equal("provisioning", early.GetProperty("state").GetString());
        Assert.Equal(JsonValueKind.Null, early.GetProperty("address").ValueKind);

        // The server says it is ready: unsigned, refused; signed, believed.
        var readyBody = Encoding.UTF8.GetBytes($$"""{"match":"{{id}}","build":"0.25.0","port":47910}""");
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post($"/v1/servers/{id}/ready", readyBody, null)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post($"/v1/servers/{id}/ready", readyBody, ServerSignature.For(ticketKey, readyBody))).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Post($"/v1/servers/{id}/ready", readyBody, ServerSignature.For(reportKey, readyBody))).StatusCode);
        var ready = await Json(await annClient.GetAsync($"/v1/matches/{id}", Ct));
        Assert.Equal("ready", ready.GetProperty("state").GetString());
        Assert.Equal(api.Servers.Servers[MatchIds.ServerName(id)].Info.Address, ready.GetProperty("address").GetString());
        Assert.Equal(id, JoinTickets.Peek(ready.GetProperty("ticket").GetString()!)["mid"].GetString());
        // Nobody else's match.
        var (stranger, _) = await api.SignInAsync(ApiFixture.NewSteamId(), "Odo");
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/v1/matches/{id}", Ct)).StatusCode);

        // The result, as dedicated_host.gd writes it.
        var result = Encoding.UTF8.GetBytes($$"""
            {"match":"{{id}}","build":"0.25.0","mode":"ranked","reason":"complete","cause":"","winner":"B","score":[0,1],
             "digest":"abc123","players":[{"account":"{{ann}}","lane":"A","seat":"primary","outcome":"loss"},
             {"account":"{{bo}}","lane":"B","seat":"primary","outcome":"win"}],"seconds":61,"world":"meadow, dusk","tickets_refused":0,"sent_at":1}
            """);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post($"/v1/matches/{id}/result", result, ServerSignature.For(reportKey, readyBody))).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await Post($"/v1/matches/{id}/result", result, ServerSignature.For(reportKey, result))).StatusCode);
        // A retry after a lost answer is thanked, not taken twice.
        var again = await Post($"/v1/matches/{id}/result", result, ServerSignature.For(reportKey, result));
        Assert.Equal("already taken", (await Json(again)).GetProperty("why").GetString());

        var record = await Json(await admin.GetAsync($"/v1/admin/matches/{id}", Ct));
        var summary = record.GetProperty("summary");
        Assert.Equal("concluded", summary.GetProperty("state").GetString());
        Assert.Equal("complete", summary.GetProperty("reason").GetString());
        Assert.Equal("B", summary.GetProperty("winner").GetString());
        Assert.Equal((0, 1), (summary.GetProperty("score_a").GetInt32(), summary.GetProperty("score_b").GetInt32()));
        Assert.Equal(["loss", "win"], record.GetProperty("players").EnumerateArray().Select(p => p.GetProperty("outcome").GetString()));
        Assert.Equal(["ready", "result"], record.GetProperty("notes").EnumerateArray().Select(n => n.GetProperty("kind").GetString()));
        Assert.Equal("loss", (await Json(await annClient.GetAsync("/v1/me", Ct))).GetProperty("matches")[0].GetProperty("outcome").GetString());

        // Over: no more tickets, and the keys are gone from the database.
        Assert.Equal(HttpStatusCode.NotFound, (await admin.GetAsync($"/v1/admin/servers/{id}/tickets", Ct)).StatusCode);
        await using var sql = new SqlConnection(api.AdminConnection);
        await sql.OpenAsync(Ct);
        await using var cmd = new SqlCommand("SELECT COUNT(*) FROM Matches WHERE Id = @id AND TicketKey IS NULL AND ReportKey IS NULL", sql);
        cmd.Parameters.AddWithValue("@id", id);
        Assert.Equal(1, (int)(await cmd.ExecuteScalarAsync(Ct))!);
    }

    [Fact]
    public async Task A_grand_tourney_test_server_carries_its_draw_and_takes_its_placings()
    {
        var ann = ApiFixture.NewSteamId();
        var bo = ApiFixture.NewSteamId();
        var (annClient, _) = await api.SignInAsync(ann, "Ann");
        var admin = await api.AdminAsync();
        var started = await Json(await admin.PostAsJsonAsync("/v1/admin/servers",
            new { accounts = new[] { ann, bo }, mode = "grand", grade = "royal", seed = 4242, names = new[] { "Ann", "Bo" } }, Ct));
        var id = started.GetProperty("match").GetString()!;

        // The orders: the people as entrants in order, the draw's rules and seed, no seats, three hours.
        var (spec, _) = api.Servers.Servers[MatchIds.ServerName(id)];
        var orders = JsonDocument.Parse(spec.OrdersJson).RootElement;
        Assert.Equal("grand", orders.GetProperty("mode").GetString());
        Assert.Equal(0, orders.GetProperty("seats").GetArrayLength());
        Assert.Equal([ann, bo], orders.GetProperty("entrants").EnumerateArray().Select(e => e.GetProperty("account").GetString()));
        Assert.Equal(["Ann", "Bo"], orders.GetProperty("entrants").EnumerateArray().Select(e => e.GetProperty("name").GetString()));
        var draw = orders.GetProperty("tourney");
        Assert.Equal(4242, draw.GetProperty("seed").GetInt32());
        Assert.Equal("royal", draw.GetProperty("config").GetProperty("grade").GetString());
        Assert.Equal(2, draw.GetProperty("config").GetProperty("online").GetInt32());
        Assert.True(draw.GetProperty("config").GetProperty("final_bo5").GetBoolean());
        Assert.Equal(3 * 3600, orders.GetProperty("lifetime_sec").GetInt32());
        Assert.Equal(2, started.GetProperty("tickets").EnumerateObject().Count());

        var reportKey = B64Url.Decode(spec.ReportKey);
        var readyBody = Encoding.UTF8.GetBytes($$"""{"match":"{{id}}","build":"0.25.0","port":47910}""");
        Assert.Equal(HttpStatusCode.OK, (await Post($"/v1/servers/{id}/ready", readyBody, ServerSignature.For(reportKey, readyBody))).StatusCode);
        // The report, as grand_host.gd writes it: every person's placing.
        var result = Encoding.UTF8.GetBytes($$"""
            {"match":"{{id}}","leg":1,"build":"0.25.0","mode":"grand","reason":"complete","cause":"","winner":"","score":[],
             "digest":"b4c0ffee0001","champion":"Ann","players":[{"account":"{{ann}}","lane":"","seat":"entrant","outcome":"placed","placing":1},
             {"account":"{{bo}}","lane":"","seat":"entrant","outcome":"left","placing":4,"knight":"k012"}],
             "rides":4,"seconds":1800,"world":"The Royal Tourney at Lagspike","tickets_refused":0,"sent_at":1}
            """);
        Assert.Equal(HttpStatusCode.OK, (await Post($"/v1/matches/{id}/result", result, ServerSignature.For(reportKey, result))).StatusCode);
        var record = await Json(await admin.GetAsync($"/v1/admin/matches/{id}", Ct));
        Assert.Equal("concluded", record.GetProperty("summary").GetProperty("state").GetString());
        Assert.Equal("grand", record.GetProperty("summary").GetProperty("mode").GetString());
        var players = record.GetProperty("players").EnumerateArray().ToList();
        Assert.Equal([1, 4], players.Select(p => p.GetProperty("placing").GetInt32()));
        Assert.Equal(["placed", "left"], players.Select(p => p.GetProperty("outcome").GetString()));
        Assert.Equal("k012", players[1].GetProperty("knight").GetString());
        // A test server's tourney is not the online record: only the lobbies' are.
        var me = await Json(await annClient.GetAsync("/v1/ranked/me", Ct));
        Assert.Equal(0, me.GetProperty("grand").GetProperty("entered").GetInt32());
    }

    [Fact]
    public async Task The_cap_says_servers_busy_and_a_stop_voids_the_match()
    {
        var admin = await api.AdminAsync();
        var before = await Json(await admin.GetAsync("/v1/admin/caps", Ct));
        var live = (await Json(await admin.GetAsync("/v1/admin/servers", Ct))).GetProperty("matches").EnumerateArray()
            .Count(m => m.GetProperty("summary").GetProperty("state").GetString() is "provisioning" or "ready");
        (await admin.PutAsJsonAsync("/v1/admin/caps", new { max_servers = live + 1, joust_lifetime_sec = 3600 }, Ct)).EnsureSuccessStatusCode();
        try
        {
            var first = await admin.PostAsJsonAsync("/v1/admin/servers", new { accounts = new[] { ApiFixture.NewSteamId(), ApiFixture.NewSteamId() } }, Ct);
            first.EnsureSuccessStatusCode();
            var id = (await Json(first)).GetProperty("match").GetString()!;
            Assert.Contains("\"lifetime_sec\":3600", api.Servers.Servers[MatchIds.ServerName(id)].Spec.OrdersJson);

            var second = await admin.PostAsJsonAsync("/v1/admin/servers", new { accounts = new[] { ApiFixture.NewSteamId(), ApiFixture.NewSteamId() } }, Ct);
            Assert.Equal(HttpStatusCode.ServiceUnavailable, second.StatusCode);
            Assert.Equal("Servers busy.", (await Json(second)).GetProperty("message").GetString());

            (await admin.DeleteAsync($"/v1/admin/servers/{id}", Ct)).EnsureSuccessStatusCode();
            Assert.False(api.Servers.Servers.ContainsKey(MatchIds.ServerName(id)));
            var stopped = (await Json(await admin.GetAsync($"/v1/admin/matches/{id}", Ct))).GetProperty("summary");
            Assert.Equal("void", stopped.GetProperty("state").GetString());
            Assert.Equal("stopped by dev admin", stopped.GetProperty("cause").GetString());
        }
        finally
        {
            (await admin.PutAsJsonAsync("/v1/admin/caps", before, Ct)).EnsureSuccessStatusCode();
        }
        Assert.Equal(HttpStatusCode.BadRequest, (await admin.PutAsJsonAsync("/v1/admin/caps", new { max_servers = 4, joust_lifetime_sec = 10 }, Ct)).StatusCode);
    }

    [Fact]
    public async Task A_bad_start_is_refused_with_a_line()
    {
        var admin = await api.AdminAsync();
        var one = await admin.PostAsJsonAsync("/v1/admin/servers", new { accounts = new[] { ApiFixture.NewSteamId() } }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, one.StatusCode);
        var notSteam = await admin.PostAsJsonAsync("/v1/admin/servers", new { accounts = new[] { "1", "2" } }, Ct);
        Assert.Equal("Not a SteamID.", (await Json(notSteam)).GetProperty("message").GetString());

        api.Servers.FailNextCreate = "quota";
        var failed = await admin.PostAsJsonAsync("/v1/admin/servers", new { accounts = new[] { ApiFixture.NewSteamId(), ApiFixture.NewSteamId() } }, Ct);
        Assert.Equal("Server failed to start.", (await Json(failed)).GetProperty("message").GetString());
        var last = (await Json(await admin.GetAsync("/v1/admin/matches?limit=1", Ct)))[0];
        Assert.Equal("failed", last.GetProperty("state").GetString());
    }

    [Fact]
    public async Task A_queue_switch_shows_on_the_status_at_once()
    {
        var admin = await api.AdminAsync();
        var status = await Json(await api.Client().GetAsync("/v1/status", Ct));
        Assert.False(status.GetProperty("queues").GetProperty("casual").GetProperty("open").GetBoolean());
        Assert.Equal("Not open yet.", status.GetProperty("queues").GetProperty("casual").GetProperty("message").GetString());
        try
        {
            (await admin.PutAsJsonAsync("/v1/admin/queues/casual", new { open = true, message = "" }, Ct)).EnsureSuccessStatusCode();
            Assert.True((await Json(await api.Client().GetAsync("/v1/status", Ct))).GetProperty("queues").GetProperty("casual").GetProperty("open").GetBoolean());
        }
        finally
        {
            (await admin.PutAsJsonAsync("/v1/admin/queues/casual", new { open = false, message = "Not open yet." }, Ct)).EnsureSuccessStatusCode();
        }
        Assert.Equal(HttpStatusCode.BadRequest, (await admin.PutAsJsonAsync("/v1/admin/queues/bogus", new { open = true, message = "" }, Ct)).StatusCode);
    }

    [Fact]
    public async Task A_server_that_dies_without_a_word_is_voided_and_removed_by_the_sweep()
    {
        var admin = await api.AdminAsync();
        var started = await Json(await admin.PostAsJsonAsync("/v1/admin/servers", new { accounts = new[] { ApiFixture.NewSteamId(), ApiFixture.NewSteamId() } }, Ct));
        var id = started.GetProperty("match").GetString()!;
        var name = MatchIds.ServerName(id);
        // Just started and still running: the sweep leaves it alone.
        var first = await Json(await admin.PostAsync("/v1/admin/sweep", null, Ct));
        Assert.DoesNotContain(id, first.GetProperty("voided").EnumerateArray().Select(v => v.GetString()));

        // It disappears (a crash, a killed container). The service gives it two minutes from its start,
        // so this test reaches into the database to make it older.
        api.Servers.Servers.TryRemove(name, out _);
        await using (var sql = new SqlConnection(api.AdminConnection))
        {
            await sql.OpenAsync(Ct);
            await using var cmd = new SqlCommand("UPDATE Matches SET CreatedAt = DATEADD(minute, -5, CreatedAt) WHERE Id = @id", sql);
            cmd.Parameters.AddWithValue("@id", id);
            await cmd.ExecuteNonQueryAsync(Ct);
        }
        var swept = await Json(await admin.PostAsync("/v1/admin/sweep", null, Ct));
        Assert.Contains(id, swept.GetProperty("voided").EnumerateArray().Select(v => v.GetString()));
        var m = (await Json(await admin.GetAsync($"/v1/admin/matches/{id}", Ct))).GetProperty("summary");
        Assert.Equal(("void", "server lost"), (m.GetProperty("state").GetString(), m.GetProperty("cause").GetString()));

        // A server running for no live match (an orphan) is removed.
        await api.Servers.CreateAsync(new ServerSpec("m-orphan0000", "qsj-m-orphan0000", "{}", "k", "r", DateTimeOffset.UtcNow.AddHours(1)), Ct);
        var orphan = await Json(await admin.PostAsync("/v1/admin/sweep", null, Ct));
        Assert.Contains("qsj-m-orphan0000", orphan.GetProperty("removed").EnumerateArray().Select(v => v.GetString()));
    }

    [Fact]
    public async Task The_services_database_user_reads_and_writes_and_cannot_change_the_schema()
    {
        await using var sql = new SqlConnection(api.ServiceConnection);
        await sql.OpenAsync(Ct);
        await using (var read = new SqlCommand("SELECT COUNT(*) FROM Players", sql))
        {
            await read.ExecuteScalarAsync(Ct);
        }
        foreach (var ddl in new[] { "DROP TABLE Settings", "CREATE TABLE Sneaky (i int)", "ALTER TABLE Players ADD Sneaky int", "TRUNCATE TABLE Bans" })
        {
            await using var cmd = new SqlCommand(ddl, sql);
            var e = await Assert.ThrowsAsync<SqlException>(() => cmd.ExecuteNonQueryAsync(Ct));
            Assert.Contains(e.Number, new[] { 262, 1088, 3701, 4701, 4902 }); // permission denied, in its several forms
        }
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

    private static string Personas(string steamId) => Qsj.Service.Auth.Personas.Fallback(steamId);
}
