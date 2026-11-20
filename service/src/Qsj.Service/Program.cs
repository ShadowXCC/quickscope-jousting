using System.Text.Json;
using System.Threading.RateLimiting;
using Azure.Monitor.OpenTelemetry.AspNetCore;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Qsj.Service;
using Qsj.Service.Auth;
using Qsj.Service.Data;
using Qsj.Service.Queue;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

// The Quickscope Jousting service (M25, docs/DESIGN.md "Online play"). One image, three modes
// (and --probe, Compose's health check):
//   (none)      the web service: Steam sign-in, players, game servers, results, admin
//   --migrate   bring the schema up to date and make the service's database user, then exit
//   --janitor   remove finished and expired game servers, then exit (never opens the database)

// A health probe for Compose: the chiseled image has no shell or curl, so the service asks itself.
if (args.Contains("--probe"))
{
    var port = (Environment.GetEnvironmentVariable("ASPNETCORE_HTTP_PORTS") ?? "8080").Split(';')[0];
    using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(3) };
    try
    {
        return (await http.GetAsync($"http://127.0.0.1:{port}/healthz")).IsSuccessStatusCode ? 0 : 1;
    }
    catch (HttpRequestException)
    {
        return 1;
    }
    catch (TaskCanceledException)
    {
        return 1;
    }
}

if (args.Contains("--janitor"))
{
    var host = Host.CreateApplicationBuilder(args);
    Setup.Core(host.Services, host.Configuration);
    using var app = host.Build();
    var servers = app.Services.GetRequiredService<IServerProvisioner>();
    var grace = app.Services.GetRequiredService<IOptions<ServerOptions>>().Value.GraceSec;
    await Janitor.SweepAsync(servers, TimeProvider.System, grace, app.Services.GetRequiredService<ILoggerFactory>().CreateLogger("Qsj.Janitor"),
        CancellationToken.None);
    return 0;
}

if (args.Contains("--migrate"))
{
    var host = Host.CreateApplicationBuilder(args);
    Setup.Core(host.Services, host.Configuration);
    Setup.Database(host.Services, host.Configuration);
    using var app = host.Build();
    using (var scope = app.Services.CreateScope())
    {
        await Migrator.WaitForAsync(scope.ServiceProvider.GetRequiredService<QsjDb>(),
            app.Services.GetRequiredService<ILoggerFactory>().CreateLogger("Qsj.Migrate"), TimeSpan.FromMinutes(3), CancellationToken.None);
    }
    return await Migrator.RunAsync(app.Services, CancellationToken.None);
}

var builder = WebApplication.CreateBuilder(args);
Setup.Secrets(builder.Configuration);
Setup.Core(builder.Services, builder.Configuration);
Setup.Database(builder.Services, builder.Configuration);
Setup.Web(builder);
var web = builder.Build();
Setup.Check(web.Services);

web.UseForwardedHeaders();
web.Use(async (ctx, next) =>
{
    // The admin page: nothing from anywhere but here and Entra's sign-in, never in a frame.
    if (ctx.Request.Path.StartsWithSegments("/admin"))
    {
        ctx.Response.Headers.ContentSecurityPolicy =
            "default-src 'self'; connect-src 'self' https://login.microsoftonline.com; frame-ancestors 'none'; base-uri 'none'; form-action 'self'";
        ctx.Response.Headers.XContentTypeOptions = "nosniff";
        ctx.Response.Headers["Referrer-Policy"] = "no-referrer";
    }
    await next();
});
web.UseDefaultFiles();
web.UseStaticFiles();
web.UseAuthentication();
web.UseAuthorization();
web.UseRateLimiter();
// The queue's WebSocket (M26). The ping keeps the connection, and with it the replica, alive through
// Container Apps' ingress, which drops a connection idle for long.
web.UseWebSockets(new WebSocketOptions { KeepAliveInterval = TimeSpan.FromSeconds(20) });
Endpoints.Map(web);
await web.RunAsync();
return 0;

namespace Qsj.Service
{
    /// <summary>Wiring, shared by the three modes and the tests.</summary>
    public static class Setup
    {
        /// <summary>
        /// On Azure, the Steam Web API key and the token-signing key come from Key Vault at startup,
        /// read with the service's managed identity (Key Vault Secrets User on its resource group).
        /// A secret named Steam--WebApiKey is the setting Steam:WebApiKey. They are put there by
        /// tools/azure_secrets.sh, never by Terraform, so they are in no state file; a new value
        /// takes effect at the next restart.
        /// </summary>
        public static void Secrets(IConfigurationManager c)
        {
            var uri = c["KeyVault:Uri"];
            if (!string.IsNullOrEmpty(uri))
            {
                c.AddAzureKeyVault(new Uri(uri), new Azure.Identity.DefaultAzureCredential());
            }
        }

