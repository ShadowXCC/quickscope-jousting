using System.Net.Http.Json;
using System.Net.Sockets;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Extensions.Options;

namespace Qsj.Service.Servers;

/// <summary>
/// Game servers on this machine, for Compose and the local checks (M25): one container per match,
/// started from the same image Azure runs, through the Docker Engine API on its Unix socket. Each
/// publishes its UDP port on the host from a small range, so a client here dials 127.0.0.1:481xx,
/// and joins the Compose network, so it reaches the service by name.
///
/// The socket is root on this machine, which is why this exists only on Compose.
/// </summary>
public sealed class DockerProvisioner : IServerProvisioner, IDisposable
{
    private const string Api = "http://docker/v1.43";
    private readonly DockerOptions _d;
    private readonly ServerOptions _o;
    private readonly HttpClient _http;
    private readonly ILogger<DockerProvisioner> _log;
    private readonly SemaphoreSlim _ports = new(1, 1);

    public DockerProvisioner(IOptions<ServerOptions> options, ILogger<DockerProvisioner> log)
    {
        _o = options.Value;
        _d = _o.Docker;
        _log = log;
        var socket = _d.SocketPath;
        _http = new HttpClient(new SocketsHttpHandler
        {
            ConnectCallback = async (_, ct) =>
            {
                var s = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
                await s.ConnectAsync(new UnixDomainSocketEndPoint(socket), ct);
                return new NetworkStream(s, ownsSocket: true);
            },
        });
    }

    public string Kind => "docker";

    public async Task CreateAsync(ServerSpec spec, CancellationToken ct)
    {
        await _ports.WaitAsync(ct);
        try
        {
            var taken = (await ListAsync(ct)).Select(s => s.Address).ToHashSet();
            var port = Enumerable.Range(_d.PortFrom, _d.PortTo - _d.PortFrom + 1)
                .FirstOrDefault(p => !taken.Contains($"{_d.AdvertiseHost}:{p}"));
            if (port == 0)
            {
                throw new InvalidOperationException("no free port for a server");
            }
            var udp = $"{_o.Port}/udp";
            var body = new JsonObject
            {
                ["Image"] = _o.Image,
                ["Env"] = new JsonArray($"QSJ_ORDERS={spec.OrdersJson}", $"QSJ_TICKET_KEY={spec.TicketKey}", $"QSJ_REPORT_KEY={spec.ReportKey}"),
                ["Labels"] = new JsonObject
                {
                    [ServerTags.Match] = spec.MatchId,
                    [ServerTags.Expires] = spec.ExpiresAt.ToUnixTimeSeconds().ToString(),
                    [ServerTags.App] = "qsj-server",
                    ["qsj-port"] = port.ToString(),
                },
                ["ExposedPorts"] = new JsonObject { [udp] = new JsonObject() },
                ["HostConfig"] = new JsonObject
                {
                    ["PortBindings"] = new JsonObject { [udp] = new JsonArray(new JsonObject { ["HostIp"] = _d.BindHost, ["HostPort"] = port.ToString() }) },
                    ["NetworkMode"] = _d.Network == "" ? "bridge" : _d.Network,
                    // ACI's cap is the size it is given; give the local one the same.
                    ["NanoCpus"] = (long)(_o.Cpu * 1e9),
                    ["Memory"] = (long)(_o.MemoryGb * 1024 * 1024 * 1024),
                },
            };
            using var created = await _http.PostAsJsonAsync($"{Api}/containers/create?name={spec.Name}", body, ct);
            await Ensure(created, "create");
            using var started = await _http.PostAsync($"{Api}/containers/{spec.Name}/start", null, ct);
            await Ensure(started, "start");
            _log.LogInformation("Started container {Name} for {Match} on UDP {Port}", spec.Name, spec.MatchId, port);
        }
        finally
        {
            _ports.Release();
        }
    }

    public async Task<ServerInfo?> GetAsync(string name, CancellationToken ct)
    {
        using var res = await _http.GetAsync($"{Api}/containers/{name}/json", ct);
        if (res.StatusCode == System.Net.HttpStatusCode.NotFound)
        {
            return null;
        }
        await Ensure(res, "inspect");
        var j = await res.Content.ReadFromJsonAsync<JsonElement>(ct);
        var labels = j.GetProperty("Config").GetProperty("Labels");
        var status = j.GetProperty("State").GetProperty("Status").GetString() ?? "";
        return Read(name, labels, status);
    }

    public async Task<IReadOnlyList<ServerInfo>> ListAsync(CancellationToken ct)
    {
        var filters = Uri.EscapeDataString($"{{\"label\":[\"{ServerTags.App}=qsj-server\"]}}");
        using var res = await _http.GetAsync($"{Api}/containers/json?all=1&filters={filters}", ct);
        await Ensure(res, "list");
        var list = new List<ServerInfo>();
        foreach (var c in (await res.Content.ReadFromJsonAsync<JsonElement>(ct)).EnumerateArray())
        {
            var name = c.GetProperty("Names")[0].GetString()!.TrimStart('/');
            list.Add(Read(name, c.GetProperty("Labels"), c.GetProperty("State").GetString() ?? ""));
        }
        return list;
    }

    public async Task DeleteAsync(string name, CancellationToken ct)
    {
        using var res = await _http.DeleteAsync($"{Api}/containers/{name}?force=1", ct);
        if (res.StatusCode != System.Net.HttpStatusCode.NotFound)
        {
            await Ensure(res, "delete");
        }
    }

    private ServerInfo Read(string name, JsonElement labels, string status)
    {
        string? Label(string key) => labels.TryGetProperty(key, out var v) ? v.GetString() : null;
        DateTimeOffset? expires = long.TryParse(Label(ServerTags.Expires), out var unix) ? DateTimeOffset.FromUnixTimeSeconds(unix) : null;
        var port = Label("qsj-port");
        var state = status switch
        {
            "running" => "running",
            "created" or "restarting" => "creating",
            "exited" or "dead" or "removing" => "terminated",
            _ => "unknown",
        };
        return new ServerInfo(name, Label(ServerTags.Match) ?? "", state, port is null ? null : $"{_d.AdvertiseHost}:{port}", expires, null);
    }

    private static async Task Ensure(HttpResponseMessage res, string what)
    {
        if (!res.IsSuccessStatusCode)
        {
            var text = await res.Content.ReadAsStringAsync();
            throw new InvalidOperationException($"docker {what}: {(int)res.StatusCode} {text.Trim()}");
        }
    }

    public void Dispose()
    {
        _http.Dispose();
        _ports.Dispose();
    }
}
