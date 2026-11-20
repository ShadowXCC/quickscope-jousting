using Qsj.Service.Game;
using Qsj.Service.Grand;

namespace Qsj.Service.Queue;

/// <summary>
/// 2v2 (M28, docs/DESIGN.md "Online play", settled at Start M28): parties, and teams made from
/// duos, couch pairs and solos.
///
/// <list type="bullet">
/// <item><b>A duo</b> is a party under a code; either member queues or cancels for both, and SWAP
/// changes who rides primary. A <b>couch pair</b> is one account bringing two players, casual only.</item>
/// <item><b>Solos are teamed by role</b>, firm for their first 30 s (PRIMARY with SECOND, or anyone with
/// EITHER), then with anyone: the longer waiter has their pick.</item>
/// <item><b>A duo meets a duo</b> if one turns up within 30 s, then takes a team of paired solos.</item>
/// <item><b>Casual:</b> a solo with no partner after 60 s gets a knight second, and two lone solos
/// face each other that way rather than wait. Nobody ever faces a team of two knights.</item>
/// <item><b>Ranked</b> weighs teams by their mean mu on the 2v2 ladder, inside the same window as 1v1.</item>
/// </list>
/// </summary>
public sealed partial class Matchmaker
{
    /// <summary>One side of a 2v2 as it is being made: who rides primary and who second, person or knight.</summary>
    private sealed class Team
    {
        /// <summary>The primary's and the second's: a seeker and their slot, or null for a knight.</summary>
        public (Seeker S, int Slot)? Primary { get; init; }

        public (Seeker S, int Slot)? Second { get; init; }

        /// <summary>A duo or a couch pair, made before the queue: preferred against its own kind.</summary>
        public bool Premade { get; init; }

        /// <summary>Two solos the queue put together: split again, in casual, if they find nobody.</summary>
        public bool Solos { get; init; }

        public List<Seeker> People => new[] { Primary?.S, Second?.S }.OfType<Seeker>().Distinct().ToList();

        public DateTimeOffset Since => People.Min(p => p.Since);

        public double Mu => People.Average(p => p.Profile.Skill2.Mu);
    }

    private static bool Compatible(string a, string b) => a == "either" || b == "either" || a != b;

    private TimeSpan Waited(Seeker s, DateTimeOffset now) => now - s.Since;

    /// <summary>Whether two solos may ride together now: their roles fit, or both have waited past the firm 30 s.</summary>
    private bool Teamable(Seeker a, Seeker b, DateTimeOffset now) =>
        Compatible(a.Role, b.Role) || (Waited(a, now).TotalSeconds >= _o.RoleFirmSec && Waited(b, now).TotalSeconds >= _o.RoleFirmSec);

    /// <summary>Two solos as a team. <paramref name="a"/> waited longer, so where their picks clash, theirs stands.</summary>
    private static Team SoloPair(Seeker a, Seeker b)
    {
        var aPrimary = a.Role switch
        {
            "primary" => true,
            "second" => false,
            _ => b.Role != "primary",
        };
        return aPrimary
            ? new Team { Primary = (a, 0), Second = (b, 0), Solos = true }
            : new Team { Primary = (b, 0), Second = (a, 0), Solos = true };
    }

    /// <summary>A solo and a knight second, who takes whatever seat the solo did not pick (EITHER rides primary).</summary>
    private static Team WithKnight(Seeker a) => a.Role == "second"
        ? new Team { Primary = null, Second = (a, 0) }
        : new Team { Primary = (a, 0), Second = null };