        /// <summary>Options and the provisioner: all the janitor needs.</summary>
        public static void Core(IServiceCollection s, IConfiguration c)
        {
            s.Configure<QsjOptions>(c.GetSection("Qsj"));
            s.Configure<SteamOptions>(c.GetSection("Steam"));
            s.Configure<TokenOptions>(c.GetSection("Tokens"));
            s.Configure<AdminOptions>(c.GetSection("Admin"));
            s.Configure<GameOptions>(c.GetSection("Game"));
            s.Configure<ServerOptions>(c.GetSection("Servers"));
            s.Configure<SqlOptions>(c.GetSection("Sql"));
            s.AddSingleton(TimeProvider.System);
            switch (c["Servers:Provisioner"] ?? "fake")
            {
                case "aci":
                    s.AddSingleton<IServerProvisioner, AciProvisioner>();
                    break;
                case "docker":
                    s.AddSingleton<IServerProvisioner, DockerProvisioner>();
                    break;
                default:
                    s.AddSingleton<FakeProvisioner>();
                    s.AddSingleton<IServerProvisioner>(sp => sp.GetRequiredService<FakeProvisioner>());
                    break;
            }
        }

        /// <summary>
        /// SQL Server, with retries: a paused Azure SQL free database answers "not available" while it
        /// resumes (about a minute), and EF's execution strategy retries through it.
        /// </summary>
        public static void Database(IServiceCollection s, IConfiguration c)
        {
            var cs = c.GetConnectionString("Sql") ?? throw new InvalidOperationException("No ConnectionStrings:Sql");
            s.AddDbContext<QsjDb>(o => o.UseSqlServer(cs, sql => sql.EnableRetryOnFailure(8, TimeSpan.FromSeconds(10), null)));
        }

