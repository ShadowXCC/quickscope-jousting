# Quickscope Jousting — Core Game & Architecture Plan

## Context

`/home/shadowxcc/Projects/Quickscope Jousting` is empty — this is a greenfield Godot project, not a change to existing code. There is no git repo yet and Godot is not installed on this machine.

The goal is a competitive multiplayer duel game fusing *Call of Duty 4/MW2-era quickscoping* with *medieval jousting*: two mounted riders close on each other along a tilt barrier carrying bolt-action .408 sniper rifles (CheyTac M200 Intervention as the reference), trading timed scope-in shots as the distance collapses.

This phase is **planning only**. Subsequent sessions build it. The plan below locks every decision needed to start writing code, with concrete starting numbers for every tunable so implementation isn't blocked on design.

**Hard constraints carried through the whole plan:**
- Multiplayer-primary: online, LAN, and 2-player local splitscreen, plus an offline practice mode.
- Native Linux **and** Windows.
- Steam Deck is the floor hardware target, not an afterthought.
- Casual now; **matchmaking and ranked must be addable later without re-architecting**, which is why authority, progression, and hosting all get interface seams from day one.

---

## Locked Design Decisions

| Area | Decision |
|---|---|
| Horse control | On-rails forward path; player controls **throttle/brake + lateral weave + aim** |
| Lane geometry | **Tilt barrier** down the middle; riders pass left-shoulder to left-shoulder; barrier is real low cover |
| Pass structure | Multi-pass round; **each pass starts closer** (500 → 380 → 280 → 200 → 140m) |
| Camera | **Third-person riding, true first-person when scoped** |
| Damage | **Headshot = kill. Torso = wound** (2nd hit kills). Limb = graze |
| Horse | Body **blocks** shots and degrades speed/handling when hit; **never dies** |
| Quickscope | **Classic CoD snap window + reticle magnetism** (keeps controller/Deck competitive) |
| Scope render | **FOV zoom + overlay shader**, single render pass |
| Ammo | **Distance-gated chambering + hard cap** (rounds chamber at closing thresholds) |
| Round/match | Round ends on a kill; match is **first to 3 round wins** (best of 5) |
| 2v2 "second" | Spotter/loader with a **movable one-shot shield**; inherits the rifle on primary's death (drops shield) |
| Shield lifecycle | **One per round**; destroyed = gone until next round |
| Hit registration | **Server-authoritative with lag compensation** (favor-the-shooter hitbox rewind) |
| Transport | One interface, **ENet first** (LAN + direct IP), **Steam Networking slotted in later** |
| Hosting | **Player-hosted listen server, with host migration** |
| Splitscreen | **2 players local**, and a local pair can join an online match together |
| Practice | Static dummies + mobile non-firing bot + **firing duel bot** with difficulty tiers |
| Build order | **Authoritative sim from the first commit**; every mode runs through it |
| Language | **GDScript**; C++ GDExtension only if profiling on Deck demands it |
| Art style | **Stylized mid-poly, crisp silhouettes**, optimized for reading a rider at 500m |
| Tone | **Sincere medieval world, MLG-nostalgia meta layer** (heralds + killcams) |
| Camos | **Shader + pattern mask + palette** — a new camo is a data entry, not new art |
| Assets | **Greybox primitives now**, CC0 packs (Quaternius/Kenney) once silhouette testing matters |
| Arena | **One arena, data-driven** lane length / tilt height / gaps / obstacles |

---

## Core Mechanics Spec

All numbers are **starting values** to be tuned, and must live in exported resources (`ArenaLayout`, `RiderTuning`, `RifleTuning`) rather than hardcoded.

### Round & pass flow

A round is a sequence of passes at shrinking separation:

```
ROUND_START  → spawn at opposite ends of the tilt
  PASS n: CHARGE  → rails, closing, ammo chambers at thresholds
          CROSS   → riders pass; tilt blocks low shots
          TURN    → ~3s scripted turnaround; AIM STAYS LIVE (rear shots possible)
          RE-ARM  → ammo thresholds reset for the next pass
  → next pass at a shorter separation
ROUND_END    → on a kill
MATCH_END    → first to 3 round wins
```

Pass separations: `[500, 380, 280, 200, 140]` metres. Pass 6 and beyond **stay at 140m** and repeat until someone dies — this guarantees resolution with no draws and no round timeout rule.

The `TURN` phase is deliberately dangerous: aim stays live while the horse is scripted through the turnaround, so a rider who held their shot can punish an opponent's exposed back.