    private void Pair2(List<Seeker> all, string queue, DateTimeOffset now, HashSet<string> taken, List<Found> starts)
    {
        var ranked = ModeOf(queue) == "ranked";
        var free = all.Where(s => !taken.Contains(s.SteamId) && s.Queues.Contains(queue)).ToList();
        if (free.Count == 0)
        {
            return;
        }
        var used = new HashSet<string>();
        var teams = new List<Team>();
        // The premade first: a duo whose partner is waiting too, and a couch pair (casual only).
        foreach (var s in free)
        {
            if (used.Contains(s.SteamId))
            {
                continue;
            }
            if (s.Paired)
            {
                var party = s.Party!;
                if (party.Members.All(m => free.Contains(m)))
                {
                    teams.Add(new Team { Primary = (party.Members[0], 0), Second = (party.Members[1], 0), Premade = true });
                    used.UnionWith(party.Members.Select(m => m.SteamId));
                }
                else
                {
                    used.Add(s.SteamId);
                }
            }
            else if (s.Couch is not null)
            {
                if (!ranked)
                {
                    teams.Add(new Team { Primary = (s, 0), Second = (s, 1), Premade = true });
                }
                used.Add(s.SteamId);
            }
        }
        // Solos, oldest first, each with the oldest who fits.
        var solos = free.Where(s => !used.Contains(s.SteamId)).ToList();
        foreach (var a in solos)
        {
            if (used.Contains(a.SteamId))
            {
                continue;
            }
            var b = solos.FirstOrDefault(x => !ReferenceEquals(x, a) && !used.Contains(x.SteamId) && Teamable(a, x, now));
            if (b is not null)
            {
                teams.Add(SoloPair(a, b));
                used.Add(a.SteamId);
                used.Add(b.SteamId);
            }
        }
        // Casual: a solo with nobody after 60 s rides with a knight second (decided at planning).
        if (!ranked)
        {
            foreach (var a in solos.Where(a => !used.Contains(a.SteamId) && Waited(a, now).TotalSeconds >= _o.KnightSec))
            {
                teams.Add(WithKnight(a));
                used.Add(a.SteamId);
            }
        }
        var matched = MatchTeams(teams, ranked, now);
        if (!ranked)
        {
            // Two solos who found nobody to face, both past 60 s: each takes a knight second and they
            // face each other (settled at Start M28: a match beats a wait).
            var left = teams.Where(t => !matched.Any(m => m.A == t || m.B == t)).ToList();
            var split = left.Where(t => t.Solos && t.People.All(p => Waited(p, now).TotalSeconds >= _o.KnightSec)).ToList();
            if (split.Count > 0)
            {
                var again = left.Except(split).ToList();
                foreach (var t in split)
                {
                    again.Add(WithKnight(t.People[0]));
                    again.Add(WithKnight(t.People[1]));
                }
                matched.AddRange(MatchTeams(again, ranked, now));
            }
        }
        foreach (var (a, b) in matched)
        {
            foreach (var p in a.People.Concat(b.People))
            {
                taken.Add(p.SteamId);
            }
            starts.Add(Make2(ModeOf(queue), a, b, now));
        }
    }

    /// <summary>Teams against teams, oldest first: a young duo only meets a duo; ranked takes the closest mean mu in the wider window.</summary>
    private List<(Team A, Team B)> MatchTeams(List<Team> teams, bool ranked, DateTimeOffset now)
    {
        var order = teams.OrderBy(t => t.Since).ToList();
        var done = new HashSet<Team>();
        var pairs = new List<(Team, Team)>();
        foreach (var t in order)
        {
            if (done.Contains(t))
            {
                continue;
            }
            Team? best = null;
            var bestGap = double.MaxValue;
            foreach (var o in order)
            {
                if (ReferenceEquals(o, t) || done.Contains(o) || !DuosFit(t, o, now))
                {
                    continue;
                }
                // Never two knights on one side against a lone person, nor a team with no person at all.
                if (t.People.Count == 0 || o.People.Count == 0)
                {
                    continue;
                }
                if (!ranked)
                {
                    best = o;
                    break;
                }
                var gap = Math.Abs(t.Mu - o.Mu);
                if (gap <= Math.Max(Window(now - t.Since), Window(now - o.Since)) && gap < bestGap)
                {
                    best = o;
                    bestGap = gap;
                }
            }
            if (best is not null)
            {
                done.Add(t);
                done.Add(best);
                pairs.Add((t, best));
            }
        }
        return pairs;
    }

    /// <summary>A premade team waits up to 30 s for its own kind before it takes anyone.</summary>
    private bool DuosFit(Team a, Team b, DateTimeOffset now)
    {
        bool Young(Team t) => t.Premade && (now - t.Since).TotalSeconds < _o.DuoWaitSec;
        return a.Premade == b.Premade || (!Young(a) && !Young(b));
    }

