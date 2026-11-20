using System.Security.Cryptography;
using System.Text.Json;
using Qsj.Service.Ratings;

namespace Qsj.Service.Grand;

/// <summary>
/// A Grand Tourney's rules (M27), in the shape scripts/tourney/tourney_config.gd writes them, so the
/// server and every client read them as the single-player setup's own rows. A private lobby's
/// leader sets them; a public lobby's are fixed but for the grade.
/// </summary>
public sealed record GrandRules
{
    public static readonly string[] Grades = ["fair", "county", "royal", "kings"];
    public static readonly string[] Seasons = ["random", "summer", "winter"];
    public static readonly string[] Weathers = ["random", "clear", "rain", "storm", "snow"];
    public static readonly string[] Times = ["day", "random", "dawn", "noon", "dusk", "night"];
    public static readonly string[] Landscapes = ["random", "valley", "countryside", "moor", "forest"];
    public static readonly string[] Terrains = ["random", "hills", "bowl", "plain"];

    /// <summary>MatchRules.AmmoMode: fixed per pass, drip carry, drip strict.</summary>
    public const int AmmoModes = 3;

    public const int RoundsMin = 1;
    public const int RoundsMax = 7;
    public const int StandardRounds = 5;

    public string Grade { get; init; } = "county";

    /// <summary>Decided at planning: a public lobby's final is best of 5. A private one starts there too.</summary>
    public bool FinalBo5 { get; init; } = true;

    public bool Third { get; init; }
    public string Season { get; init; } = "random";
    public string Weather { get; init; } = "random";
    public string Time { get; init; } = "day";
    public string Landscape { get; init; } = "random";
    public string Terrain { get; init; } = "random";
    public int Ammo { get; init; }
    public int Rounds { get; init; } = StandardRounds;

    /// <summary>1v1 or 2v2 (M28): eight entrants, each a person or a team of two.</summary>
    public int Teams { get; init; } = 1;

    /// <summary>A public lobby's rules (decided at planning): best of 3, the final best of 5, no third-place match, everything rolled.</summary>
    public static GrandRules Public(string grade, int teams = 1) => new() { Grade = Grades.Contains(grade) ? grade : "county", Teams = teams == 2 ? 2 : 1 };

    /// <summary>The rows off the wire, each checked against its own list; anything unknown keeps what it was.</summary>
    public GrandRules With(JsonElement j)
    {
        if (j.ValueKind != JsonValueKind.Object)
        {
            return this;
        }
        return this with
        {
            Grade = One(j, "grade", Grades, Grade),
            FinalBo5 = Bool(j, "final_bo5", FinalBo5),
            Third = Bool(j, "third", Third),
            Season = One(j, "season", Seasons, Season),
            Weather = One(j, "weather", Weathers, Weather),
            Time = One(j, "time", Times, Time),
            Landscape = One(j, "landscape", Landscapes, Landscape),
            Terrain = One(j, "terrain", Terrains, Terrain),
            Ammo = j.TryGetProperty("ammo", out var a) && a.TryGetInt32(out var av) && av is >= 0 and < AmmoModes ? av : Ammo,
            Rounds = j.TryGetProperty("rounds", out var r) && r.TryGetInt32(out var rv) ? Math.Clamp(rv, RoundsMin, RoundsMax) : Rounds,
            Teams = j.TryGetProperty("teams", out var t) && t.TryGetInt32(out var tv) && tv is 1 or 2 ? tv : Teams,
        };
    }

    /// <summary>As TourneyConfig.to_dict writes it, with the people counted (its "online").</summary>
    public Dictionary<string, object> ToConfig(int people) => new()
    {
        ["teams"] = Teams,
        ["size"] = 8,
        ["grade"] = Grade,
        ["partner"] = "knight",
        ["couch"] = false,
        ["final_bo5"] = FinalBo5,
        ["third"] = Third,
        ["season"] = Season,
        ["weather"] = Weather,
        ["time"] = Time,
        ["landscape"] = Landscape,
        ["terrain"] = Terrain,
        ["ammo"] = Ammo,
        ["rounds"] = Rounds,
        ["online"] = people,
    };

