namespace Qsj.Service.Ratings;

/// <summary>Where a rating stands on the ladder, as a player reads it.</summary>
/// <param name="Tier">page, squire, hedge_knight, knight, banneret, champion; "" while unranked.</param>
/// <param name="Division">3, 2 or 1 (III, II, I); 0 for a Champion and for the unranked.</param>
/// <param name="Step">0 (Page III) to 15 (Champion), or -1 while unranked: higher is better.</param>
/// <param name="Placements">Placement matches ridden, 0 to 5.</param>
public sealed record Standing(string Tier, int Division, int Step, int Placements)
{
    public bool Ranked => Tier != "";

    /// <summary>"Knight II", "Champion", or "Unranked · 3/5".</summary>
    public string Label => Ranked ? Ladder.Name(Tier) + (Division > 0 ? " " + Ladder.Roman(Division) : "") : $"Unranked · {Placements}/{Ladder.Placements}";
}

/// <summary>
/// The ranked ladder (M26, settled at Start M26): the knights' six tiers, Page to Champion, with
/// divisions III, II and I in the first five and none in Champion, which shows its place on the top
/// 100 instead ("Champion · 7th"). The number stays hidden.
///
/// <b>The tier follows the cautious estimate</b> (OpenSkill's ordinal, mu minus three sigma), so a
/// new player lands a little low after placements and climbs as the rating firms up. Steps are 2.5
/// points of it, from -5: measured with openskill.py over a simulated pool of 200 (tools/openskill_ref.py
/// --pool), the middle player sits in Squire after the five placements and in Hedge Knight after
/// sixty matches; Champion is the top few per cent of a settled pool.
///
/// <b>Uncertainty grows back slowly for the inactive</b> (decided at planning): sigma gains 0.2 a day
/// in quadrature from the last match, never beyond a newcomer's. A month away costs about a point of
/// the estimate; half a year, about two divisions.
/// </summary>
public static class Ladder
{
    public const int Placements = 5;
    public const double Floor = -5.0;
    public const double StepSize = 2.5;

    /// <summary>The first fifteen steps are Page III to Banneret I; past them is Champion.</summary>
    public const int ChampionStep = 15;

    public const double ChampionAt = Floor + ChampionStep * StepSize;

    /// <summary>Sigma gained per day away, in quadrature.</summary>
    public const double IdleSigmaPerDay = 0.2;

    public static readonly string[] Tiers = ["page", "squire", "hedge_knight", "knight", "banneret", "champion"];

    /// <summary>Where <paramref name="skill"/> stands after <paramref name="games"/> ranked matches.</summary>
    public static Standing Place(Skill skill, int games)
    {
        if (games < Placements)
        {
            return new Standing("", 0, -1, Math.Max(0, games));
        }
        var step = StepOf(skill.Ordinal);
        if (step >= ChampionStep)
        {
            return new Standing("champion", 0, ChampionStep, Placements);
        }
        return new Standing(Tiers[step / 3], 3 - step % 3, step, Placements);
    }

    public static int StepOf(double ordinal) =>
        ordinal >= ChampionAt ? ChampionStep : Math.Clamp((int)Math.Floor((ordinal - Floor) / StepSize), 0, ChampionStep - 1);

    /// <summary>The rating as it stands <paramref name="now"/>: sigma grown back for the time since the last match.</summary>
    public static Skill Idle(Skill skill, DateTimeOffset? lastPlayed, DateTimeOffset now)
    {
        if (lastPlayed is null || now <= lastPlayed)
        {
            return skill;
        }
        var days = (now - lastPlayed.Value).TotalDays;
        var grown = Math.Sqrt(skill.Sigma * skill.Sigma + days * IdleSigmaPerDay * IdleSigmaPerDay);
        return skill with { Sigma = Math.Min(OpenSkill.Sigma0, Math.Max(skill.Sigma, grown)) };
    }

    /// <summary>A tier's name as the knights' pages write it.</summary>
    public static string Name(string tier) => tier switch
    {
        "page" => "Page",
        "squire" => "Squire",
        "hedge_knight" => "Hedge Knight",
        "knight" => "Knight",
        "banneret" => "Banneret",
        "champion" => "Champion",
        _ => "Unranked",
    };

    public static string Roman(int division) => division switch { 1 => "I", 2 => "II", 3 => "III", _ => "" };

    /// <summary>
    /// The bot tier a stand-in knight rides at for this player (M24's rule, settled at planning): their
    /// ranked tier, and Knight for the unranked.
    /// </summary>
    public static string FillTier(Standing s) => s.Ranked ? s.Tier : "knight";
}