        public static void Web(WebApplicationBuilder b)
        {
            var s = b.Services;
            var c = b.Configuration;
            s.AddMemoryCache();
            s.AddScoped<SettingsStore>();
            s.AddScoped<Fleet>();
            s.AddScoped<RankedBoard>();
            s.AddSingleton<PlayerTokens>();
            s.AddHostedService<FleetSweeper>();
            // The queues (M26): in memory, ticked twice a second while anybody is in them.
            s.Configure<QueueOptions>(c.GetSection("Queue"));
            s.AddSingleton<FleetMatchHost>();
            s.AddSingleton<IMatchHost>(sp => sp.GetRequiredService<FleetMatchHost>());
            s.AddSingleton<Matchmaker>(sp =>
            {
                var mm = ActivatorUtilities.CreateInstance<Matchmaker>(sp);
                // A Grand Tourney lobby and the joust queues don't mix (M27): asked lazily, since the
                // lobbies are built with the matchmaker in hand.
                mm.InLobby = id => sp.GetRequiredService<Qsj.Service.Grand.GrandLobbies>().Has(id);
                return mm;
            });
            // The Grand Tourney's lobbies (M27): in memory beside the queues, ticked by the same loop.
            s.Configure<Qsj.Service.Grand.GrandOptions>(c.GetSection("Grand"));
            s.AddSingleton<Qsj.Service.Grand.IGrandHost>(sp => sp.GetRequiredService<FleetMatchHost>());
            s.AddSingleton<Qsj.Service.Grand.GrandLobbies>();
            s.AddHostedService<MatchmakerLoop>();
            s.ConfigureHttpJsonOptions(o => o.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower);
            if (c.GetValue<bool>("Steam:Fake"))
            {
                s.AddSingleton<ISteamVerifier, FakeSteam>();
            }
            else
            {
                s.AddHttpClient<ISteamVerifier, SteamWebApi>(h => h.Timeout = TimeSpan.FromSeconds(10));
            }

            // Container Apps' ingress is the one proxy in front; the client address is the last it adds.
            s.Configure<ForwardedHeadersOptions>(o =>
            {
                o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
                o.KnownIPNetworks.Clear();
                o.KnownProxies.Clear();
                o.ForwardLimit = 1;
            });

            var auth = s.AddAuthentication();
            auth.AddJwtBearer(PlayerTokens.Scheme, _ => { });
            s.AddOptions<JwtBearerOptions>(PlayerTokens.Scheme).Configure<PlayerTokens>((o, tokens) =>
            {
                o.MapInboundClaims = false;
                o.TokenValidationParameters = tokens.Validation();
            });
            var adminSchemes = new List<string>();
            var tenant = c["Admin:TenantId"] ?? "";
            if (tenant != "")
            {
                // Entra ID: v2 access tokens for the admin app, carrying its Admin app role.
                auth.AddJwtBearer("Entra", o =>
                {
                    o.Authority = $"https://login.microsoftonline.com/{tenant}/v2.0";
                    o.MapInboundClaims = false;
                    o.TokenValidationParameters.ValidAudiences = new[] { c["Admin:ClientId"], c["Admin:AppIdUri"] }.Where(a => !string.IsNullOrEmpty(a));
                    o.TokenValidationParameters.ValidIssuer = $"https://login.microsoftonline.com/{tenant}/v2.0";
                    o.TokenValidationParameters.NameClaimType = "name";
                    o.TokenValidationParameters.RoleClaimType = "roles";
                });
                adminSchemes.Add("Entra");
            }
            var devKey = c["Admin:DevKey"] ?? "";
            if (devKey != "" && (c["Qsj:Environment"] ?? "local") == "local")
            {
                auth.AddJwtBearer(PlayerTokens.DevAdminScheme, o =>
                {
                    o.MapInboundClaims = false;
                    o.TokenValidationParameters = new()
                    {
                        ValidIssuer = PlayerTokens.DevAdminIssuer,
                        ValidAudience = PlayerTokens.DevAdminIssuer,
                        IssuerSigningKey = PlayerTokens.DevKeyFrom(devKey),
                        NameClaimType = "name",
                        RoleClaimType = "roles",
                    };
                });
                adminSchemes.Add(PlayerTokens.DevAdminScheme);
            }
            var role = c["Admin:Role"] ?? "Admin";
            s.AddAuthorization(o =>
            {
                o.AddPolicy(Endpoints.PlayerPolicy, p => p.AddAuthenticationSchemes(PlayerTokens.Scheme).RequireAuthenticatedUser().RequireClaim("sub"));
                o.AddPolicy(Endpoints.AdminPolicy, p =>
                {
                    if (adminSchemes.Count == 0)
                    {
                        // No admin sign-in configured: nobody is an admin.
                        p.RequireAssertion(_ => false);
                        return;
                    }
                    p.AddAuthenticationSchemes([.. adminSchemes]).RequireAuthenticatedUser().RequireRole(role);
                });
            });

            s.AddRateLimiter(o =>
            {
                o.RejectionStatusCode = 429;
                o.AddPolicy("auth", ctx => RateLimitPartition.GetFixedWindowLimiter(ctx.Connection.RemoteIpAddress?.ToString() ?? "?",
                    _ => new FixedWindowRateLimiterOptions { PermitLimit = c.GetValue("Limits:AuthPerMinute", 10), Window = TimeSpan.FromMinutes(1) }));
                o.AddPolicy("player", ctx => RateLimitPartition.GetFixedWindowLimiter(ctx.User.FindFirst("sub")?.Value ?? "?",
                    _ => new FixedWindowRateLimiterOptions { PermitLimit = c.GetValue("Limits:PlayerPerMinute", 60), Window = TimeSpan.FromMinutes(1) }));
            });

            if (!string.IsNullOrEmpty(c["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
            {
                s.AddOpenTelemetry().UseAzureMonitor();
            }
        }

        /// <summary>Refuses to start in a state that would be unsafe outside this machine.</summary>
        public static void Check(IServiceProvider sp)
        {
            var qsj = sp.GetRequiredService<IOptions<QsjOptions>>().Value;
            var steam = sp.GetRequiredService<IOptions<SteamOptions>>().Value;
            var admin = sp.GetRequiredService<IOptions<AdminOptions>>().Value;
            var servers = sp.GetRequiredService<IOptions<ServerOptions>>().Value;
            _ = sp.GetRequiredService<PlayerTokens>().Key; // throws without a 32-byte key
            if (!qsj.IsLocal)
            {
                if (steam.Fake)
                {
                    throw new InvalidOperationException("Fake Steam is for local runs only.");
                }
                if (admin.DevKey != "")
                {
                    throw new InvalidOperationException("The dev admin key is for local runs only.");
                }
                if (servers.Provisioner != "aci")
                {
                    throw new InvalidOperationException("A deployed service starts servers on Container Instances.");
                }
            }
        }
    }
}

public partial class Program;
