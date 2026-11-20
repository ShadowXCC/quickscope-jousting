using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Qsj.Service.Data;

namespace Qsj.Service.Ratings;

/// <summary>One placed player on the ladder.</summary>
public sealed record BoardRow(int Place, string SteamId, string Persona, Standing Standing, double Ordinal, int Games, int Wins, int Losses);

/// <summary>How one ranked match moved one player, for their results page and their history.</summary>
public sealed record RatingChange(Standing Before, Standing After, bool Up, double OrdinalBefore, double OrdinalAfter)
{
    /// <summary>A tier or division gained, past placements.</summary>
    public bool Promoted => Before.Ranked && After.Step > Before.Step;

    public bool Demoted => Before.Ranked && After.Step < Before.Step;

    /// <summary>This match finished the placements.</summary>
    public bool Placed => !Before.Ranked && After.Ranked;
}

/// <summary>
/// Ranked Joust's record (M26): rating a match, the top 100, a player's standing and history. The
/// ladder is read whole and cached for a minute, sorted by each rating's cautious estimate as it
/// stands today (sigma grown back for the idle): the pool is small, and one query a minute keeps
/// the database's work, and its free vCore-seconds, low. Banned accounts are left off it.
/// </summary>
public sealed class RankedBoard(QsjDb db, IMemoryCache cache, TimeProvider clock)
{
    private const string CacheKey = "ranked:board";
    private static readonly TimeSpan CacheFor = TimeSpan.FromSeconds(60);
    public const int Top = 100;

    private static readonly OpenSkill Model = new();

    /// <summary>
    /// Rate a ranked match whose result just arrived, into the tracked entities; the caller saves. A
    /// match with no winner (a void) moves nobody. Win or loss only (settled at Start M26): the score
    /// is not looked at.
    /// </summary>
    public async Task ApplyAsync(Match match, CancellationToken ct)
    {
        // Only the ranked queue's matches: an admin's test server never moves a rating, whatever its mode.
        if (match.Origin != "ranked" || match.Mode != "ranked" || match.Winner is not ("A" or "B") || match.State != MatchState.Concluded)
        {
            return;
        }
        var winner = match.Winner == "A" ? 0 : 1;
        var ids = match.Players.Select(p => p.SteamId).ToList();
        var rows = await db.Ratings.Where(r => ids.Contains(r.SteamId) && r.Ladder == Rating.Ranked1v1).ToDictionaryAsync(r => r.SteamId, ct);
        var now = clock.GetUtcNow();
        foreach (var id in ids.Where(id => !rows.ContainsKey(id)))
        {
            rows[id] = new Rating { SteamId = id };
            db.Ratings.Add(rows[id]);
        }
        var sides = match.Players.GroupBy(p => p.Side).OrderBy(g => g.Key).Select(g => g.OrderBy(p => p.Target).ToList()).ToList();
        if (sides.Count != 2)
        {
            return;
        }
        var before = sides.Select(side => side.Select(p => Ladder.Idle(rows[p.SteamId].Skill, rows[p.SteamId].LastPlayed, now)).ToList()).ToList();
        var after = Model.Rate([before[0], before[1]], sides[0][0].Side == winner ? [0, 1] : [1, 0]);
        for (var s = 0; s < 2; s++)
        {
            for (var j = 0; j < sides[s].Count; j++)
            {
                var mp = sides[s][j];
                var row = rows[mp.SteamId];
                mp.MuBefore = before[s][j].Mu;
                mp.SigmaBefore = before[s][j].Sigma;
                mp.MuAfter = after[s][j].Mu;
                mp.SigmaAfter = after[s][j].Sigma;
                mp.GamesBefore = row.Games;
                row.Mu = after[s][j].Mu;
                row.Sigma = after[s][j].Sigma;
                row.Games++;
                if (mp.Side == winner)
                {
                    row.Wins++;
                }
                else
                {
                    row.Losses++;
                }
                row.LastPlayed = now;
            }
        }
        cache.Remove(CacheKey);
    }

