using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Qsj.Service.Game;

/// <summary>
/// What a game server is told when it starts (scripts/online/server_orders.gd): the match, who may
/// sit where, where to report, and how long everything may take. The two keys never go in here:
/// they ride as secure environment variables of their own (QSJ_TICKET_KEY, QSJ_REPORT_KEY).
/// </summary>
public sealed class Orders
{
    [JsonPropertyName("match")] public required string Match { get; init; }
    [JsonPropertyName("mode")] public required string Mode { get; init; }
    [JsonPropertyName("team")] public int Team { get; init; } = 1;
    [JsonPropertyName("seats")] public required IReadOnlyList<Seat> Seats { get; init; }
    [JsonPropertyName("fill_tier")] public string FillTier { get; init; } = "knight";
    [JsonPropertyName("report_url")] public required string ReportUrl { get; init; }
    [JsonPropertyName("ready_url")] public required string ReadyUrl { get; init; }
    [JsonPropertyName("port")] public int Port { get; init; }
    [JsonPropertyName("join_sec")] public int JoinSec { get; init; }
    [JsonPropertyName("ready_sec")] public int ReadySec { get; init; }
    [JsonPropertyName("return_sec")] public int ReturnSec { get; init; }
    [JsonPropertyName("lifetime_sec")] public int LifetimeSec { get; init; }
    [JsonPropertyName("linger_sec")] public int LingerSec { get; init; }

    /// <summary>Where a casual server asks for a rematch's match id (M26): a signed POST, like the ready note.</summary>
    [JsonPropertyName("rematch_url"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? RematchUrl { get; init; }

    /// <summary>Round wins that take the match, 0 for the standard: 3 casual, 5 ranked from M26 (settled at Start M26).</summary>
    [JsonPropertyName("wins"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public int Wins { get; init; }

    /// <summary>
    /// A Grand Tourney's people (M27), in the service's order: each is person entrant and player i
    /// of the draw. Its seats are empty - who sits where is the bracket's business, match by match.
    /// </summary>
    [JsonPropertyName("entrants"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyList<Entrant>? Entrants { get; init; }

    /// <summary>A Grand Tourney's draw (M27): its rules as TourneyConfig.to_dict writes them, and the seed every client drew from.</summary>
    [JsonPropertyName("tourney"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public GrandDraw? Tourney { get; init; }

    /// <summary>Harness only: the first world's seed, 0 for random.</summary>
    [JsonPropertyName("world_seed"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public long WorldSeed { get; init; }

    public string ToJson() => JsonSerializer.Serialize(this);

    /// <summary>
    /// Who sits where. <paramref name="Tier"/> (M26) is the bot tier of the knight who rides this chair
    /// in casual if its player never comes back: their ranked tier, Knight for the unranked.
    /// </summary>
    public sealed record Seat(
        [property: JsonPropertyName("account")] string Account,
        [property: JsonPropertyName("target")] int Target,
        [property: JsonPropertyName("tier"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Tier = null);

    /// <summary>One of a Grand Tourney's people (M27): their account, the name the service holds, and the tier their stand-in would ride at.</summary>
    public sealed record Entrant(
        [property: JsonPropertyName("account")] string Account,
        [property: JsonPropertyName("name")] string Name,
        [property: JsonPropertyName("tier")] string Tier);

    public sealed record GrandDraw(
        [property: JsonPropertyName("config")] IReadOnlyDictionary<string, object> Config,
        [property: JsonPropertyName("seed")] int Seed);

    /// <summary>The Grand Tourney (M27) is a mode of its own: one server, one tourney, up to eight people.</summary>
    public static readonly string[] Modes = ["casual", "ranked", "grand"];

    /// <summary>
    /// The Hitboxes target each account sits at: side A's riders first, then side B's.
    /// 1v1: 0 and 2 (each mount's primary seat). 2v2: 0, 1 against 2, 3. Two seats to a mount.
    /// </summary>
    public static IReadOnlyList<Seat> SeatsFor(IReadOnlyList<string> accounts, int team)
    {
        if (team is < 1 or > 2)
        {
            throw new ArgumentOutOfRangeException(nameof(team), "a side is one or two riders");
        }
        if (accounts.Count != team * 2)
        {
            throw new ArgumentException($"a {team}v{team} seats {team * 2} people, not {accounts.Count}");
        }
        if (accounts.Distinct().Count() != accounts.Count)
        {
            throw new ArgumentException("an account sits once");
        }
        var seats = new List<Seat>();
        for (var i = 0; i < accounts.Count; i++)
        {
            var side = i / team;
            var seat = i % team;
            seats.Add(new Seat(accounts[i], side * 2 + seat));
        }
        return seats;
    }

    public static int SideOf(int target) => target / 2;

    public static string SeatName(int target) => target % 2 == 0 ? "primary" : "second";
}

/// <summary>Match ids: "m-" and ten lower-case Crockford base-32 characters (50 random bits).</summary>
public static class MatchIds
{
    private const string Alphabet = "0123456789abcdefghjkmnpqrstvwxyz";

    public static string New()
    {
        Span<byte> raw = stackalloc byte[10];
        RandomNumberGenerator.Fill(raw);
        var chars = new char[10];
        for (var i = 0; i < 10; i++)
        {
            chars[i] = Alphabet[raw[i] & 31];
        }
        return "m-" + new string(chars);
    }

    public static bool IsValid(string? id) =>
        id is { Length: 12 } && id.StartsWith("m-", StringComparison.Ordinal) && id[2..].All(c => Alphabet.Contains(c));

    /// <summary>A casual rematch on the same server (M26): "m-xxxxxxxxxx-2". Leg 1 is the plain id.</summary>
    public static string Leg(string firstLeg, int leg) => leg <= 1 ? firstLeg : $"{firstLeg}-{leg}";

    /// <summary>The container (group) a match's server runs in. Azure allows lower case, digits and dashes.</summary>
    public static string ServerName(string matchId) => "qsj-" + matchId;
}

/// <summary>Builds as the game writes them, "0.25.0", compared by number.</summary>
public static class Builds
{
    public static bool IsValid(string? build) => Version.TryParse(build, out var v) && v.Build >= 0 && build!.Count(c => c == '.') == 2;

    /// <summary>Whether <paramref name="build"/> is at least <paramref name="min"/>. An unreadable build is not.</summary>
    public static bool AtLeast(string? build, string min) =>
        IsValid(build) && Version.Parse(build!) >= Version.Parse(min);
}
