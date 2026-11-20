using Microsoft.EntityFrameworkCore;

namespace Qsj.Service.Data;

/// <summary>
/// The service's database (M25): Azure SQL's free offer in the cloud, SQL Server in a container on
/// Compose. Teams are stored from the start (a match player has a side and a seat), so 2v2 (M28)
/// changes neither the schema nor the protocol. Ratings arrived with Ranked Joust (M26): one row per
/// player per ladder, and each ranked match player keeps their rating before and after.
/// </summary>
public sealed class QsjDb(DbContextOptions<QsjDb> options) : DbContext(options)
{
    public DbSet<Player> Players => Set<Player>();
    public DbSet<Ban> Bans => Set<Ban>();
    public DbSet<Match> Matches => Set<Match>();
    public DbSet<MatchPlayer> MatchPlayers => Set<MatchPlayer>();
    public DbSet<ServerNote> ServerNotes => Set<ServerNote>();
    public DbSet<AdminAction> AdminActions => Set<AdminAction>();
    public DbSet<Setting> Settings => Set<Setting>();
    public DbSet<Rating> Ratings => Set<Rating>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        b.Entity<Player>(e =>
        {
            e.HasKey(p => p.SteamId);
            e.Property(p => p.SteamId).HasMaxLength(20).IsUnicode(false);
            e.Property(p => p.Persona).HasMaxLength(64);
            e.Property(p => p.LastBuild).HasMaxLength(16).IsUnicode(false);
            e.HasIndex(p => p.Persona);
        });
        b.Entity<Ban>(e =>
        {
            e.Property(x => x.SteamId).HasMaxLength(20).IsUnicode(false);
            e.Property(x => x.Reason).HasMaxLength(200);
            e.Property(x => x.By).HasMaxLength(100);
            e.Property(x => x.LiftedBy).HasMaxLength(100);
            e.HasIndex(x => new { x.SteamId, x.LiftedAt });
        });
        b.Entity<Match>(e =>
        {
            e.Property(m => m.Id).HasMaxLength(24).IsUnicode(false);
            e.Property(m => m.Mode).HasMaxLength(16).IsUnicode(false);
            e.Property(m => m.Origin).HasMaxLength(16).IsUnicode(false);
            e.Property(m => m.Build).HasMaxLength(16).IsUnicode(false);
            e.Property(m => m.State).HasConversion<string>().HasMaxLength(16).IsUnicode(false);
            e.Property(m => m.CreatedBy).HasMaxLength(100);
            e.Property(m => m.ServerName).HasMaxLength(63).IsUnicode(false);
            e.Property(m => m.Address).HasMaxLength(64).IsUnicode(false);
            e.Property(m => m.Reason).HasMaxLength(16).IsUnicode(false);
            e.Property(m => m.Cause).HasMaxLength(200);
            e.Property(m => m.Winner).HasMaxLength(4).IsUnicode(false);
            e.Property(m => m.Digest).HasMaxLength(64).IsUnicode(false);
            e.Property(m => m.World).HasMaxLength(200);
            e.Property(m => m.TicketKey).HasMaxLength(64);
            e.Property(m => m.ReportKey).HasMaxLength(64);
            e.Property(m => m.RowVersion).IsRowVersion();
            e.Property(m => m.FirstLeg).HasMaxLength(24).IsUnicode(false);
            e.HasIndex(m => new { m.State, m.ExpiresAt });
            e.HasIndex(m => m.CreatedAt);
            e.HasMany(m => m.Players).WithOne().HasForeignKey(p => p.MatchId);
        });
        b.Entity<MatchPlayer>(e =>
        {
            e.HasKey(p => new { p.MatchId, p.SteamId });
            e.Property(p => p.MatchId).HasMaxLength(24).IsUnicode(false);
            e.Property(p => p.SteamId).HasMaxLength(20).IsUnicode(false);
            e.Property(p => p.Seat).HasMaxLength(8).IsUnicode(false);
            e.Property(p => p.Outcome).HasMaxLength(16).IsUnicode(false);
            e.Property(p => p.Knight).HasMaxLength(16).IsUnicode(false);
            e.HasIndex(p => p.SteamId);
        });
        b.Entity<Rating>(e =>
        {
            e.HasKey(r => new { r.SteamId, r.Ladder });
            e.Property(r => r.SteamId).HasMaxLength(20).IsUnicode(false);
            e.Property(r => r.Ladder).HasMaxLength(16).IsUnicode(false);
            e.Property(r => r.RowVersion).IsRowVersion();
            e.HasIndex(r => new { r.Ladder, r.Games });
        });
        b.Entity<ServerNote>(e =>
        {
            e.Property(n => n.MatchId).HasMaxLength(24).IsUnicode(false);
            e.Property(n => n.Kind).HasMaxLength(16).IsUnicode(false);
            e.HasIndex(n => n.MatchId);
        });
        b.Entity<AdminAction>(e =>
        {
            e.Property(a => a.Admin).HasMaxLength(100);
            e.Property(a => a.Action).HasMaxLength(40).IsUnicode(false);
            e.Property(a => a.Target).HasMaxLength(64);
            e.Property(a => a.Detail).HasMaxLength(400);
            e.HasIndex(a => a.At);
        });
        b.Entity<Setting>(e =>
        {
            e.HasKey(s => s.Key);
            e.Property(s => s.Key).HasMaxLength(64).IsUnicode(false);
            e.Property(s => s.UpdatedBy).HasMaxLength(100);
        });
    }
}

