using System.Collections.Concurrent;

namespace Qsj.Service.Servers;

/// <summary>Everything needed to start one match's game server.</summary>
public sealed record ServerSpec(string MatchId, string Name, string OrdersJson, string TicketKey, string ReportKey,
    DateTimeOffset ExpiresAt);

/// <summary>A server as its host sees it. State: creating, running, terminated, failed or unknown.</summary>
public sealed record ServerInfo(string Name, string MatchId, string State, string? Address, DateTimeOffset? ExpiresAt,
    DateTimeOffset? CreatedAt)
{
    public bool IsOver => State is "terminated" or "failed";
}

/// <summary>
/// Starts and stops game servers. Container Instances on Azure, Docker on Compose, memory in tests.
/// Every server carries its match and its expiry with it (ACI tags, Docker labels), so a sweep can
/// tell what is stale without asking the database: that is what lets the janitor run while SQL sleeps.
/// </summary>
public interface IServerProvisioner
{
    string Kind { get; }

    /// <summary>Start creating a server and return; it comes up in its own time and says so.</summary>
    Task CreateAsync(ServerSpec spec, CancellationToken ct);

    Task<ServerInfo?> GetAsync(string name, CancellationToken ct);

    Task<IReadOnlyList<ServerInfo>> ListAsync(CancellationToken ct);

    /// <summary>Stop and remove a server. Removing one that is gone is not an error.</summary>
    Task DeleteAsync(string name, CancellationToken ct);
}

public static class ServerTags
{
    public const string Match = "qsj-match";
    public const string Expires = "qsj-expires";
    public const string App = "qsj-app";
}

/// <summary>Tests: servers that exist only in memory, and do whatever the test says.</summary>
public sealed class FakeProvisioner : IServerProvisioner
{
    public string Kind => "fake";

    public ConcurrentDictionary<string, (ServerSpec Spec, ServerInfo Info)> Servers { get; } = new();

    /// <summary>Set to make the next create throw, as Azure would at a quota.</summary>
    public string? FailNextCreate { get; set; }

    public Task CreateAsync(ServerSpec spec, CancellationToken ct)
    {
        if (FailNextCreate is { } why)
        {
            FailNextCreate = null;
            throw new InvalidOperationException(why);
        }
        Servers[spec.Name] = (spec, new ServerInfo(spec.Name, spec.MatchId, "running",
            $"10.0.0.{Servers.Count + 1}:47910", spec.ExpiresAt, DateTimeOffset.UtcNow));
        return Task.CompletedTask;
    }

    public Task<ServerInfo?> GetAsync(string name, CancellationToken ct) =>
        Task.FromResult(Servers.TryGetValue(name, out var s) ? s.Info : null);

    public Task<IReadOnlyList<ServerInfo>> ListAsync(CancellationToken ct) =>
        Task.FromResult<IReadOnlyList<ServerInfo>>(Servers.Values.Select(s => s.Info).ToList());

    public Task DeleteAsync(string name, CancellationToken ct)
    {
        Servers.TryRemove(name, out _);
        return Task.CompletedTask;
    }

    /// <summary>The server's process ends, as when it quits after its match.</summary>
    public void Terminate(string name)
    {
        if (Servers.TryGetValue(name, out var s))
        {
            Servers[name] = (s.Spec, s.Info with { State = "terminated" });
        }
    }
}