### Riding

| Parameter | Start value |
|---|---|
| Base gallop speed | 14 m/s |
| Throttle range | 8 – 18 m/s |
| Accel / brake | 6 / 10 m/s² |
| Lane width (per side of tilt) | 12 m |
| Lateral weave speed | 4 m/s |
| Lateral accel | 8 m/s² |
| Lean (cover behind horse neck) | ±25°, costs 30% lateral speed |

Throttle is the mind-game layer: brake to stabilise your sway and line up a long shot, sprint to deny the opponent their scope-in window and force a close-range exchange.

### Rifle & quickscoping

| Parameter | Start value |
|---|---|
| Hipfire cone | 6° |
| Scope-in animation | 260 ms |
| **Snap window** (perfect accuracy) | 180 – 300 ms after scope-in starts |
| Post-window accuracy | perfect, but full gallop sway applies |
| Reticle magnetism radius | 3.5°, strength ramps inside the snap window |
| Bolt cycle | 900 ms |
| Scoped FOV | 75° → 14° (~5.4× magnification) |
| Ammo cap | 3 |
| Chamber thresholds | 400m / 250m / 120m — one round each, per pass |

The accuracy curve is the whole game: wide cone at the hip, a perfect-accuracy spike as the scope settles, then sway-governed precision if you hold it. Magnetism is applied **client-side** on the local player's own view (aim direction is player input and is sent to the host as such) — this is required for the mechanic to feel right on a controller and is how the reference games did it.

### Damage & wounds

| Hit | Result |
|---|---|
| Head | Kill |
| Torso | Wound — **second wound kills** |
| Limb | Graze — minor scope sway spike |
| Horse body | **Blocked** (rider protected) + horse degraded |
| Shield (second only) | Blocked, **shield destroyed** |

Wound effects: −25% max speed, +60% scope sway, +20% bolt cycle time. Horse hits: −20% max speed each, stacking to a −60% floor; the horse never dies.

### The second (2v2)

Each team fields one **primary** (rifle) and one **second**. Roles are picked in the lobby and may be swapped between rounds.

The second's kit:
- **Range/mark** — paints the enemy, giving their primary a range + lead readout on the HUD. This is also the answer to unscoped spotting at 400m+.
- **Pass a chambered round** — hands ammo to the primary, letting a team exceed the per-threshold drip on one rider.
- **Shield** — a movable plate, ~1.2 × 1.0 m, swingable through a ±60° arc. Blocks exactly one shot, then is ripped away. One per round, restored at round start.
- **Inherit the rifle** — on the primary's death, drops the shield, takes the rifle, and the team collapses into the already-tuned 1v1 ruleset. No new systems needed for the endgame state.

Baiting out the shield with a deliberate shot becomes a core team tactic.

### Spotting at range

At 14° scoped FOV a 2m rider at 500m is roughly 20px tall — readable scoped, nearly invisible unscoped. That's intentional (the scope must matter), but each rider needs an unscoped spotting aid or long passes become blind. Solution: a **tall heraldic banner** on each rider, authored specifically to stay visible unscoped at 500m. Diegetic, on-theme, doubles as the team-colour identifier, and in 2v2 complements the second's ranging ability.

---

## Technical Architecture

### Authority model

One authoritative simulation, always. Practice mode is "host a match with one player and a bot" — never a separate code path. This is the single most important structural decision in the plan: it means netcode is never retrofitted.

```
CLIENT                              HOST (authority)
input (tick-stamped) ───────────▶  apply to sim
predict own rider locally          advance sim @ 60Hz
                       ◀─────────  snapshot @ 30Hz
reconcile own rider
interpolate remote riders
```

- **Sim tick:** 60 Hz fixed
- **Snapshot send:** 30 Hz, delta-compressed
- **Client interpolation buffer:** ~100 ms
- **Lag-comp rewind window:** capped at **250 ms** (bounds the "shot me behind cover" unfairness)
- **Host-side input delay** applied to the host's own input, so hosting confers no meaningful advantage