    public object ToJson() => ToConfig(0).Where(kv => kv.Key is not ("online" or "size" or "partner" or "couch"))
        .ToDictionary(kv => kv.Key, kv => kv.Value);

    private static string One(JsonElement j, string name, string[] list, string fallback) =>
        j.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String && list.Contains(v.GetString()) ? v.GetString()! : fallback;

    private static bool Bool(JsonElement j, string name, bool fallback) =>
        j.TryGetProperty(name, out var v) && v.ValueKind is JsonValueKind.True or JsonValueKind.False ? v.GetBoolean() : fallback;

    /// <summary>
    /// A public lobby's grade (settled at Start M27): the middle person's tier, the lower of the two
    /// middles, an unranked person counting as Knight. Page and Squire are a Village Fair, Hedge Knight
    /// and Knight a County Tourney, Banneret a Royal Tourney, Champion a King's Joust.
    /// </summary>
    /// <summary>
    /// A 2v2 lobby's (M28) grade is the middle person's 2v2 tier, by the same rule.
    /// </summary>
    public static string GradeFor(IEnumerable<Standing> people)
    {
        var ranks = people.Select(s => Array.IndexOf(Ladder.Tiers, s.Ranked ? s.Tier : "knight"))
            .Select(i => i < 0 ? Array.IndexOf(Ladder.Tiers, "knight") : i).Order().ToList();
        if (ranks.Count == 0)
        {
            return "county";
        }
        return Ladder.Tiers[ranks[(ranks.Count - 1) / 2]] switch
        {
            "page" or "squire" => "fair",
            "hedge_knight" or "knight" => "county",
            "banneret" => "royal",
            _ => "kings",
        };
    }
}

/// <summary>
/// A private lobby's code (M27), in the look of Open Field's (scripts/online/lobby_code.gd): seven
/// Crockford base-32 characters of a random 32-bit number and a Luhn mod 32 check, "K7QM-2XA9". The
/// game's own check catches a typo before it is ever sent.
/// </summary>
public static class GrandCodes
{
    public const string Alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    private const int DataChars = 7;

    public static string New()
    {
        var low = (uint)RandomNumberGenerator.GetInt32(int.MinValue, int.MaxValue);
        var data = new char[DataChars];
        for (var i = DataChars - 1; i >= 0; i--)
        {
            data[i] = Alphabet[(int)(low & 31)];
            low >>= 5;
        }
        var raw = new string(data);
        return raw + Check(raw);
    }

    /// <summary>"k7qm-2xa9" and "K7QM 2XA9" are "K7QM2XA9"; I and L are 1, O is 0.</summary>
    public static string Normalize(string? text)
    {
        var sb = new System.Text.StringBuilder();
        foreach (var c in (text ?? "").ToUpperInvariant())
        {
            switch (c)
            {
                case '-' or ' ' or '\t':
                    continue;
                case 'I' or 'L':
                    sb.Append('1');
                    break;
                case 'O':
                    sb.Append('0');
                    break;
                default:
                    sb.Append(c);
                    break;
            }
        }
        return sb.ToString();
    }

    public static bool IsValid(string raw)
    {
        if (raw.Length != DataChars + 1)
        {
            return false;
        }
        var factor = 1;
        var total = 0;
        for (var i = raw.Length - 1; i >= 0; i--)
        {
            var v = Alphabet.IndexOf(raw[i]);
            if (v < 0)
            {
                return false;
            }
            var addend = factor * v;
            factor = factor == 1 ? 2 : 1;
            total += addend / 32 + addend % 32;
        }
        return total % 32 == 0;
    }

    public static char Check(string data)
    {
        var factor = 2;
        var total = 0;
        for (var i = data.Length - 1; i >= 0; i--)
        {
            var addend = factor * Alphabet.IndexOf(data[i]);
            factor = factor == 2 ? 1 : 2;
            total += addend / 32 + addend % 32;
        }
        return Alphabet[(32 - total % 32) % 32];
    }

    /// <summary>"K7QM-2XA9", as people read it.</summary>
    public static string Show(string raw) => raw.Length == 8 ? raw[..4] + "-" + raw[4..] : raw;
}