/// <summary>A Steam account that has signed in, or been named in a match.</summary>
public sealed class Player
{
    /// <summary>The SteamID64, as a decimal string (as in a ticket's sub).</summary>
    public required string SteamId { get; set; }

    /// <summary>The Steam persona name as Steam's Web API last reported it.</summary>
    public string Persona { get; set; } = "";

    public DateTimeOffset FirstSeen { get; set; }
    public DateTimeOffset LastSeen { get; set; }
    public string LastBuild { get; set; } = "";
}

/// <summary>A ban. Active while LiftedAt is null. Lifting keeps the row, so the history stays.</summary>
public sealed class Ban
{
    public long Id { get; set; }
    public required string SteamId { get; set; }
    public string Reason { get; set; } = "";
    public string By { get; set; } = "";
    public DateTimeOffset At { get; set; }
    public DateTimeOffset? LiftedAt { get; set; }
    public string? LiftedBy { get; set; }
}

public enum MatchState
{
    /// <summary>The server is being created, or is starting.</summary>
    Provisioning,

    /// <summary>The server said it listens; its address is handed out.</summary>
    Ready,

    /// <summary>A result arrived: complete or forfeit.</summary>
    Concluded,

    /// <summary>Nobody's record moves: a no-show, a lost server, the lifetime cap, an admin stop.</summary>
    Void,

    /// <summary>The server never came up.</summary>
    Failed,
}

/// <summary>One match on one game server.</summary>
public sealed class Match
{
    /// <summary>"m-" and ten base-32 characters.</summary>
    public required string Id { get; set; }

    /// <summary>casual or ranked: what the server's orders say.</summary>
    public string Mode { get; set; } = "casual";

    /// <summary>test (an admin's), casual or ranked (a queue's, M26).</summary>
    public string Origin { get; set; } = "test";

    public int TeamSize { get; set; } = 1;
    public string Build { get; set; } = "";
    public MatchState State { get; set; }
    public string CreatedBy { get; set; } = "";
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? ReadyAt { get; set; }
    public DateTimeOffset? EndedAt { get; set; }

    /// <summary>The server's lifetime cap from its creation, with time to start. Past it the server is gone.</summary>
    public DateTimeOffset ExpiresAt { get; set; }

    /// <summary>The container group (or container) name.</summary>
    public string? ServerName { get; set; }

    /// <summary>host:port, once ready.</summary>
    public string? Address { get; set; }

    /// <summary>complete, forfeit or void, from the report.</summary>
    public string? Reason { get; set; }

    public string? Cause { get; set; }

    /// <summary>The winning lane, A or B; empty for none.</summary>
    public string? Winner { get; set; }

    public int? ScoreA { get; set; }
    public int? ScoreB { get; set; }
    public string? Digest { get; set; }
    public int? Seconds { get; set; }
    public string? World { get; set; }

    /// <summary>The per-match keys (decided at Start M24). Cleared once the match ends.</summary>
    public byte[]? TicketKey { get; set; }