> **M1 result: this works, with four corrections to how netfox must be wired.**
> All four were found by measurement, not reading, and all four are the kind of
> fault that leaves the game looking like it works. Anything built on this
> layer — M2's hit registration above all — should assume they are load-bearing.
>
> 1. **State and input must live on different nodes.** netfox resolves where to
>    send input with `root.get_multiplayer_authority()`, the owner of the node
>    holding the *state*, and skips the send when that owner is itself. With
>    both on one node, a client owning its rider never sent its input at all
>    and the host simulated that rider with nothing. So `Rider` carries the
>    state and stays the host's for life; `RiderInput` is a child handed to the
>    player. Authority on it means "may fill this in".
> 2. **Predict a rider only on a peer that receives its input** — the host, and
>    a peer's own rider. Input is host-only by design, so a client predicting
>    the opposing rider is extrapolating from nothing.
> 3. **Derive the display transform outside `_rollback_tick`.** A peer does not
>    simulate a rider it has no input for, so a remote rider's state updates
>    while `_rollback_tick` never runs. Riders re-derive their transform after
>    every tick loop.
> 4. **netfox's `display_offset` is unusable with state-only nodes.** Set to 6
>    ticks to implement the ~100 ms buffer above, it applied snapshots hundreds
>    of ticks stale to riders the peer never simulates. It is 0, the buffer is
>    not implemented, and it is not currently needed: `TickInterpolator` does
>    the smoothing and the worst displayed jump at 250 ms is 0.25 m. Revisit
>    only if a worse link visibly stutters.
>
> netfox's `input_delay` (2 ticks, 33 ms) is a project setting applying to every
> peer, not just the host. That still achieves what the bullet above wants —
> hosting confers no advantage — and additionally hides some latency for
> clients, so it was taken as-is rather than reproduced host-side.
>
> **Riders do not move until the host names a start tick** and broadcasts it.
> Otherwise the host, whose clock starts when it hosts, has ridden some distance
> before a client joins, and the client's first state for it arrives as a jump.
> M3's `ROUND_START` should build on this rather than replace it.

### Lag-compensated hitscan

Godot's physics world can't be rewound, so don't try. Instead:

1. `HitboxHistory` keeps a per-rider ring buffer of hitbox transforms (head sphere, torso capsule, limb capsules, horse capsule, shield OBB) for the last 250 ms of ticks.
2. On a shot, the host rewinds to the shooter's view time and runs **analytic ray tests** (ray-vs-sphere / capsule / OBB) against those stored transforms.
3. **Static** world geometry (tilt, props, terrain) uses an ordinary `intersect_ray` — it doesn't move, so it needs no rewinding.
4. Nearest hit along the ray wins; zone determines the outcome.

This is deterministic, allocation-free, trivially unit-testable in isolation, and costs microseconds — no physics-world mutation anywhere.

### Netcode foundation — spike first

**netfox** (`foxssake/netfox`) provides `NetworkTime`, `NetworkTimeSynchronizer`, `RollbackSynchronizer`, `StateSynchronizer` and `TickInterpolator`, which covers the tick loop, clock sync, client-side prediction and remote interpolation. It does **not** do shooter-style hitbox rewind — that stays our own `LagCompensation` service either way.

**M0 includes a spike** to confirm netfox works on the installed Godot version. If it doesn't, hand-roll the tick loop: rails movement state is tiny and highly predictable (`distance_along_path`, `lateral_offset`, `speed`, `lean`, `aim_yaw/pitch`), so custom prediction is a few days of work, not a rewrite. The decision is isolated behind `net/net_clock.gd` either way.

> **M0 result: the spike passed — netfox 1.35.3 is in, on Godot 4.7.2.**
> `tools/netfox_spike.sh` runs a server and a client as two real processes over
> ENet and compares what each ended up believing. Clock sync completes, RTT is
> measured (~7–9 ms on loopback), input crosses the wire, state replicates, and
> both peers agree on both riders' positions to four decimals. The hand-rolled
> fallback above is therefore not needed. netfox is pure GDScript with no native
> code, so it carries no extra build or platform cost.
>
> Two findings from the spike that constrain how M1 is written:
>
> 1. **Godot 4.7's `ENetMultiplayerPeer` assigns random peer ids**, not 2, 3, 4.
>    Anything mapping a rider, player slot or team to a peer must do it
>    dynamically. This also matters for host migration (M9), where peer ids
>    cannot be assumed stable across a migration.
> 2. **netfox syncs its clock over RPC**, so `NetworkTime.start()` must not be
>    called until the connection is actually established — and on clients it is
>    a coroutine that must be awaited. Calling it in `_ready()` strands the
>    client awaiting an initial sync that never arrives, silent after the first
>    dropped RPC. `net_clock.gd` owns this ordering.
>
> netfox's own `NetworkEvents` autoload will start `NetworkTime` for you on
> connect. It is disabled (`netfox/events/enabled=false`) because we drive the
> lifecycle through the `NetTransport` seam instead; leaving it on double-starts
> the clock.
>
> Rollback *resimulation* only occurs when input arrives too late to apply in
> time, which over loopback often does not happen (observed in 2 of 3 runs, 3–57
> ticks). Deterministic rollback coverage therefore depends on
> `DebugLatencyTransport`, below — another reason it is not optional.

