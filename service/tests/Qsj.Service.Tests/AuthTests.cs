using System.Net;
using System.Text.Json;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.JsonWebTokens;
using Qsj.Service.Auth;
using Qsj.Service.Game;

namespace Qsj.Service.Tests;

/// <summary>Steam's answers, the service's tokens, persona names.</summary>
public sealed class AuthTests
{
    private const string Ann = "76561198000000001";

    private static JsonElement Json(string s) => JsonDocument.Parse(s).RootElement;

    [Fact]
    public void Steams_OK_names_the_account()
    {
        var (id, why) = Tickets.ReadAuthenticate(Json(
            $$$$"""{"response":{"params":{"result":"OK","steamid":"{{{{Ann}}}}","ownersteamid":"{{{{Ann}}}}","vacbanned":false,"publisherbanned":false}}}"""));
        Assert.Equal(Ann, id);
        Assert.Equal("", why);
    }

    [Theory]
    [InlineData("""{"response":{"error":{"errorcode":101,"errordesc":"Invalid ticket"}}}""", "steam: Invalid ticket")]
    [InlineData("""{"response":{"params":{"result":"OK","steamid":"7656119800000000","publisherbanned":false}}}""", "steam: no steamid")]
    [InlineData("""{"response":{"params":{"result":"OK","steamid":"76561198000000001","publisherbanned":true}}}""", "steam: publisher banned")]
    [InlineData("""{"response":{"params":{"result":"Denied","steamid":"76561198000000001"}}}""", "steam: not OK")]
    [InlineData("""{"nothing":1}""", "no response")]
    public void Steams_refusals_name_no_account(string answer, string why)
    {
        var (id, got) = Tickets.ReadAuthenticate(Json(answer));
        Assert.Equal("", id);
        Assert.Equal(why, got);
    }

    [Fact]
    public void A_persona_comes_from_the_right_player_and_loses_control_characters()
    {
        var answer = Json($$$$"""{"response":{"players":[{"steamid":"76561198000000009","personaname":"Other"},{"steamid":"{{{{Ann}}}}","personaname":"Ann‮gnalb\u0007"}]}}""");
        Assert.Equal("Anngnalb", Tickets.ReadPersona(answer, Ann));
        Assert.Equal("", Tickets.ReadPersona(Json("""{"response":{"players":[]}}"""), Ann));
        Assert.Equal(32, Personas.Clean(new string('x', 40)).Length);
        Assert.Equal("Rider0001", Personas.Fallback(Ann));
    }

    [Theory]
    [InlineData("14000000aabbccdd", true)]
    [InlineData("14000000aabbccd", false)]
    [InlineData("14000000aabbccdg", false)]
    [InlineData("1400&key=x", false)]
    [InlineData("", false)]
    public void Only_hex_reaches_steam(string ticket, bool ok) => Assert.Equal(ok, Tickets.LooksLikeHex(ticket));

    [Theory]
    [InlineData("76561198000000001", true)]
    [InlineData("76561190000000001", true)]
    [InlineData("109775240000000001", false)]
    [InlineData("7656119800000000x", false)]
    [InlineData("12345678901234567", false)]
    public void A_steamid_is_an_individual_account(string id, bool ok) => Assert.Equal(ok, Tickets.IsSteamId(id));

    [Fact]
    public async Task Steams_web_api_is_asked_for_the_account_then_its_name()
    {
        var asked = new List<string>();
        var http = new HttpClient(new Stub(req =>
        {
            asked.Add(req.RequestUri!.AbsolutePath);
            return req.RequestUri.AbsolutePath.Contains("AuthenticateUserTicket")
                ? $$$$"""{"response":{"params":{"result":"OK","steamid":"{{{{Ann}}}}","publisherbanned":false}}}"""
                : $$$$"""{"response":{"players":[{"steamid":"{{{{Ann}}}}","personaname":"Ann"}]}}""";
        }));
        var steam = new SteamWebApi(http, Options.Create(new SteamOptions { WebApiKey = "KEY" }), NullLogger<SteamWebApi>.Instance);
        var who = await steam.VerifyAsync("14000000aabbccdd", TestContext.Current.CancellationToken);
        Assert.True(who.Ok);
        Assert.Equal(Ann, who.SteamId);
        Assert.Equal("Ann", who.Persona);
        Assert.Equal(["/ISteamUserAuth/AuthenticateUserTicket/v1/", "/ISteamUser/GetPlayerSummaries/v2/"], asked);
    }

    [Fact]
    public async Task A_bad_ticket_never_reaches_steam_and_no_key_refuses_everyone()
    {
        var calls = 0;
        var http = new HttpClient(new Stub(_ => { calls++; return "{}"; }));
        var withKey = new SteamWebApi(http, Options.Create(new SteamOptions { WebApiKey = "KEY" }), NullLogger<SteamWebApi>.Instance);
        Assert.False((await withKey.VerifyAsync("not hex at all", TestContext.Current.CancellationToken)).Ok);
        var noKey = new SteamWebApi(http, Options.Create(new SteamOptions()), NullLogger<SteamWebApi>.Instance);
        Assert.Equal("no key", (await noKey.VerifyAsync("14000000aabbccdd", TestContext.Current.CancellationToken)).Why);
        Assert.Equal(0, calls);
    }

    [Fact]
    public async Task Fake_steam_takes_only_its_own_form()
    {
        var fake = new FakeSteam();
        var who = await fake.VerifyAsync($"fake:{Ann}:Ann", TestContext.Current.CancellationToken);
        Assert.Equal((true, Ann, "Ann"), (who.Ok, who.SteamId, who.Persona));
        Assert.False((await fake.VerifyAsync("14000000aabbccdd", TestContext.Current.CancellationToken)).Ok);
        Assert.False((await fake.VerifyAsync("fake:123:Ann", TestContext.Current.CancellationToken)).Ok);
    }

    [Fact]
    public async Task A_player_token_validates_with_its_key_and_nothing_else()
    {
        var o = new TokenOptions { SigningKey = B64Url.Encode(JoinTickets.NewKey()) };
        var tokens = new PlayerTokens(Options.Create(o), TimeProvider.System);
        var (token, expires) = tokens.Issue(Ann, "Ann");
        Assert.InRange((expires - DateTimeOffset.UtcNow).TotalMinutes, 59, 61);
        var handler = new JsonWebTokenHandler();
        var ok = await handler.ValidateTokenAsync(token, tokens.Validation());
        Assert.True(ok.IsValid);
        Assert.Equal(Ann, ok.ClaimsIdentity.Name);

        var other = new PlayerTokens(Options.Create(new TokenOptions { SigningKey = B64Url.Encode(JoinTickets.NewKey()) }), TimeProvider.System);
        Assert.False((await handler.ValidateTokenAsync(token, other.Validation())).IsValid);
        // A dev admin token is not a player token.
        var dev = PlayerTokens.IssueDevAdmin("a dev passphrase", "Admin", TimeProvider.System);
        Assert.False((await handler.ValidateTokenAsync(dev, tokens.Validation())).IsValid);
    }

    [Fact]
    public void A_short_signing_key_is_refused() =>
        Assert.Throws<InvalidOperationException>(() => PlayerTokens.KeyFrom(B64Url.Encode(new byte[16])));

    private sealed class Stub(Func<HttpRequestMessage, string> answer) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(answer(request)) });
    }
}
