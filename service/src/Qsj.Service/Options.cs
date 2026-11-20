namespace Qsj.Service;

/// <summary>Where this service runs. Bound from the "Qsj" section.</summary>
public sealed class QsjOptions
{
    /// <summary>local (Compose and tests), dev or prod. Fake Steam and dev admin sign-in exist only in local.</summary>
    public string Environment { get; set; } = "local";

    /// <summary>How a game server reaches this service: the base of its report and ready URLs.</summary>
    public string PublicUrl { get; set; } = "http://localhost:8080";

    public bool IsLocal => Environment == "local";
}

/// <summary>Steam's Web API, which turns a client's ticket into a verified SteamID. Section "Steam".</summary>
public sealed class SteamOptions
{
    /// <summary>480 (Spacewar) until the game has its own App ID (docs/DESIGN.md, M23).</summary>
    public int AppId { get; set; } = 480;

    /// <summary>The identity string the client passes to GetAuthTicketForWebApi. Must match the client's.</summary>
    public string Identity { get; set; } = "qsj";

    /// <summary>The Web API key, from Key Vault. Never logged.</summary>
    public string WebApiKey { get; set; } = "";

    /// <summary>Local only: accept "fake:STEAMID:NAME" tickets instead of asking Steam.</summary>
    public bool Fake { get; set; }

    public string BaseUrl { get; set; } = "https://api.steampowered.com";
}

/// <summary>The service's own player tokens. Section "Tokens".</summary>
public sealed class TokenOptions
{
    /// <summary>base64url, at least 32 bytes, from Key Vault.</summary>
    public string SigningKey { get; set; } = "";

    public int Minutes { get; set; } = 60;
    public string Issuer { get; set; } = "qsj-service";
    public string Audience { get; set; } = "qsj-game";
}

/// <summary>Who may use the admin API and page. Section "Admin".</summary>
public sealed class AdminOptions
{
    /// <summary>The Entra tenant whose tokens are believed. Empty: no Entra sign-in (local).</summary>
    public string TenantId { get; set; } = "";

    /// <summary>The admin app registration's client id: the audience of its tokens, and the page's client.</summary>
    public string ClientId { get; set; } = "";

    /// <summary>The app's identifier URI (api://qsj-prod-admin), also accepted as an audience.</summary>
    public string AppIdUri { get; set; } = "";

    /// <summary>The app role an admin holds.</summary>
    public string Role { get; set; } = "Admin";

    /// <summary>Local only: a key that buys an admin token from /v1/admin/dev-token.</summary>
    public string DevKey { get; set; } = "";
}

/// <summary>Builds. Section "Game".</summary>
public sealed class GameOptions
{
    /// <summary>The build the game servers run, written into every ticket. A player on another build is refused.</summary>
    public string Build { get; set; } = "0.0.0";

    /// <summary>The oldest build allowed to sign in at all.</summary>
    public string MinBuild { get; set; } = "0.0.0";
}

/// <summary>Game servers: what they run and where. Section "Servers".</summary>
public sealed class ServerOptions
{
    /// <summary>aci (Azure Container Instances), docker (Compose) or fake (tests).</summary>
    public string Provisioner { get; set; } = "fake";

    /// <summary>The server image, e.g. acrqsj.azurecr.io/qsj-server:0.25.0.</summary>
    public string Image { get; set; } = "qsj-server:latest";

    /// <summary>Set by measurement at M24: 9% of a core and 178 MB during a match.</summary>
    public double Cpu { get; set; } = 1.0;
    public double MemoryGb { get; set; } = 1.0;
    public int Port { get; set; } = 47910;

    /// <summary>The caps' defaults until an admin changes them.</summary>
    public int MaxAtOnce { get; set; } = 4;
    public int JoustLifetimeSec { get; set; } = 5400;

    /// <summary>A Grand Tourney's most life (M27, planned at v0.22.2: about 3 h).</summary>
    public int TourneyLifetimeSec { get; set; } = 3 * 3600;

    /// <summary>A Grand Tourney's server waits this long after its ceremony for people to read the spoils and go.</summary>
    public int TourneyLingerSec { get; set; } = 120;

    public int JoinSec { get; set; } = 90;
    public int ReadySec { get; set; } = 30;
    public int ReturnSec { get; set; } = 60;
    public int LingerSec { get; set; } = 30;

    /// <summary>A server this long past its lifetime is gone, whatever it says.</summary>
    public int GraceSec { get; set; } = 300;

    /// <summary>How often a running service sweeps the fleet.</summary>
    public int SweepSec { get; set; } = 300;

    public AciOptions Aci { get; set; } = new();
    public DockerOptions Docker { get; set; } = new();
}

public sealed class AciOptions
{
    public string SubscriptionId { get; set; } = "";

    /// <summary>The servers group: the only one the service may create or delete in.</summary>
    public string ResourceGroup { get; set; } = "";

    public string Location { get; set; } = "eastus2";

    /// <summary>The resource id of the identity a server pulls its image with (AcrPull, nothing else).</summary>
    public string PullIdentityId { get; set; } = "";

    /// <summary>The registry's login server, e.g. acrqsj.azurecr.io.</summary>
    public string RegistryServer { get; set; } = "";

    /// <summary>The service's own managed identity's client id, for DefaultAzureCredential.</summary>
    public string ClientId { get; set; } = "";
}

public sealed class DockerOptions
{
    public string SocketPath { get; set; } = "/var/run/docker.sock";

    /// <summary>The Compose network servers join, so they reach the service by name.</summary>
    public string Network { get; set; } = "";

    /// <summary>The address players dial: a server's UDP port is published on this host.</summary>
    public string AdvertiseHost { get; set; } = "127.0.0.1";

    /// <summary>Where the port is published: this machine only, unless a LAN device (the Deck) should reach it.</summary>
    public string BindHost { get; set; } = "127.0.0.1";

    public int PortFrom { get; set; } = 48100;
    public int PortTo { get; set; } = 48199;
}

/// <summary>The database. Section "Sql".</summary>
public sealed class SqlOptions
{
    /// <summary>Azure: the service identity's name and client id, made a read/write user by --migrate.</summary>
    public string ServiceIdentityName { get; set; } = "";
    public string ServiceIdentityClientId { get; set; } = "";

    /// <summary>Local: a SQL login for the service, made a read/write user by --migrate.</summary>
    public string ServiceLogin { get; set; } = "";
    public string ServicePassword { get; set; } = "";
}
