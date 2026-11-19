using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Qsj.Service.Data;
using Qsj.Service.Game;
using Qsj.Service.Servers;
using Testcontainers.MsSql;

namespace Qsj.Service.IntegrationTests;

/// <summary>
/// A real SQL Server in a container (Testcontainers), migrated by the service's own --migrate code
/// as the administrator, and the service run against it as the read/write login the migration made:
/// the same split Azure has, where the service's identity can read and write rows and nothing more.
/// Steam is the local stand-in and game servers live in memory.
/// </summary>
public sealed class ApiFixture : IAsyncLifetime
{
    /// <summary>Pinned, and the same image deploy/compose/compose.yaml runs.</summary>
    public const string SqlImage = "mcr.microsoft.com/mssql/server:2022-CU28-ubuntu-22.04";

    public const string DevKey = "integration-dev-admin-key-0123456789abcdef";
    public const string ServiceLogin = "qsj_service";
    public readonly string ServicePassword = "Svc!" + Convert.ToHexString(RandomNumberGenerator.GetBytes(12));

    private readonly MsSqlContainer _sql = new MsSqlBuilder(SqlImage).Build();
    private WebApplicationFactory<Program>? _factory;

    public string AdminConnection { get; private set; } = "";
    public string ServiceConnection { get; private set; } = "";
    public WebApplicationFactory<Program> Factory => _factory!;
    public FakeProvisioner Servers => Factory.Services.GetRequiredService<FakeProvisioner>();

    public async ValueTask InitializeAsync()
    {
        await _sql.StartAsync();
        var admin = new SqlConnectionStringBuilder(_sql.GetConnectionString()) { InitialCatalog = "qsj" };
        AdminConnection = admin.ConnectionString;
        ServiceConnection = new SqlConnectionStringBuilder(AdminConnection) { UserID = ServiceLogin, Password = ServicePassword }.ConnectionString;

        // --migrate, as the administrator.
        var host = Host.CreateApplicationBuilder();
        host.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["ConnectionStrings:Sql"] = AdminConnection,
            ["Sql:ServiceLogin"] = ServiceLogin,
            ["Sql:ServicePassword"] = ServicePassword,
        });
        Setup.Core(host.Services, host.Configuration);
        Setup.Database(host.Services, host.Configuration);
        using (var built = host.Build())
        {
            Assert.Equal(0, await Migrator.RunAsync(built.Services, CancellationToken.None));
        }

        _factory = new WebApplicationFactory<Program>().WithWebHostBuilder(b =>
        {
            b.UseSetting("ConnectionStrings:Sql", ServiceConnection);
            b.UseSetting("Qsj:Environment", "local");
            b.UseSetting("Qsj:PublicUrl", "http://service.test");
            b.UseSetting("Steam:Fake", "true");
            b.UseSetting("Tokens:SigningKey", B64Url.Encode(RandomNumberGenerator.GetBytes(32)));
            b.UseSetting("Admin:DevKey", DevKey);
            b.UseSetting("Servers:Provisioner", "fake");
            b.UseSetting("Servers:SweepSec", "86400");
            b.UseSetting("Limits:AuthPerMinute", "1000");
            b.UseSetting("Game:Build", "0.25.0");
            b.UseSetting("Game:MinBuild", "0.25.0");
        });
        _ = Factory.Server;
    }

    public async ValueTask DisposeAsync()
    {
        if (_factory is not null)
        {
            await _factory.DisposeAsync();
        }
        await _sql.DisposeAsync();
    }

    public HttpClient Client(string? bearer = null)
    {
        var c = Factory.CreateClient();
        if (bearer is not null)
        {
            c.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", bearer);
        }
        return c;
    }

    public async Task<HttpClient> AdminAsync()
    {
        var res = await Client().PostAsJsonAsync("/v1/admin/dev-token", new { key = DevKey });
        res.EnsureSuccessStatusCode();
        return Client((await res.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString());
    }

    public async Task<(HttpClient Client, JsonElement Body)> SignInAsync(string steamId, string persona, string build = "0.25.0")
    {
        var res = await Client().PostAsJsonAsync("/v1/auth/steam", new { ticket = $"fake:{steamId}:{persona}", build });
        res.EnsureSuccessStatusCode();
        var body = await res.Content.ReadFromJsonAsync<JsonElement>();
        return (Client(body.GetProperty("token").GetString()), body);
    }

    private static int _next;

    /// <summary>A SteamID no other test uses.</summary>
    public static string NewSteamId() => "765611980" + Interlocked.Increment(ref _next).ToString("D8");
}
