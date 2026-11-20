using System.Text.Json;
using Qsj.Service.Ratings;

namespace Qsj.Service.Tests;

/// <summary>OpenSkill against openskill.py's own numbers (tools/openskill_ref.py --vectors), and the ladder.</summary>
public sealed class RatingTests
{
    private const double Tolerance = 1e-9;
    private static readonly OpenSkill Model = new();

    private static JsonElement Vectors() =>
        JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "openskill_vectors.json"))).RootElement;

    public static IEnumerable<TheoryDataRow<int>> Cases() =>
        Enumerable.Range(0, Vectors().GetProperty("cases").GetArrayLength()).Select(i => new TheoryDataRow<int>(i));

    [Theory]
    [MemberData(nameof(Cases))]
    public void Plackett_luce_matches_openskill_py(int index)
    {
        var c = Vectors().GetProperty("cases")[index];
        var teams = c.GetProperty("teams").EnumerateArray()
            .Select(t => (IReadOnlyList<Skill>)t.EnumerateArray().Select(p => new Skill(p[0].GetDouble(), p[1].GetDouble())).ToList()).ToList();
        var ranks = c.GetProperty("ranks").EnumerateArray().Select(r => r.GetInt32()).ToList();
        var got = Model.Rate(teams, ranks);
        var want = c.GetProperty("expected");
        for (var i = 0; i < got.Length; i++)
        {
            for (var j = 0; j < got[i].Length; j++)
            {
                Assert.Equal(want[i][j][0].GetDouble(), got[i][j].Mu, Tolerance);
                Assert.Equal(want[i][j][1].GetDouble(), got[i][j].Sigma, Tolerance);
            }
        }
    }

    [Fact]
    public void Ten_matches_in_a_row_stay_on_openskill_pys_path()
    {
        var run = Vectors().GetProperty("run");
        Skill a = OpenSkill.Fresh, b = OpenSkill.Fresh;
        foreach (var step in run.GetProperty("run").EnumerateArray())
        {
            (a, b) = step.GetProperty("a_won").GetBoolean() ? Model.Duel(a, b) : Swap(Model.Duel(b, a));
            Assert.Equal(step.GetProperty("a")[0].GetDouble(), a.Mu, Tolerance);
            Assert.Equal(step.GetProperty("a")[1].GetDouble(), a.Sigma, Tolerance);
            Assert.Equal(step.GetProperty("b")[0].GetDouble(), b.Mu, Tolerance);
            Assert.Equal(step.GetProperty("b")[1].GetDouble(), b.Sigma, Tolerance);
        }

        static (Skill, Skill) Swap((Skill W, Skill L) r) => (r.L, r.W);
    }

    [Fact]
    public void A_joust_has_no_draws()
    {
        Assert.Throws<ArgumentException>(() => Model.Rate([[OpenSkill.Fresh], [OpenSkill.Fresh]], [0, 0]));
    }

    [Fact]
    public void A_win_raises_and_a_loss_lowers_and_the_upset_moves_more()
    {
        var strong = new Skill(35, 2);
        var weak = new Skill(15, 2);
        var (w1, l1) = Model.Duel(strong, weak);
        var (w2, l2) = Model.Duel(weak, strong);
        Assert.True(w1.Mu > strong.Mu && l1.Mu < weak.Mu);
        Assert.True(w2.Mu - weak.Mu > w1.Mu - strong.Mu);
        Assert.True(strong.Mu - l2.Mu > weak.Mu - l1.Mu);
    }

    [Theory]
    [InlineData(-30.0, "page", 3, 0)]
    [InlineData(-5.0, "page", 3, 0)]
    [InlineData(-2.5, "page", 2, 1)]
    [InlineData(2.4, "page", 1, 2)]
    [InlineData(2.5, "squire", 3, 3)]
    [InlineData(17.4, "hedge_knight", 1, 8)]
    [InlineData(17.5, "knight", 3, 9)]
    [InlineData(32.4, "banneret", 1, 14)]
    [InlineData(32.5, "champion", 0, 15)]
    [InlineData(60.0, "champion", 0, 15)]
    public void The_cautious_estimate_picks_the_step(double ordinal, string tier, int division, int step)
    {
        // sigma 2 and a mu that gives the ordinal wanted.
        var s = Ladder.Place(new Skill(ordinal + 6, 2), 5);
        Assert.Equal(tier, s.Tier);
        Assert.Equal(division, s.Division);
        Assert.Equal(step, s.Step);
    }

    [Fact]
    public void Placements_hide_the_tier_until_the_fifth()
    {
        Assert.Equal("Unranked · 0/5", Ladder.Place(OpenSkill.Fresh, 0).Label);
        Assert.Equal("Unranked · 4/5", Ladder.Place(new Skill(40, 1), 4).Label);
        Assert.False(Ladder.Place(new Skill(40, 1), 4).Ranked);
        Assert.Equal("Champion", Ladder.Place(new Skill(40, 1), 5).Label);
        Assert.Equal("Knight II", Ladder.Place(new Skill(26, 2), 30).Label);
        Assert.Equal("Champion · 7th", RankedBoard.Label(Ladder.Place(new Skill(40, 1), 9), 7));
        Assert.Equal("Knight II", RankedBoard.Label(Ladder.Place(new Skill(26, 2), 9), 3));
    }

    [Theory]
    [InlineData(1, "1st")]
    [InlineData(2, "2nd")]
    [InlineData(3, "3rd")]
    [InlineData(4, "4th")]
    [InlineData(11, "11th")]
    [InlineData(12, "12th")]
    [InlineData(13, "13th")]
    [InlineData(21, "21st")]
    [InlineData(102, "102nd")]
    [InlineData(111, "111th")]
    public void Places_read_as_english(int n, string text) => Assert.Equal(text, RankedBoard.Ordinalise(n));

    [Fact]
    public void Five_wins_from_fresh_place_low_and_climbing_follows()
    {
        // The ladder's promise (settled at Start M26): you land a little low and climb.
        var me = OpenSkill.Fresh;
        var rival = new Skill(25, 3);
        for (var i = 0; i < 5; i++)
        {
            (me, _) = Model.Duel(me, rival);
        }
        var placed = Ladder.Place(me, 5);
        Assert.True(placed.Step is >= 3 and <= 9, $"placed at {placed.Label}");
        var step = placed.Step;
        for (var i = 0; i < 10; i++)
        {
            (me, _) = Model.Duel(me, rival);
        }
        Assert.True(Ladder.Place(me, 15).Step > step);
    }

    [Fact]
    public void An_idle_rating_grows_uncertain_slowly_and_never_past_a_newcomers()
    {
        var at = DateTimeOffset.FromUnixTimeSeconds(1_800_000_000);
        var settled = new Skill(30, 2);
        Assert.Equal(settled, Ladder.Idle(settled, at, at));
        Assert.Equal(settled, Ladder.Idle(settled, null, at));
        var month = Ladder.Idle(settled, at, at.AddDays(30));
        Assert.InRange(settled.Ordinal - month.Ordinal, 0.5, 1.5);
        var half = Ladder.Idle(settled, at, at.AddDays(182));
        Assert.InRange(settled.Ordinal - half.Ordinal, 3.0, 6.0);
        Assert.Equal(OpenSkill.Sigma0, Ladder.Idle(settled, at, at.AddYears(30)).Sigma, 1e-12);
    }

    [Fact]
    public void A_stand_in_rides_at_the_leavers_tier_and_knight_for_the_unranked()
    {
        Assert.Equal("knight", Ladder.FillTier(Ladder.Place(OpenSkill.Fresh, 2)));
        Assert.Equal("squire", Ladder.FillTier(Ladder.Place(new Skill(12, 2), 9)));
        Assert.Equal("champion", Ladder.FillTier(Ladder.Place(new Skill(45, 1), 90)));
    }
}