### Transport abstraction

```
NetTransport (interface)
├── ENetTransport          [phase 1]  LAN broadcast discovery + direct IP, zero deps
├── SteamTransport         [phase 2]  GodotSteam MultiplayerPeer: NAT punch, SDR relay, lobbies, invites
└── DebugLatencyTransport  [wrapper]  configurable delay / jitter / packet loss
```

`DebugLatencyTransport` is not optional — it is the primary netcode test instrument and must exist from M1. Being able to run two local instances at a simulated 80 ms / 5% loss is how hit registration gets validated without a second machine.

> **M1 result: built, plus a second instrument, because one of them cannot tell
> the whole truth.**
>
> `DebugLatencyTransport` (`scripts/net/latency_peer.gd`) impairs the send side
> only, with both ends configured, so `one_way_delay_ms` is exactly that and a
> round trip costs what both ends add. Receive is a straight pass-through,
> which sidesteps a real hazard: Godot reads `get_packet_peer()` *before* it
> reads the packet, so a receive queue has to answer metadata questions about a
> packet it has not handed over yet.
>
> Two limits follow from it sitting *above* ENet, and M2 should know both:
> - **Its loss figure covers unreliable traffic only.** A reliable packet
>   dropped there is gone for good, since ENet never learns it existed and so
>   never retransmits — which is not what a lossy link does, and would break
>   netfox's clock handshake outright. State and input are unreliable, so this
>   is the traffic that matters, but it is not the whole link.
> - **Its delay is quantised to one frame**, because releases happen in
>   `_poll`, which `MultiplayerAPI` calls once per frame.
>
> So `tools/net_sim.py` (from the author's nOSS project) is kept alongside it: a
> UDP proxy *below* ENet, where loss is real, retransmission is real and delay
> is precise. Reach for the wrapper to switch impairment on inside a running
> game; reach for the proxy when a number has to be exact. `tools/ride_check.sh`
> drives either, and `tools/run_tests.sh` runs both.

Note on GodotSteam: its `MultiplayerPeer` needs a matching Steamworks SDK version, and reports say **do not build it with MinGW**. Phase 2 will pin SDK/addon versions explicitly.

### Host migration

Chosen, but scheduled late (M9) — it's the most complex networking item here. What matters now is that it stays *possible*: `MatchState` must be a **fully serializable snapshot** of the authoritative sim (round number, pass index, scores, per-rider position/ammo/wounds/shield, RNG seed) from the very first commit. Migration then becomes "serialize, elect, transfer, re-handshake" rather than an archaeology project.

### Rendering & Deck budget

- **Mobile renderer**, chosen deliberately: the stylized flat-shaded art needs no SDFGI, volumetrics, SSAO or SSR, and Mobile has lower bandwidth cost plus cheaper MSAA — which matters doubly for 2-viewport splitscreen. Decide this in M0; migrating renderers after shaders are written is expensive.
- Baked lightmaps + one `DirectionalLight3D` with shadows.
- MSAA 2× (silhouette clarity at range is the whole art direction).
- Rider/horse LODs must **preserve silhouette** — no aggressive decimation that collapses the 500m read.
- Targets: **1v1 at 60 fps, 1280×800 on Deck**; 2P splitscreen 60 fps with resolution scaling.

### Progression

```
ProgressionStore (interface)
├── LocalProgressionStore   [now]    user:// save file
└── ServerProgressionStore  [later]  validated, matchmade-only stats for ranked
```

Tracked: kills, deaths, headshots, no-scopes, shields broken, horse hits, and rounds won / matches won / matches played each split **1v1 / 2v2 / combined**.

`CamoDefinition` is a Godot `Resource`: pattern texture ref, 2–4 palette colours, target slot (horse / rifle), unlock criterion. Per your direction, **everything is unlocked from the start for now**, behind a single `unlock_rules.all_unlocked` flag — so flipping unlocks on later (and restricting them to matchmade games) is a one-line change plus a backend, not a redesign.

The camo shader reads a mask channel baked into the models marking paintable surfaces, so one material serves every camo on both horse and rifle at zero extra GPU cost.

---

## Project Structure

```
project.godot
.gitignore                      # Godot: .godot/, exports, *.translation
addons/
  netfox/                       # if M0 spike passes
  gdUnit4/                      # unit tests for pure logic — gdUnit4 rather than
                                #   GUT, matching the nOSS project this repo takes
                                #   its conventions from
scripts/
  net/
    net_transport.gd            # interface
    enet_transport.gd
    steam_transport.gd          # phase 2
    debug_latency_transport.gd  # delay/jitter/loss injection
    net_clock.gd                # tick loop + clock sync (netfox or custom)
    snapshot.gd                 # delta-compressed state serialization — not written:
                                #   netfox's own encoders do the wire format, and
                                #   match_state.gd covers the serializable snapshot
                                #   that host migration needs
    hitbox_history.gd           # per-rider transform ring buffer
    lag_compensation.gd         # rewind + analytic ray tests
    host_migration.gd           # M9
  sim/                          # AUTHORITATIVE — no rendering, no input polling
    match_sim.gd                # root of authority
    match_state.gd              # serializable snapshot (host migration + ranked)
    round_flow.gd               # CHARGE/CROSS/TURN/RE-ARM state machine
    rider.gd                    # rails movement, throttle, lateral, lean
    rider_input.gd              # input properties, on their own node — see the M1
                                #   note under "Authority model" for why they cannot
                                #   share a node with state
    rails_path.gd               # lane path sampling
    arena_layout.gd             # ArenaLayout resource (lane, tilt, separations)
    rider_tuning.gd             # RiderTuning resource (every riding number)
    rifle.gd                    # scope state, bolt cycle, firing
    ammo_economy.gd             # distance-gated chambering
    shield.gd
    damage.gd                   # wound model
    hitboxes.gd                 # zone definitions
  ai/
    bot_rider.gd
    bot_difficulty.gd
  client/
    local_player.gd             # input + prediction + reconciliation
    remote_rider_view.gd        # interpolation
    aim_assist.gd               # client-side magnetism
    scope_controller.gd         # FOV zoom + overlay
    camera_rig.gd               # 3rd person ↔ 1st person scope transition
    splitscreen_manager.gd
  progression/
    progression_store.gd        # interface
    local_progression_store.gd
    stats_tracker.gd
    camo_definition.gd
    unlock_rules.gd
scenes/
  arena/tournament_grounds.tscn
  rider/rider.tscn
  ui/{hud,lobby,killcam,armory}.tscn
resources/
  tuning/{rider,rifle,arena_layout}.tres
  camos/*.tres
shaders/
  camo.gdshader
  scope_overlay.gdshader
tests/
  sim/                          # gdUnit4, no window: lane geometry, riding, match state;
                                #   later ammo economy, damage, ray math, unlock rules
  net/                          # two real processes over an impaired link (ride_check)
  spike/                        # the M0 netfox spike, kept as an engine-bump check
```

The `sim/` boundary is strict: nothing in it touches input, cameras, or rendering. That's what makes it runnable headless for a future dedicated server and testable without a window.

---

## Milestones

| # | Milestone | Done when |
|---|---|---|
| **M0** | ✅ **Done** (v0.1.0) — Setup: `git init`, Godot 4.7.2 pinned in `.tools/`, renderer locked to **Mobile**, **netfox spike passed**, Linux + Windows export templates | An empty scene exports and runs on both platforms — verified: Linux export on GPU, Windows export under Wine |
| **M1** | ✅ **Done** (v0.2.0) — Authoritative rails riding over LAN — grey capsules, throttle + lateral + lean, tilt barrier, CSP + interpolation, `DebugLatencyTransport` | Two clients ride convincingly at a simulated 80 ms / 5% loss — verified from 0 to 250 ms and through two independent impairment instruments |
| **M2** | Rifle, scope, snap window, magnetism, lag-compensated hitscan | Hit registration verified honest at 0/40/80/150/250 ms |
| **M3** | Round/pass flow, progressive separation, ammo economy, wounds, horse blocking | A full 1v1 round plays to a kill |
| **M4** | Complete 1v1 match loop, HUD, killcam | First-to-3 match playable start to finish |
| **M5** | 2v2 + second role: ranging, round-passing, shield, rifle inheritance | 2v2 playable, handoff collapses cleanly into 1v1 rules |
| **M6** | 2P splitscreen; splitscreen pair joins an online match | Two local players fill one online 2v2 team |
| **M7** | Bots + practice mode (dummies / mobile / firing duel bot w/ tiers) | All three practice tiers usable; bots fill offline match slots |
| **M8** | Progression, stats, camo shader + definitions, armory UI | Camos applied to horse and rifle, stats persisting |
| **M9** | Host migration | Host quits mid-round and the match continues |
| **M10** | Steam transport: `SteamTransport`, lobbies, friend invites | Internet match between two machines with no port forwarding |
| **M11** | Art pass (CC0 → custom), audio, herald/announcer, Deck perf pass | 60 fps at 1280×800 on Deck-class hardware |

Matchmaking and ranked sit beyond M11 and are explicitly enabled by the `ServerProgressionStore`, headless-capable `sim/`, and serializable `MatchState` seams built in from the start.

---

## Verification

**Netcode (the part most likely to be subtly wrong):**
- Run two or three local instances against `DebugLatencyTransport` at 0 / 40 / 80 / 150 / 250 ms with 0–5% loss. Hit registration must stay honest from the shooter's view at every setting.
- Assert in-sim that a shot resolved by the host matches the shooter's local prediction; log and surface divergences rather than swallowing them.
- Verify the rewind window clamp: a 400 ms-ping client must not be able to kill someone who reached cover 300 ms ago.
- Host migration: kill the host process mid-round and confirm the match resumes with identical scores, ammo, wounds, and shield state.

**Pure logic (GUT unit tests, no window needed):**
- `ammo_economy` — correct chambering at each threshold, cap respected, re-arm on pass reset.
- `damage` — head/torso/limb/horse/shield outcomes, wound stacking, two-torso-hits-kill.
- Ray-vs-sphere/capsule/OBB math — hit/miss/grazing/edge cases against known-good values.
- `unlock_rules` — each criterion fires at the right stat threshold.
- `round_flow` — pass separations descend as specified and clamp at 140m; no draw state is reachable.

> **M1 result:** the netcode bullets above are automated in
> `tools/ride_check.sh`, which runs two real processes and compares what each
> ends up believing. Input is zeroed for the last three seconds of a run, which
> drives lean, weave, speed and aim to exact fixed points — so those are
> compared to 1e-3 rather than to a tolerance, and they agree to four decimals
> at every latency tested. `tools/run_tests.sh` sweeps 0/40/80/150/250 ms at 5%
> loss and then repeats the 80 ms case through the proxy with real loss.
>
> Ride quality is measured as how far a rider's *displayed* position moves
> beyond what it could have ridden that frame, counted across frames rather
> than taken from the single worst one. A lone multi-metre jump is almost
> always the other Godot process losing a slice of wall clock on a busy
> machine; the faults worth catching produced jump frames by the hundred.
>
> Still to do, and deliberately not claimed yet: asserting in-sim that a
> host-resolved shot matches the shooter's prediction, and the rewind-window
> clamp — both need the rifle, so they land with M2.

**Feel and performance (manual, every milestone):**
- Quickscope rhythm on **both** mouse and controller — the snap window must be hittable on a Deck.
- Silhouette read test: can you spot and range an opponent at 500m, scoped and unscoped?
- Deck-class profiling at each of M4, M6, M11: 1v1 and 2P splitscreen, frame time and GPU budget.
- Run the game from a Windows export, not just the editor, before closing any milestone.

---

## Notable Risks

| Risk | Mitigation |
|---|---|
| ~~netfox incompatible with Godot 4.7.x~~ | **Resolved in M0:** spike passed on 4.7.2, netfox adopted. `tools/netfox_spike.sh` is kept as a regression check for future engine bumps |
| netfox wired in a way that looks right and is not | **Partly realised in M1:** four such faults found, all silent, all listed under "Authority model". Mitigation is the instrument, not care: `tools/ride_check.sh` compares two real processes at fixed points, which is what turned each of them from invisible into obvious |
| Magnetism tuning makes mouse or controller strictly better | Tune both inputs in the same session at M2; magnetism strength is an exported tunable |
| Host migration complexity | Scheduled at M9, but `MatchState` is serializable from commit 1 |
| 500m readability on a 1280×800 Deck screen | Heraldic banner spotting aid + silhouette-preserving LODs; tested explicitly at M4 |
| Mobile renderer limits discovered late | **Locked in M0** and verified live (`Vulkan 1.4.351 - Forward Mobile`) in both exports, before any shader is authored |
| Shield + wound + horse-degrade interactions create a degenerate meta | All values in `.tres` tuning resources; balance pass gated on M5 playtesting |