    /// <summary>A 2v2 found: lane A by a coin toss, each team's primary and second, knights where nobody sits.</summary>
    private Found Make2(string mode, Team a, Team b, DateTimeOffset now)
    {
        if (Random.Shared.Next(2) == 1)
        {
            (a, b) = (b, a);
        }
        var seats = new List<Orders.Seat>();
        var knights = new List<Orders.KnightSeat>();
        var people = new List<Seeker>();
        for (var side = 0; side < 2; side++)
        {
            var team = side == 0 ? a : b;
            // The knight rides at its solo's own 2v2 tier, Knight for the unranked.
            var solo = team.People[0];
            foreach (var (who, seat) in new[] { (team.Primary, 0), (team.Second, 1) })
            {
                var target = side * 2 + seat;
                if (who is not { } w)
                {
                    knights.Add(new Orders.KnightSeat(target, solo.Profile.FillTier2));
                    continue;
                }
                seats.Add(new Orders.Seat(w.S.SteamId, target, w.S.Profile.FillTier2, w.Slot, w.Slot == 1 ? w.S.Couch : null));
                if (!people.Contains(w.S))
                {
                    people.Add(w.S);
                }
            }
        }
        var spec = new FoundSpec(mode, people.Select(s => s.SteamId).ToList(), people.ToDictionary(s => s.SteamId, s => s.Profile.FillTier2))
        {
            Team = 2,
            Seats = seats,
            Knights = knights,
        };
        return Open(mode, 2, spec, people, now);
    }

    // ── Parties ──