    public byte[]? ReportKey { get; set; }

    public List<MatchPlayer> Players { get; set; } = [];
    public byte[] RowVersion { get; set; } = [];

    /// <summary>1 for a server's first match; 2 and on for a casual rematch on the same server (M26).</summary>
    public int Leg { get; set; } = 1;

    /// <summary>A rematch's first match, whose server it rides on; null for a first leg.</summary>
    public string? FirstLeg { get; set; }

    /// <summary>Round wins that take the match: 3 casual, 5 ranked (settled at Start M26). 0 for the server's standard.</summary>
    public int Wins { get; set; }

    public bool IsLive => State is MatchState.Provisioning or MatchState.Ready;
}

/// <summary>A person in a match: their side (lane) and seat, and how it went for them.</summary>
public sealed class MatchPlayer
{
    public required string MatchId { get; set; }
    public required string SteamId { get; set; }

    /// <summary>0 for lane A, 1 for lane B: the team.</summary>
    public int Side { get; set; }

    /// <summary>The Hitboxes target id the orders seat them at.</summary>
    public int Target { get; set; }

    /// <summary>primary or second.</summary>
    public string Seat { get; set; } = "primary";

    /// <summary>pending, then win, loss, left, no_show or void from the report.</summary>
    public string Outcome { get; set; } = "pending";

    /// <summary>The knight who rode their chair, if one did.</summary>
    public string? Knight { get; set; }

    /// <summary>A ranked match's rating either side of it (M26). Null in casual, and in a void.</summary>
    /// <summary>A Grand Tourney's placing (M27): 1 champion, 2 runner-up, 3, 4, 8. Null for a joust.</summary>
    public int? Placing { get; set; }

    public double? MuBefore { get; set; }

    public double? SigmaBefore { get; set; }
    public double? MuAfter { get; set; }
    public double? SigmaAfter { get; set; }

    /// <summary>Ranked matches ridden before this one: how far through placements it was.</summary>
    public int? GamesBefore { get; set; }
}

/// <summary>
/// A player's rating on one ladder (M26): OpenSkill's mu and sigma, and the count that decides
/// placements. "ranked" is the 1v1 ladder; M28's 2v2 ladder is another row, never a schema change.
/// </summary>
public sealed class Rating
{
    public const string Ranked1v1 = "ranked";

    /// <summary>The 2v2 ladder (M28): its own rating, placements, tier and top 100.</summary>
    public const string Ranked2v2 = "ranked_2v2";

    public static string LadderOf(int teamSize) => teamSize == 2 ? Ranked2v2 : Ranked1v1;

    public required string SteamId { get; set; }
    public string Ladder { get; set; } = Ranked1v1;
    public double Mu { get; set; } = Ratings.OpenSkill.Mu0;
    public double Sigma { get; set; } = Ratings.OpenSkill.Sigma0;
    public int Games { get; set; }
    public int Wins { get; set; }
    public int Losses { get; set; }

    /// <summary>When the last rated match ended: sigma grows back from here (Ladder.Idle).</summary>
    public DateTimeOffset? LastPlayed { get; set; }

    public byte[] RowVersion { get; set; } = [];

    public Ratings.Skill Skill => new(Mu, Sigma);
}

/// <summary>What a game server sent: its ready note or its result, verbatim.</summary>
public sealed class ServerNote
{
    public long Id { get; set; }
    public required string MatchId { get; set; }

    /// <summary>ready or result.</summary>
    public required string Kind { get; set; }

    public DateTimeOffset ReceivedAt { get; set; }
    public bool Verified { get; set; }
    public string Body { get; set; } = "";
}

/// <summary>Every admin write, who made it and when.</summary>
public sealed class AdminAction
{
    public long Id { get; set; }
    public DateTimeOffset At { get; set; }
    public string Admin { get; set; } = "";
    public string Action { get; set; } = "";
    public string Target { get; set; } = "";
    public string Detail { get; set; } = "";
}

/// <summary>A runtime setting an admin can change: the queues' switches and the server caps. JSON.</summary>
public sealed class Setting
{
    public required string Key { get; set; }
    public string Value { get; set; } = "{}";
    public DateTimeOffset UpdatedAt { get; set; }
    public string UpdatedBy { get; set; } = "";
}
