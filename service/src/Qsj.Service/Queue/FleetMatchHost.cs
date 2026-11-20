using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Qsj.Service.Data;
using Qsj.Service.Ratings;
using Qsj.Service.Servers;

namespace Qsj.Service.Queue;

/// <summary>The matchmaker's way to the database and the fleet: a scope per call, since the matchmaker outlives them.</summary>
public sealed class FleetMatchHost(IServiceScopeFactory scopes, IOptions<QueueOptions> options, TimeProvider clock)
    : IMatchHost, Grand.IGrandHost
{
    /// <summary>A Grand Tourney's server (M27): its people as entrants, its draw in the orders.</summary>
    public async Task<string> StartGrandAsync(Grand.GrandSpec spec, CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var match = await scope.ServiceProvider.GetRequiredService<Fleet>().StartAsync(
            new StartRequest(spec.Accounts, "grand", 1, "grand", Grand: spec), "lobby", ct);
        return match.Id;
    }

    public async Task<QueueProfile> ProfileAsync(string steamId, CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<QsjDb>();
        var ban = await db.Bans.AsNoTracking().Where(b => b.SteamId == steamId && b.LiftedAt == null).Select(b => b.Reason).FirstOrDefaultAsync(ct);
        var row = await db.Ratings.AsNoTracking().FirstOrDefaultAsync(r => r.SteamId == steamId && r.Ladder == Rating.Ranked1v1, ct);
        var persona = await db.Players.AsNoTracking().Where(p => p.SteamId == steamId).Select(p => p.Persona).FirstOrDefaultAsync(ct) ?? "";
        var skill = row is null ? OpenSkill.Fresh : Ladder.Idle(row.Skill, row.LastPlayed, clock.GetUtcNow());
        var standing = Ladder.Place(skill, row?.Games ?? 0);
        return new QueueProfile(persona, skill, row?.Games ?? 0, standing, Ladder.FillTier(standing), ban);
    }

    public async Task<IReadOnlyDictionary<string, QueueSwitch>> SwitchesAsync(CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        return await scope.ServiceProvider.GetRequiredService<SettingsStore>().QueuesAsync(ct);
    }

    public async Task<string> StartAsync(FoundSpec spec, CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var fleet = scope.ServiceProvider.GetRequiredService<Fleet>();
        var o = options.Value;
        var match = await fleet.StartAsync(new StartRequest(spec.Accounts, spec.Mode, 1, spec.Mode,
            spec.Mode == "ranked" ? o.RankedWins : o.CasualWins, FillTiers: spec.FillTiers), "matchmaker", ct);
        return match.Id;
    }

    public async Task CancelAsync(string matchId, string cause, CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        await scope.ServiceProvider.GetRequiredService<Fleet>().StopAsync(matchId, "matchmaker", ct, cause);
    }

    public async Task<ServerReady?> ReadyAsync(string matchId, CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<QsjDb>();
        var match = await db.Matches.AsNoTracking().Include(m => m.Players).FirstOrDefaultAsync(m => m.Id == matchId, ct);
        if (match is null || match.State is MatchState.Failed or MatchState.Void or MatchState.Concluded)
        {
            throw new FleetException("server", "Server failed to start.");
        }
        if (match.State != MatchState.Ready || match.Address is null)
        {
            return null;
        }
        var tickets = await scope.ServiceProvider.GetRequiredService<Fleet>().TicketsAsync(match, ct);
        return new ServerReady(match.Id, match.Address, tickets);
    }
}
