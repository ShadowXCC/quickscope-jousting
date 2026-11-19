using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;
using Qsj.Service.Data;

namespace Qsj.Service.Servers;

/// <summary>A queue's switch: open or closed, and the line players read when it is closed.</summary>
public sealed record QueueSwitch(
    [property: JsonPropertyName("open")] bool Open,
    [property: JsonPropertyName("message")] string Message);

/// <summary>The fleet's caps: the most servers at once, and a joust's most life.</summary>
public sealed record Caps(
    [property: JsonPropertyName("max_servers")] int MaxServers,
    [property: JsonPropertyName("joust_lifetime_sec")] int JoustLifetimeSec);

/// <summary>
/// The settings an admin changes at run time, kept in the database and cached for 30 s, so a status
/// check from every client does not reach SQL every time.
/// </summary>
public sealed class SettingsStore(QsjDb db, IMemoryCache cache, IOptions<ServerOptions> servers, TimeProvider clock)
{
    /// <summary>The queues players will see. Casual and Ranked open at M26, the Grand Tourney at M27.</summary>
    public static readonly string[] QueueNames = ["casual", "ranked", "grand"];

    public const string ClosedLine = "Not open yet.";
    private const string CapsKey = "caps";
    private static readonly TimeSpan CacheFor = TimeSpan.FromSeconds(30);

    public async Task<Caps> CapsAsync(CancellationToken ct)
    {
        var defaults = new Caps(servers.Value.MaxAtOnce, servers.Value.JoustLifetimeSec);
        return await ReadAsync(CapsKey, defaults, ct);
    }

    public async Task SetCapsAsync(Caps caps, string by, CancellationToken ct)
    {
        if (caps.MaxServers is < 0 or > 50)
        {
            throw new ArgumentException("max_servers is 0 to 50");
        }
        if (caps.JoustLifetimeSec is < 600 or > 4 * 3600)
        {
            throw new ArgumentException("joust_lifetime_sec is 600 to 14400");
        }
        await WriteAsync(CapsKey, caps, by, ct);
    }

    public async Task<IReadOnlyDictionary<string, QueueSwitch>> QueuesAsync(CancellationToken ct)
    {
        var all = new Dictionary<string, QueueSwitch>();
        foreach (var q in QueueNames)
        {
            all[q] = await ReadAsync("queue:" + q, new QueueSwitch(false, ClosedLine), ct);
        }
        return all;
    }

    public async Task SetQueueAsync(string name, QueueSwitch value, string by, CancellationToken ct)
    {
        if (!QueueNames.Contains(name))
        {
            throw new ArgumentException($"no queue {name}");
        }
        if (value.Message.Length > 80)
        {
            throw new ArgumentException("the line is 80 characters at most");
        }
        await WriteAsync("queue:" + name, value, by, ct);
    }

    private async Task<T> ReadAsync<T>(string key, T fallback, CancellationToken ct)
    {
        if (cache.TryGetValue("setting:" + key, out T? hit) && hit is not null)
        {
            return hit;
        }
        var row = await db.Settings.AsNoTracking().FirstOrDefaultAsync(s => s.Key == key, ct);
        var value = row is null ? fallback : JsonSerializer.Deserialize<T>(row.Value) ?? fallback;
        cache.Set("setting:" + key, value, CacheFor);
        return value;
    }

    private async Task WriteAsync<T>(string key, T value, string by, CancellationToken ct)
    {
        var row = await db.Settings.FirstOrDefaultAsync(s => s.Key == key, ct);
        if (row is null)
        {
            row = new Setting { Key = key };
            db.Settings.Add(row);
        }
        row.Value = JsonSerializer.Serialize(value);
        row.UpdatedAt = clock.GetUtcNow();
        row.UpdatedBy = by;
        await db.SaveChangesAsync(ct);
        cache.Remove("setting:" + key);
    }
}