    /// <summary>What a rated match did to one player; null for a match that moved nothing.</summary>
    public static RatingChange? ChangeOf(MatchPlayer p)
    {
        if (p.MuBefore is not { } mb || p.SigmaBefore is not { } sb || p.MuAfter is not { } ma || p.SigmaAfter is not { } sa || p.GamesBefore is not { } g)
        {
            return null;
        }
        var b = new Skill(mb, sb);
        var a = new Skill(ma, sa);
        return new RatingChange(Ladder.Place(b, g), Ladder.Place(a, g + 1), a.Ordinal >= b.Ordinal, b.Ordinal, a.Ordinal);
    }

    /// <summary>Every placed, unbanned player, best first, as of now. Cached for a minute.</summary>
    public async Task<IReadOnlyList<BoardRow>> BoardAsync(CancellationToken ct)
    {
        if (cache.TryGetValue(CacheKey, out IReadOnlyList<BoardRow>? hit) && hit is not null)
        {
            return hit;
        }
        var now = clock.GetUtcNow();
        var banned = db.Bans.Where(b => b.LiftedAt == null).Select(b => b.SteamId);
        var rows = await db.Ratings.AsNoTracking()
            .Where(r => r.Ladder == Rating.Ranked1v1 && r.Games >= Ladder.Placements && !banned.Contains(r.SteamId))
            .Join(db.Players, r => r.SteamId, p => p.SteamId, (r, p) => new { r, p.Persona })
            .ToListAsync(ct);
        var board = rows
            .Select(x => (x, skill: Ladder.Idle(x.r.Skill, x.r.LastPlayed, now)))
            .OrderByDescending(t => t.skill.Ordinal).ThenBy(t => t.x.r.SteamId, StringComparer.Ordinal)
            .Select((t, i) => new BoardRow(i + 1, t.x.r.SteamId, t.x.Persona, Ladder.Place(t.skill, t.x.r.Games), t.skill.Ordinal,
                t.x.r.Games, t.x.r.Wins, t.x.r.Losses))
            .ToList();
        cache.Set(CacheKey, (IReadOnlyList<BoardRow>)board, CacheFor);
        return board;
    }

    /// <summary>A standing as a player reads it: "Knight II", "Champion · 7th", "Unranked · 3/5".</summary>
    public static string Label(Standing s, int? place) =>
        s.Tier == "champion" && place is { } p ? $"Champion · {Ordinalise(p)}" : s.Label;

    public static string Ordinalise(int n) => (n % 100) switch
    {
        11 or 12 or 13 => $"{n}th",
        _ => (n % 10) switch { 1 => $"{n}st", 2 => $"{n}nd", 3 => $"{n}rd", _ => $"{n}th" },
    };

    /// <summary>One player's ranked standing and record, and their casual record.</summary>
    public async Task<object> MeAsync(string steamId, CancellationToken ct)
    {
        var row = await db.Ratings.AsNoTracking().FirstOrDefaultAsync(r => r.SteamId == steamId && r.Ladder == Rating.Ranked1v1, ct);
        var skill = row is null ? OpenSkill.Fresh : Ladder.Idle(row.Skill, row.LastPlayed, clock.GetUtcNow());
        var standing = Ladder.Place(skill, row?.Games ?? 0);
        var board = standing.Ranked ? await BoardAsync(ct) : [];
        var place = board.FirstOrDefault(b => b.SteamId == steamId)?.Place;
        var casual = await db.MatchPlayers.AsNoTracking().Where(p => p.SteamId == steamId)
            .Join(db.Matches.Where(m => m.Mode == "casual" && m.State == MatchState.Concluded), p => p.MatchId, m => m.Id, (p, m) => p.Outcome)
            .GroupBy(o => o).Select(g => new { g.Key, n = g.Count() }).ToListAsync(ct);
        // The Grand Tourney's online record (M27): entries, wins and the best placing, from the verified placings.
        var grand = await db.MatchPlayers.AsNoTracking().Where(p => p.SteamId == steamId)
            .Join(db.Matches.Where(m => m.Mode == "grand" && m.Origin == "grand" && m.State == MatchState.Concluded), p => p.MatchId, m => m.Id,
                (p, m) => p.Placing).ToListAsync(ct);
        return new
        {
            standing = Queue.Matchmaker.StandingJson(standing),
            label = Label(standing, place),
            place,
            of = board.Count,
            ranked = new { games = row?.Games ?? 0, wins = row?.Wins ?? 0, losses = row?.Losses ?? 0 },
            casual = new
            {
                wins = casual.Where(c => c.Key == "win").Sum(c => c.n),
                losses = casual.Where(c => c.Key is "loss" or "left").Sum(c => c.n),
            },
            grand = new
            {
                entered = grand.Count,
                won = grand.Count(p => p == 1),
                second = grand.Count(p => p == 2),
                best = grand.Where(p => p is > 0).Select(p => p!.Value).DefaultIfEmpty(0).Min(),
            },
        };
    }