    /// <summary>OPEN A PARTY, or INVITE A PARTNER: a party of one under a new code, to be joined by it.</summary>
    public void PartyOpen(string steamId)
    {
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s) || s.Client is null)
            {
                return;
            }
            if (s.Party is { } had)
            {
                TellParty(had);
                return;
            }
            if (Busy(s) is { } why)
            {
                s.Client.Send(Error("party", why));
                return;
            }
            string code;
            do
            {
                code = GrandCodes.New();
            } while (_parties.ContainsKey(code));
            var party = new Party { Code = code };
            Out(s);
            party.Members.Add(s);
            s.Party = party;
            _parties[code] = party;
            log.LogInformation("{SteamId} opened party {Code}", steamId, code);
            Reindex();
            TellParty(party);
        }
    }

    /// <summary>JOIN BY CODE: into a friend's party, as its second.</summary>
    public void PartyJoin(string steamId, string? code)
    {
        var raw = GrandCodes.Normalize(code);
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s) || s.Client is null)
            {
                return;
            }
            if (!GrandCodes.IsValid(raw))
            {
                s.Client.Send(Error("party", "That code has a typo."));
                return;
            }
            if (!_parties.TryGetValue(raw, out var party))
            {
                s.Client.Send(Error("party", "No party with that code."));
                return;
            }
            if (ReferenceEquals(s.Party, party))
            {
                TellParty(party);
                return;
            }
            if (party.Members.Count >= 2)
            {
                s.Client.Send(Error("party", "That party is full."));
                return;
            }
            var why = Busy(s) ?? party.Members.Select(Busy).FirstOrDefault(w => w is not null);
            if (why is not null)
            {
                s.Client.Send(Error("party", why));
                return;
            }
            if (party.Members.Any(m => m.Build != s.Build))
            {
                s.Client.Send(Error("party", BuildRefusal(s.Build) ?? "Update the game."));
                return;
            }
            LeaveParty(s, "");
            foreach (var m in party.Members)
            {
                Out(m);
            }
            Out(s);
            party.Members.Add(s);
            s.Party = party;
            log.LogInformation("{SteamId} joined party {Code}", steamId, party.Code);
            Reindex();
            TellParty(party);
        }
    }

    public void PartyLeave(string steamId)
    {
        lock (_gate)
        {
            if (_seekers.TryGetValue(steamId, out var s) && s.Party is not null)
            {
                if (s.Pending is not null)
                {
                    s.Client?.Send(Error("party", "Match found already."));
                    return;
                }
                if (s.Partner is { } p)
                {
                    Out(p);
                }
                Out(s);
                LeaveParty(s, "Your partner left.");
            }
        }
    }

    /// <summary>SWAP: who rides primary changes. Either member may press it, while no match is found.</summary>
    public void PartySwap(string steamId)
    {
        lock (_gate)
        {
            if (!_seekers.TryGetValue(steamId, out var s) || s.Party is not { Members.Count: 2 } party)
            {
                return;
            }
            if (party.Members.Any(m => m.Pending is not null))
            {
                s.Client?.Send(Error("party", "Match found already."));
                return;
            }
            party.Members.Reverse();
            Reindex();
            TellParty(party);
        }
    }

    /// <summary>
    /// The party <paramref name="steamId"/> is in, primary first, for the Grand Tourney's lobbies (M28):
    /// empty for none. Read from a snapshot without the queue's lock: the lobbies ask while holding
    /// their own, and the queue asks them (<see cref="InLobby"/>) while holding this one, so taking it
    /// here could deadlock the two.
    /// </summary>
    public IReadOnlyList<string> PartyOf(string steamId) =>
        _partyIndex.TryGetValue(steamId, out var members) ? members : [];

    /// <summary>Every party member's party, primary first: replaced whole after any change, read lock-free.</summary>
    private volatile IReadOnlyDictionary<string, string[]> _partyIndex = new Dictionary<string, string[]>();

    private void Reindex()
    {
        var index = new Dictionary<string, string[]>();
        foreach (var p in _parties.Values)
        {
            var ids = p.Members.Select(m => m.SteamId).ToArray();
            foreach (var id in ids)
            {
                index[id] = ids;
            }
        }
        _partyIndex = index;
    }

    /// <summary>A connected player's connection and name, for the Grand Tourney's lobbies to bring a partner in (M28).</summary>
    public (IQueueClient? Client, string Persona)? Who(string steamId)
    {
        lock (_gate)
        {
            return _seekers.TryGetValue(steamId, out var s) ? (s.Client, s.Profile.Persona) : null;
        }
    }

    /// <summary>Why <paramref name="s"/> cannot change parties now, or null.</summary>
    private string? Busy(Seeker s) =>
        s.Pending is not null ? "Match found already."
        : InLobby?.Invoke(s.SteamId) == true ? "Leave the lobby first."
        : null;

    /// <summary>Out of every queue (a party changing means its queue starts over).</summary>
    private void Out(Seeker s)
    {
        if (s.Queues.Count > 0)
        {
            s.Queues.Clear();
            s.Couch = null;
            if (s.Client is not null)
            {
                Status(s, Counts());
            }
        }
    }

    /// <summary><paramref name="s"/> leaves their party, which the other keeps (with its code) and is told <paramref name="line"/>.</summary>
    private void LeaveParty(Seeker s, string line)
    {
        if (s.Party is not { } party)
        {
            return;
        }
        party.Members.Remove(s);
        s.Party = null;
        if (party.Members.Count == 0)
        {
            _parties.Remove(party.Code);
        }
        Reindex();
        s.Client?.Send(new { op = "party", code = "", members = Array.Empty<object>() });
        if (party.Members.Count > 0)
        {
            foreach (var m in party.Members)
            {
                if (line != "")
                {
                    m.Client?.Send(new { op = "party_said", message = line });
                }
            }
            TellParty(party);
        }
        log.LogInformation("{SteamId} left party {Code}", s.SteamId, party.Code);
    }

    private void TellParty(Party party)
    {
        foreach (var me in party.Members)
        {
            me.Client?.Send(new
            {
                op = "party",
                code = GrandCodes.Show(party.Code),
                members = party.Members.Select((m, i) => new
                {
                    steam_id = m.SteamId,
                    name = m.Profile.Persona,
                    seat = i == 0 ? "primary" : "second",
                    you = ReferenceEquals(m, me),
                    connected = m.Client is not null,
                    standing = m.Profile.Standing2.Label,
                }).ToArray(),
            });
        }
    }
}
