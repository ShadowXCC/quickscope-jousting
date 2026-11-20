namespace Qsj.Service.Ratings;

/// <summary>A player's rating: the best guess at their skill (mu) and how unsure it is (sigma).</summary>
public readonly record struct Skill(double Mu, double Sigma)
{
    /// <summary>The cautious estimate, skill minus three times its uncertainty: what the tier follows (decided at Start M26).</summary>
    public double Ordinal => Mu - 3.0 * Sigma;
}

/// <summary>
/// OpenSkill's Weng-Lin Plackett-Luce model (Algorithm 4 of Weng and Lin, 2011), as openskill.py 6.2
/// writes it with its defaults: mu 25, sigma 25/3, beta 25/6, kappa 0.0001, tau 25/300, no margin, no
/// sigma limit, no balance, no weights. Picked at planning over Elo, Glicko-2 and TrueSkill: it has
/// Glicko's quick placement and is built for teams, which 2v2 (M28) needs.
///
/// A match here never draws, so a tie between ranks is refused rather than averaged. The tests check
/// it against vectors from openskill.py itself (tools/openskill_ref.py).
/// </summary>
public sealed class OpenSkill
{
    public const double Mu0 = 25.0;
    public const double Sigma0 = 25.0 / 3.0;

    public double Beta { get; init; } = 25.0 / 6.0;
    public double Kappa { get; init; } = 0.0001;

    /// <summary>The additive dynamics term: added to every sigma before a match, so a rating never sets solid.</summary>
    public double Tau { get; init; } = 25.0 / 300.0;

    public static Skill Fresh => new(Mu0, Sigma0);

    /// <summary>
    /// Rate one match. <paramref name="teams"/> in any order, <paramref name="ranks"/> beside them, lower
    /// finishing better (a 1v1: the winner 0, the loser 1). Returns every player's new rating, in the
    /// same shape.
    /// </summary>
    public Skill[][] Rate(IReadOnlyList<IReadOnlyList<Skill>> teams, IReadOnlyList<int> ranks)
    {
        if (teams.Count < 2 || ranks.Count != teams.Count)
        {
            throw new ArgumentException("two teams or more, and a rank for each");
        }
        if (ranks.Distinct().Count() != ranks.Count)
        {
            throw new ArgumentException("a joust has no draws: ranks must differ");
        }
        if (teams.Any(t => t.Count == 0))
        {
            throw new ArgumentException("an empty team");
        }

        // Tau first: every sigma grows a little before the match is weighed.
        var players = teams.Select(t => t.Select(p => new Skill(p.Mu, Math.Sqrt(p.Sigma * p.Sigma + Tau * Tau))).ToArray()).ToArray();
        var teamMu = players.Select(t => t.Sum(p => p.Mu)).ToArray();
        var teamS2 = players.Select(t => t.Sum(p => p.Sigma * p.Sigma)).ToArray();
        var k = players.Length;

        var c = Math.Sqrt(teamS2.Sum(s2 => s2 + Beta * Beta));
        var expMu = teamMu.Select(mu => Math.Exp(mu / c)).ToArray();
        // sum_q: over the teams that finished level with q or behind it.
        var sumQ = new double[k];
        for (var q = 0; q < k; q++)
        {
            for (var i = 0; i < k; i++)
            {
                if (ranks[i] >= ranks[q])
                {
                    sumQ[q] += expMu[i];
                }
            }
        }

        var result = new Skill[k][];
        for (var i = 0; i < k; i++)
        {
            double omega = 0, delta = 0;
            for (var q = 0; q < k; q++)
            {
                if (ranks[q] > ranks[i])
                {
                    continue;
                }
                var share = expMu[i] / sumQ[q];
                // A_q is 1: no two teams share a rank.
                delta += share * (1 - share);
                omega += q == i ? 1 - share : -share;
            }
            omega *= teamS2[i] / c;
            delta *= teamS2[i] / (c * c);
            // The default gamma: the team's sigma over c.
            delta *= Math.Sqrt(teamS2[i]) / c;

            result[i] = new Skill[players[i].Length];
            for (var j = 0; j < players[i].Length; j++)
            {
                var p = players[i][j];
                var part = p.Sigma * p.Sigma / teamS2[i];
                var mu = p.Mu + part * omega;
                var sigma = p.Sigma * Math.Sqrt(Math.Max(1 - part * delta, Kappa));
                result[i][j] = new Skill(mu, sigma);
            }
        }
        return result;
    }

    /// <summary>A 1v1: the winner's and the loser's new ratings.</summary>
    public (Skill Winner, Skill Loser) Duel(Skill winner, Skill loser)
    {
        var r = Rate([[winner], [loser]], [0, 1]);
        return (r[0][0], r[1][0]);
    }
}