    /// <summary>The top 100, and where the asker stands if they are not in it.</summary>
    public async Task<object> TopAsync(string steamId, CancellationToken ct)
    {
        var board = await BoardAsync(ct);
        var mine = board.FirstOrDefault(b => b.SteamId == steamId);
        return new
        {
            top = board.Take(Top).Select(Row).ToList(),
            me = mine is null ? null : Row(mine),
            of = board.Count,
        };
        static object Row(BoardRow b) => new
        {
            place = b.Place,
            persona = b.Persona,
            label = Label(b.Standing, b.Place),
            tier = b.Standing.Tier,
            games = b.Games,
            wins = b.Wins,
            losses = b.Losses,
        };
    }

    /// <summary>A player's last matches, newest first: the opponent, the score from their side, and how the rating moved.</summary>
    public async Task<object> HistoryAsync(string steamId, string? mode, int take, CancellationToken ct)
    {
        var mine = await db.MatchPlayers.AsNoTracking().Where(p => p.SteamId == steamId)
            .Join(db.Matches.AsNoTracking().Where(m => m.State == MatchState.Concluded || m.State == MatchState.Void)
                .Where(m => m.Origin == "casual" || m.Origin == "ranked" || m.Origin == "grand"), p => p.MatchId, m => m.Id, (p, m) => new { p, m })
            .Where(x => mode == null || x.m.Mode == mode)
            .OrderByDescending(x => x.m.CreatedAt).Take(Math.Clamp(take, 1, 50))
            .ToListAsync(ct);
        var matchIds = mine.Select(x => x.m.Id).ToList();
        var others = await db.MatchPlayers.AsNoTracking().Where(p => matchIds.Contains(p.MatchId) && p.SteamId != steamId)
            .Join(db.Players, p => p.SteamId, pl => pl.SteamId, (p, pl) => new { p.MatchId, p.Side, pl.Persona, p.Knight })
            .ToListAsync(ct);
        return new
        {
            matches = mine.Select(x =>
            {
                var change = ChangeOf(x.p);
                var mineFirst = x.p.Side == 0 ? new[] { x.m.ScoreA, x.m.ScoreB } : [x.m.ScoreB, x.m.ScoreA];
                return new
                {
                    match = x.m.Id,
                    mode = x.m.Mode,
                    at = x.m.EndedAt ?? x.m.CreatedAt,
                    outcome = x.m.State == MatchState.Void ? "void" : x.p.Outcome,
                    score = mineFirst,
                    opponents = x.m.Mode == "grand" ? [] : others.Where(o => o.MatchId == x.m.Id && o.Side != x.p.Side).Select(o => o.Persona).ToArray(),
                    rating = change is null ? null : ChangeJson(change, null),
                    // A Grand Tourney's (M27): where they finished, and the field rather than an opponent.
                    placing = x.p.Placing,
                };
            }).ToList(),
        };
    }

    public static object ChangeJson(RatingChange c, int? place) => new
    {
        before = c.Before.Label,
        after = Label(c.After, place),
        up = c.Up,
        promoted = c.Promoted,
        demoted = c.Demoted,
        placed = c.Placed,
        placement = c.After.Ranked ? (int?)null : c.After.Placements,
        of = Ladder.Placements,
    };
}
