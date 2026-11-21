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
| Camera | **Third-person riding, true first-person when scoped**. **Amended at v0.28.1:** first person scoped or not from M29, with a centred CoD-style crosshair and the shot leaving from the eye; third person survives only in cinematics and the spectator's chase toggle. See [First person](#first-person-m29) |
| Damage | **Headshot = kill. Torso = wound** (2nd hit kills). Limb = graze |
| Horse | Body **blocks** shots and degrades speed/handling when hit; **never dies** |
| Quickscope | **Classic CoD snap window + reticle magnetism** (keeps controller/Deck competitive). **Amended at v0.28.1:** from M29 magnetism is a pad's only, at the hip and scoped; it had applied to the mouse too since M2 |
| Scope render | **FOV zoom + overlay shader**, single render pass |
| Ammo | **Distance-gated chambering + hard cap** (rounds chamber at closing thresholds) |
| Round/match | Round ends on a kill; match is **first to 3 round wins** (best of 5) |
| 2v2 "second" | **Rides the same horse, seated in front**; spotter with a spyglass and a **movable one-shot shield**; inherits the rifle on the primary's death (decided in M5) |
| 2v2 seating | **One horse per team, two seats.** The primary drives and shoots over a raised sight; the second screens its chest (decided in M5). **Amended at v0.28.1:** from M29 every sight is the rider's eye, which clears the second whatever the formation |
| Shield lifecycle | **One per round**; destroyed = gone until next round |
| Hit registration | **Server-authoritative with lag compensation** (favor-the-shooter hitbox rewind) |
| Transport | One interface, **ENet first** (LAN + direct IP), **Steam Networking slotted in later**. **Amended at v0.22.2:** Steam arrives at M23 for Open Field only (friend invites and lobby codes over Steam's relay, on App ID 480 until an own App ID); ENet stays for LAN, direct IP and the matchmade dedicated servers. See [Online play](#online-play-m23-m28) |
| Hosting | **Player-hosted listen server, with host migration**. **Amended at v0.22.2:** the matchmade modes ride on **dedicated servers** (M24) - a headless server nobody sits in, one per match or tourney on Azure Container Instances, with no migration. Open Field stays player-hosted |
| Splitscreen | **2 players local, side by side**, devices claimed rather than assigned; a local pair can join an online match and may take any two free chairs (decided in M6). **Amended at v0.28.1:** from M29 the split is a setting, **top and bottom by default**, keeping the full screen's horizontal field of view so a rider keeps its pixels |
| Practice | Static dummies + mobile non-firing bot + **firing duel bot** with difficulty tiers; a tier is a set of human limits and never a hit roll, and the dummies are both a chair holding its line and a row of standing targets at every pass range (decided in M7). **Six tiers and four riding styles from M19** (planned at v0.18.5): Page, Squire, Hedge Knight, Knight, Banneret and Champion, with Squire, Knight and Champion unchanged; Rusher, Marksman, Ambusher and Weaver over them, deciding how a bot rides and when it shoots, never how well it aims |
| Build order | **Authoritative sim from the first commit**; every mode runs through it |
| Language | **GDScript**; C++ GDExtension only if profiling on Deck demands it - **or to reach a native library nothing else can**, which is what the one extension so far, `qsj_native`, is for (decided at v0.13.6: Discord presence) |
| Art style | **Faceted low-poly, flat colour**, crisp silhouettes, optimized for reading a rider at 500m. One flat colour per surface and no authored textures; the geometry is generated from numbers in this repo (decided at M12) |
| Tone | **Sincere medieval world, MLG-nostalgia meta layer** (heralds + killcams). The herald is on-screen text with a natural-harmonic horn behind it; the rifle is a modern crack, and that contrast is the joke (M11). The pageant is played straight and the kit is not: the helm's visor is a block of **pixelated shades** (decided at M12). **The menus are the exception**: an even mashup in every element, medieval chrome and MLG mixed together (decided at v0.13.7, built from M14; [UI_FLOW.md](UI_FLOW.md) §2) |
| Camos | **Shader + pattern mask + palette** — a new camo is a data entry, not new art |
| Assets | **Generated from numbers in this repo, not downloaded** (decided at M12) — `tools/gen_art.gd` bakes every model, committed as `.tres` and verified to regenerate byte for byte (text, not the binary this originally said - see the M12 decisions). The rifle and the plate were always built this way; M12 extended it to the horse and the rider, M13 to the ground. The rifle is a **CheyTac M200 Intervention** as of v0.13.4 - the reference this document names in its first paragraph, which the model had never actually been - built by `KitArt` from the same constants rather than baked, because its geometry is what the shot path reads. The greybox stays in the scenes as what the fit is measured against |
| Pause | **Freeze offline, overlay online** (decided at v0.13.1). Escape or the pad's Start opens a menu over the pass; a session with no peers in it stops dead by pausing the tree, and one with real peers keeps riding behind the menu and says so. Either player of a splitscreen pair opens the one shared menu, and both players' hands come off the controls either way |
| Settings | **Four numbers in `user://settings.json`**: mouse aim, stick aim, volume, hip field of view. All client-side; the field of view is an argument to `RifleTuning`, never a write to it, and `fov_scoped` stays locked because the zoom is the mechanic. No key rebinding and no per-player split yet. **Built at M14** (v0.14.0): one Settings page, the Tinkerer, shared by the main menu and the pause menu, in four tabs - Controls, Audio, Display, Gameplay & accessibility - and `settings.json` at version 2 with a migration from 1. **Rebinding built at M16** (v0.16.0): the riding and match actions, one key or mouse button and one pad input each, a clash swaps, edited in the one action map M6 kept rather than a second set of actions, saved as overrides in `settings.json` version 3 ([UI_FLOW.md](UI_FLOW.md) §4.6); still no per-player split. **Amended at v0.28.1 (M29):** mouse aim on Counter-Strike's scale with a DPI readout, scoped sensitivity, a crosshair editor, viewmodel bob and field of view, and the couch split; `settings.json` version 4 |
| Discord | **Rich Presence, always on, presence only** (decided at v0.13.6). Ported from nOSS's D186: the Discord Social SDK is loaded at runtime by `qsj_native` and `Connect()` is never called, so there is no login and no token - the Discord app already running on the machine publishes what it is handed. A missing extension or a missing library means presence is off and nothing else changes. Shows the screen, or in a match the mode, team size, round, score (this player's side first), party size and match time; **never** an address, a peer's name or a camo. No in-game switch, by choice; off when headless, in harness scenes, and with `--no-discord`. **Linux floor (v0.18.4):** the extension is built with Godot's own Linux SDK and asks for glibc 2.28, as Godot does; status itself needs 2.29, because Discord's library does. **A knight may be named from M19** (planned at v0.18.5): "Duel 1v1 vs Ser N0sc0pe". The 128 knights are characters shipped with the game, not people; a person's name is still never shown |
| Arena | **One arena, data-driven** lane length / tilt height / gaps / obstacles |
| World | **A world rolled per match around the one arena** (decided at v0.16.3, built M17-M18, v0.17.0-v0.18.0). The lists are unchanged; what surrounds them comes from a seed: one of four landscapes, one of three terrains, landmarks that suit the landscape, faceted mountains several km out, and a shader sky. Weather (Clear / Rain / Storm / Snow) and time (Dawn / Noon / Dusk / Night) are rolled with it and **fixed for the match**. Random by default; the host may pin any of the four. **Look and sound only**: the one simulation change is a larger flat field, the same size in every world. See [The wider world, weather and time](#the-wider-world-weather-and-time-m17-m18) |
| Menus | **Full-screen pages over a live joust** (decided at v0.13.7, built M14-M16; M14 built at v0.14.0). nOSS's page framework ported across; flavour names with plain subtitles (RIDE ALONE / THE LISTS / TRAINING YARD / THE ARMORY / THE TINKERER / RAGE QUIT); two bots jousting behind every page; a skippable intro sting; pixel fonts, surface textures, button glyphs and a menu music loop all **generated from numbers in this repo**, extending M12's decision to the UI. Single player: Duel and Tourney live (the Tourney from v0.20.0); THE LONG ROAD live from v0.21.0 (M21), and Story has its own locked tile. Online Casual and Online Comp locked until matchmaking (Casual Joust added at v0.16.1). They open at M26, and a GRAND TOURNEY tile joins them at M27 (planned at v0.22.2). **The lobby room for online and couch play is a page over the arena** (decided at Start M15, built at v0.15.0), not a menu screen the session crosses out of: no scene change between room and match, and the `tests/net` harnesses never meet it. **The Armory reworked at M16** (v0.16.0): one turning rider showcase, unlocks on, knighthood (honorifics and earned titles), up to eight profiles, a profile picked per seat on Squire Up. The flow is [UI_FLOW.md](UI_FLOW.md) |
| Offline sessions | **Closed** (decided at v0.13.7, built M14). Duel, Practice, couch play and the attract mode bind to loopback and take no peers: no port on the LAN, no firewall prompt. Only an online host listens. Pausing still keys off peers (`NetClock.is_solo()`), not the port |
| Bots | **128 built-in knights** (decided at v0.18.5, built M19). Every bot that shoots is a named knight - full mashup, "Ser N0sc0pe the Bold" - with a heraldic device in a muted tone of its lane colour and any camo. The roster is generated from numbers in this repo and committed, so it is **the same on every install and fixed for ever**: name, epithet, device, tier and style. Knights ride wherever a bot does: Duel, the Training Yard, lobby and couch chairs, and the attract joust. Each profile keeps a record against each knight. See [The field and the tourney](#the-field-and-the-tourney-m19-m20). **One exception, amended at v0.20.1:** a Long Road partner rides at the road's tier under their own name, for that run only, and keeps their fixed tier everywhere else |
| Tourney | **Single elimination against the field** (decided at v0.18.5, built at v0.20.0). 4 to 32 entrants, best of 3, a ramp of tiers shifted by a grade, the bots' own matches rolled rather than ridden, and a loss puts you out. One venue for the whole tourney, a season, and a day that goes by from dawn to night. Saved between matches. **Multiplayer later**: one match at a time while everyone watches, bots filling the empty places. **Planned at v0.22.2** as the GRAND TOURNEY (M27): 8 entrants, ready-up starts the draw, casual only, and 2v2 brackets at M28 |
| Crowd | **Heard and seen, but not in Duel or practice** (decided at v0.18.5, built at v0.20.0). Generated stands and spectators, and cheers, gasps and groans. Fullest in a tourney and loudest in its final; also online, on the couch and behind the menus. Duel and the Training Yard have no stands and no crowd sound at all; the herald stays everywhere |
| Long Road | **A long roguelike road to the capital, then ride on until you fall** (decided at v0.20.1; the road built at M21, v0.21.0; the purse is M22). About seven stretches of jousts, shops, inns, events and games of chance, each ending at a town that is a checkpoint. Then the King's Champion, then a ride-on with no checkpoints. Every death costs a life; out of lives falls back to the last town while fall-backs last. A blended ramp of tiers and styles over four grades; days, four seasons, weather fronts and drifting lands. Crowns, gear, one-use items and curses; roguelite unlocks and kits beside the usual camos, titles and a trophy. 1v1 or 2v2, with a knight or a couch second. See [The Long Road](#the-long-road-m21-m22) |
| Lives and wounds | **Only on the Long Road** (decided at v0.20.1). Everywhere else a round starts clean and nobody has lives. On the Long Road a living rider's wounds and the horse's lameness carry from round to round and joust to joust until mended; a death clears them. Opponents' wounds carry within their joust only |
| Online modes | **Casual Joust, Ranked Joust and the GRAND TOURNEY, matchmade on dedicated servers** (decided at v0.22.2, built M23-M28). 1v1 first and 2v2 at M28. A 15 s accept prompt; the queue runs while the player browses the menus and may interrupt a local match; a player who drops has 60 s to come back, then forfeits (ranked) or is replaced by a knight (casual); a crashed server voids the match. Steam persona names with the profile's title; quick-chat only between strangers. Open to anyone with the build. See [Online play](#online-play-m23-m28) |
| Ratings | **OpenSkill (Weng-Lin), shown as the knights' tiers** (decided at v0.22.2, built at v0.26.0). Page to Champion with divisions, the number hidden; 5 placement matches; no seasons; a skill window that widens until it finds anyone. A separate 2v2 ladder at M28. The Grand Tourney never moves a rating |
| Service & cloud | **A C# service on Azure, built with Terraform** (decided at v0.22.2, built from M25). ASP.NET Core on Container Apps; Azure SQL's free offer; Key Vault; ACR Basic; managed identities; game servers on Container Instances, one per match; East US 2; dev and prod; budget alerts, Azure Policy and a cost workbook under a $10 a month ceiling. A private GitHub repo with Actions over OIDC, ending the local-only rule at M25. Taught as it goes in four docs under `docs/azure/` |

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

**Riders swap sides of the tilt at every turnaround** (decided in M3). "Left shoulder
to left shoulder" and "a barrier down the middle" only hold together on the way
back if the barrier changes hands, so each rider wheels round and rides the other
side.

**The barrier is exactly as long as the pass** (decided in M3), from 500 m down to
140 m, so riders begin a pass level with its two ends and close alongside it the
whole way — the lists define the pass rather than decorating its middle, and they
visibly close in as the ladder descends. During a turnaround the lists are
**withdrawn altogether** and re-laid at the next pass's length, which is what lets
a rider cross the centre line wherever its pass left it. It also means the
turnaround has no cover in it whatsoever, which is what the phase is for.

**The turnaround is the game's, not the rider's** (decided in M3). A pass ends when
both riders have withdrawn as far as the next pass's start line; the turnaround
then wheels each one through 180°, crosses it to the other side, and leaves it on
that line. So **throttle decides the shooting and when the crossing happens, and
never where the next pass begins** — both riders start every pass dead level, at
exactly the separation the ladder asks for, however unevenly they rode the pass
before.

A horse only ever travels the way it is facing, which is why the turnaround reads
where the rider is rather than the clock: one short of the line runs out to it and
then wheels, one that overshot wheels first and canters in. There is no time cap on
the withdrawal — capping it only moved ground out of the player's gallop and into a
scripted canter, which measured *longer* between passes, not shorter.

**Ammunition supply is a match setting, not a fixed rule** (decided in M3). The
drip below is one of three (`MatchRules`): the drip with unspent rounds carrying
over, the same drip emptied at every turnaround, and a fixed count per pass with no
distance gating — which is the **default**, as the rule that needs no explaining
to someone riding their first pass. **Five rounds a pass from v0.20.2** (it was three), and
the drip's marks sit just inside each step of the ladder, so a full 500 m pass earns five
and each pass down it earns one fewer: 5, 4, 3, 2, 1.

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
| **Snap window** (perfect accuracy) | 180 – 280 ms after scope-in starts (280 after the first playtest; see below) |
| Post-window accuracy | perfect, but full gallop sway applies |
| Reticle magnetism radius | 3.5°, strength ramps inside the snap window; **pads only from M29** |
| Bolt cycle | 900 ms, **worked with the rifle down** — see below |
| Scoped FOV | 75° → 14° (**6.25×** magnification — corrected in M2: the plan said ~5.4×, which is 75/14, but what an eye reads is the ratio of the tangents of the half-angles) |
| Ammo cap | 7 — the ceiling; a rider without gear holds a **full chamber of 5** (v0.20.2, was 3) |
| Rounds a pass (fixed rule) | **5** (v0.20.2, was 3); the picker offers 1–7 |
| Chamber thresholds | 450 / 350 / 250 / 180 / 120 m — one round each, per pass (v0.20.2, was 400 / 250 / 120) |

**The bolt is worked unscoped (v0.12.1).** A shot leaves a spent chamber: the cycle does not begin until the player lets the scope down, and the scope cannot come back up until the bolt is home. Firing does not drop the scope for you, and no separate reload input exists — coming off the glass is the reload. So a missed shot costs a scope-out, 900 ms unscoped with no magnification, and a fresh scope-in, where before the bolt cycled under a scope that never had to come down and there was no reason ever to leave it. A held scope button brings the sight back up the tick the block lifts, on a fresh snap window; the unscoped cycle is paid in full either way, and the scope has never been a press anywhere in this codebase.

**From M29 (built at v0.29.0) the rifle is aimed in first person** with a centred crosshair, and every shot, hip or scoped, leaves from the eye in the helm rather than a sight at chest height; aim pitch widens to ±85°. None of the numbers above change. See [First person](#first-person-m29).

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

Each team fields one **primary** (rifle) and one **second**, and the two of them
**ride the same horse** — the second seated in front. One horse per team, so a
2v2 arena holds two mounts and four riders, and the pass ladder, the crossing,
the turnaround and the ride-out are all still questions about two bodies closing
on each other. Everything M1 to M4 measured about the geometry is untouched.

**Decided in M5**, these twelve answers being what the milestone was built to:

| Question | Decision |
|---|---|
| Where the second rides | **On the primary's horse, seated in front** |
| 1v1 vs 2v2 | **`MatchRules.team_size`** (1 or 2) — a choice the host broadcasts, like the ammunition rule |
| What ends a round | **A team wiped out.** The second inherits the rifle; the round runs until every rider on one team is dead |
| "The gap" | Between **each team's foremost rider** — with one horse a team that is one body, so the ladder reads exactly as it did |
| Who drives | **The primary.** Throttle, weave and lean stay the rifle carrier's, as in 1v1 |
| The second's body | **Real cover.** Another volume in the ray order: the second crouches in front, so the primary's chest is screened and its **head, plus a hand's breadth of shoulder**, is what is left. The crouch is forced by the geometry — see below |
| The primary's sight | **Raised to 2.70 m — the rifle comes up, not the rider**, so the view and the shot line clear the second without lifting the primary out of its own cover. **Retired at M29 (v0.29.0):** every sight is the eye, at 2.85 m, which clears the second by 0.32 m whatever the formation |
| The handoff | The corpse falls and **the survivor slides back into the saddle**, which is the already-tuned 1v1 silhouette. Built in full at v0.18.2: every dead rider leaves the horse before the reseat, and the survivor sits up as a primary |
| The shield | **One plate, one job per shot.** Its pose follows the second's aim through ±60°, and it covers the primary's head *or* the second's chest, never both. A plate screening the head stands in front of the primary's sight, so a scoped camera leaves out its own team's plate (v0.18.3) |
| Passing a round | **Dropped: one shared pool.** Sharing a horse means sharing the ammunition, so the pair have one chamber count and the hand-off is not a mechanic |
| The mark | **A spyglass, held.** Anything inside it is ranged continuously while it is up — and a glass up is a shield not swinging |
| Short-handed | **The round rides 2v1.** An empty chair is an empty chair; a leaver does not end anybody's match |

The second's kit, as built:
- **Spyglass** — held up, it ranges whatever it is pointed at and puts a range and lead readout on its primary's HUD. Also the answer to unscoped spotting at 400 m+. Raising it is the second's own `scope` input, so it rolls back exactly as the rifle's scope-in does.
- **Shield** — a movable plate, ~1.2 × 1.0 m, carried through a ±60° arc by the second's aim and held flat to what is coming. **From M29 (v0.29.0) it is steered on the second's riding keys instead** - throttle raises and lowers it, strafe carries it across -, so a second in first person can watch the enemy while it covers, and it gains a vision slit and a tinted window. Blocks exactly one shot, then is ripped away. One per round, restored at round start. It freezes where it was while the glass is up, which is the trade the role turns on. At the stated size it never leaves the centre line, so what the second chooses is whether it is up and which round it spends — see below.
- **Its body** — the screen, and the reason the role has a geometry rather than a loadout. See below.
- **Inherit the rifle** — on the primary's death the survivor reseats into the saddle and takes the rifle, and the team collapses into the already-tuned 1v1 ruleset. No new systems for the endgame state.

**The vertical ordering is the whole of 2v2, as the horse's neck was the whole
of M3.** M3 found that a charging rider has its own horse's neck between it and
the opponent, with the neck's top (2.135 m) above the centre of the chest
(2.05 m) and below its upper edge — so a level shot at the chest is the horse's
to take and the head is a kill. A second adds one more body to that stack, and
**it has to crouch**:

```
  3.03 ─┐
  2.86  │  o  primary's head          <- the kill, and it is clear
  2.69 ─┘
  2.70 ─┐
  2.53  ┆  ░░ primary's shoulder      <- a hand's breadth, also clear
  2.53 ─┐  ▓▓▓ ────────────────────┐
  2.36  │  o  second's head         │  <- what a chest-high round meets
  2.19 ─┘  ▓▓▓                      │
  2.14     ╱ horse's neck            │  the screen
  2.05     ▓▓ primary's chest centre │
  1.40 ────▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓──┘
  1.05  ███████████ horse ███████████
        z=-1.5   z=-0.7        z=+0.1
```

**The crouch is forced, and it was forced the hard way.** The first build seated
the second upright at the same height as its primary, which is what the decision
as written implies — and the stack test found a primary that could not be shot
at all from the front. Two identical bodies in line cannot screen a chest and
leave a head: a torso capsule tops out at 2.70 m and a head sphere starts at
2.69 m, so anything tall enough to cover the one covers the other with it. No
amount of raising the primary helps either, because **a rider cannot both look
over somebody and hide behind them** — lift its chest clear of the screen and
the screen is no longer in front of it.

Dropping the second 0.50 m resolves it, and is the posture the role describes
anyway: a spotter crouched forward over the withers behind a plate, not a
passenger sitting up straight. What that buys, in metres:

| Band | Whose |
|---|---|
| up to 2.135 m | the horse's neck, as M3 found |
| 1.40 – 2.53 m | **screened** by the second — mostly by its head |
| 2.53 – 2.70 m | the primary's shoulder: clear, and a wound |
| 2.69 – 3.03 m | the primary's head: clear, and the kill |

So the shape of a 2v2 round is: **a round aimed at the primary's chest is a
round aimed at the second's head.** Baiting the plate and killing the screen are
the same shot, which is better than the decision asked for — the screen is a
target rather than a wall. The primary's head stays the 0.17 m sphere the whole
design is built around, 0.019° wide at 500 m, and a hand's breadth of shoulder
comes with it.

**The sight is the rifle coming up, not the rider.** The primary's sight sits at
2.70 m, clear of the second's 2.53 m silhouette and still below its own head at
2.86 m: a rider holding over its teammate. Raising the body instead would be the
contradiction above.

**And the plate moves without turning.** A plate *tilted* 60° up presents its
edge to a level shot and stops nothing; the first version did exactly that and
let a round straight past a plate swung at the primary's head. It is held flat to
what is coming, and the arc carries it up, down and across.

**What the arc does not buy, which is worth stating because the decision asked
for it.** M5's decision was a plate that covers the primary's head *or* the
second's chest, never both. The plate docs/DESIGN.md specifies does not reduce to
that: at 1.2 × 1.0 m it is taller than the 0.50 m between the two riders' heads,
and a ±60° swing on a 0.55 m arm moves it 0.48 m — less than its own half-width.
So it never leaves the centre line. The choice the second actually makes is
whether the plate is up at all, and **which single round it spends itself on**.
A smaller plate or a longer arm would restore the original reading; both numbers
are in `.tres` and the test pins the current behaviour either way.

**A wound on the second costs it what it actually does**: the plate swings more
slowly through its arc and the glass wanders, so the range readout degrades.
The ordinary rider penalties — speed, sway, bolt — are waiting for it if it
inherits the rifle.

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
3. **Static** world geometry (tilt, props, terrain) uses an ordinary `intersect_ray` — it doesn't move, so it needs no rewinding. *(Changed in M2: it is resolved analytically too, by `StaticWorld`, built from the same `ArenaLayout` the grounds are generated from. See the result note below.)*
4. Nearest hit along the ray wins; zone determines the outcome.

This is deterministic, allocation-free, trivially unit-testable in isolation, and costs microseconds — no physics-world mutation anywhere.

> **M2 result: this works, and the honesty is measured rather than asserted.**
> `tools/shot_check.sh` runs two real processes that quickscope each other,
> puts each reticle exactly on the opponent's chest as that peer's own screen
> shows it, fires inside the snap window where there is no cone and no sway,
> and then requires that the host resolved every round the way the shooter did.
> Not within a tolerance — the same zone, on the same rider. Across 0, 40, 80,
> 150 and 250 ms round trip at 5% loss: **zero unexplained divergences**, with
> 94–100% of resolved shots finding a rider at ranges from 288 m to 491 m.
>
> Three decisions make the two answers identical by construction, and they are
> load-bearing for M3 onward:
>
> 1. **One copy of the maths.** The shooter predicts and the host resolves
>    through the same `Rifle.line_for` and the same accumulation order in
>    `LagCompensation`. Riders are considered in ascending lane order and the
>    world last, always, because a distance tie goes to whatever was tested
>    first — and a shot that grazes two volumes at once is precisely the shot
>    an argument about hit registration is ever about.
> 2. **Nothing random is sent.** Spread and sway are pure functions of the fire
>    tick, so both sides derive the same line from the same number. There is no
>    RNG stream position to replicate, to rewind, or to carry through a host
>    migration.
> 3. **Ticks are netfox state labels, not wall clock.** Simulating tick *N*
>    produces the state netfox files under *N + 1*, and
>    `get_last_known_state()` speaks that language. `HitboxHistory` is keyed the
>    same way, so "where the shooter saw them" is a lookup rather than an
>    estimate. Key it to the simulated tick instead and every rewind lands one
>    tick out — a third of a metre at a gallop, which at 500 m is most of a head.
>
> **A fifth netfox fault, found the same way as M1's four — and the first of
> two mistakes about whose clock a tick belongs to.**
> `RollbackSynchronizer.get_last_known_state()` does *not* return the current
> tick on a peer that owns the state, though its documentation says it does.
> netfox declines to broadcast state for a *predicted* tick — one it had no
> input for and carried the last one through — and only advances the
> latest-state tick past that guard. That is right of netfox: it is refusing to
> send guesses. But it means the call returns the last tick the host had **real
> input** for, trailing the present by 1–5 ticks over an 80 ms link and more as
> latency grows.
>
> Used as a view time, it made the host disagree with *itself*: it fired at what
> was on its screen and then resolved the shot against the rider as it had been
> up to five ticks earlier. Three shots in nine came back as a different zone,
> at every latency except zero. The fix is a definition rather than a
> workaround — **if this peer owns the target's state, it is looking at the
> present and there is nothing to rewind** — so the host rewinds zero and a
> client rewinds by exactly how far behind the host's broadcast has left it.
>
> **A shooter's state at its own fire tick is not knowable to the host, and
> pretending otherwise was the costlier mistake.** netfox syncs a client to the
> host's time plus about half the round trip, so that input stamped into the
> future arrives in time to be applied — which means **a client's current tick
> runs several ticks past the host's**, measured here at 4 to 5 over an 80 ms
> link. A shot message then takes a one-way delay to arrive and still lands
> before the host has got there. So the ordinary case is a fire tick in the
> host's future, not an edge case.
>
> Clamping that tick down to the present looks harmless and is not. It resolved
> the shooter's own position two ticks stale — 0.3 to 0.7 m, which at 490 m is
> twice the width of the chest being aimed at — and the fire tick also seeds the
> spread and the sway, so **outside the snap window the host would have derived
> a different shot line from the shooter entirely**. That fault is invisible to
> a test that only fires inside the window, where both are zero; it was found by
> tracing the ticks, not by a failing assertion.
>
> The rule that replaced it: **the shooter describes its own origin, speed and
> scope state at the tick it fired, and the host bounds each part of that
> description by how far it could have changed in the ticks the host has not
> simulated.** Every bound shrinks to nothing as that shortfall does, so on a
> clean link nothing is taken on trust at all. The scope bound is one-sided,
> because a rifle can always have been dropped to the hip but cannot have come
> up faster than real time — so a client claiming a snap window the host never
> saw it enter is still caught, and the catch tightens as latency falls.
> Overshoots past a bound are counted and asserted to be zero. The raw gap is
> reported rather than asserted on, because it grows with latency by design:
> 0.0000 m through the in-engine wrapper, 0.70 m through the below-ENet proxy
> where loss is real.
>
> **The alternative was to make the host wait** until its own clock reached the
> fire tick, which is exact and needs no bounds at all. It was built, measured
> and rejected: waiting inflates the rewind by the clock lead, and at 250 ms
> round trip that consumes the entire 250 ms fairness window and begins denying
> shots at the top latency the design supports. Exactness bought with the
> victim's protection is the wrong trade.
>
> **How late a shot may arrive and how stale a view may be are two different
> quantities, and conflating them fabricated shots.** The rewind window bounds
> the second — it is the victim's protection. An earlier version clamped the
> *fire tick* to it as well, on the reasoning that an old tick should not be
> trusted. Then a reliable shot message stuck behind ENet's retransmissions
> arrived **230 ticks late, nearly four seconds**, and was duly resolved at the
> oldest tick the window allowed: a shot invented from a position its shooter
> had never been at, with the wrong seed and so the wrong spread. It showed up
> as a 64 m gap between the shooter's account of itself and the host's.
>
> The honest answer is that such a shot is gone. The fire tick is kept exactly
> as sent and refused only when the history no longer reaches it — about a
> second, four times the rewind window — and those refusals are reported rather
> than counted as faults, because a shot lost to a stalled link is the link's
> doing. Arriving late buys nothing either: the bolt is measured from the fire
> tick and the carrier's scope pair, and `Rifle.note_shot` only moves forward,
> so an old tick cannot unspend a shot already taken.
>
> Worth recording because of what it cost to find. The harness had grown four
> *relaxations* for the 600 ms case — the hit rate, the bolt, the scope claim,
> and the shooter's account of its own position — each looking like an honest
> statement about where the design stops. Three of the four were symptoms of
> this one fault and of clamping the fire tick, and fixing the cause took them
> with it. Only the hit rate was real, because the clamp turns hits into misses
> on purpose. A relaxation is a claim about where a design stops working; these
> were wrong about it three times out of four.
>
> **The rewind cap is tested, not just written down.** A shooter's view time
> trails the host by about its one-way delay, so nothing in the sweep above ever
> reaches the 250 ms cap — it only engages somewhere past a 500 ms round trip.
> So the harness has a case there: at 600 ms, 7 rewinds are cut short and 5 of
> them deny the shooter a hit it had predicted. Those are counted separately
> from the headline, as `shot_clamped_divergences`, so a disagreement the bound
> caused on purpose can never quietly pay for one nothing explains. The geometry
> claim itself — a target who reached cover 300 ms ago cannot be hit — is a unit
> test, where it can be stated exactly.
>
> **A shot cannot travel as rollback input.** Everything in `RiderInput` is
> continuous, which is what makes it safe to send unreliably: a lost packet is
> covered by redundancy or by carrying the last value forward. A trigger pull is
> the opposite — one tick, must not be lost, must not arrive twice, and has a
> side effect the simulation cannot take back, so it cannot be resimulated the
> way rollback resimulates everything else. It travels as its own reliable
> message carrying the tick it was fired on, and **the tick is what makes it
> idempotent**: `Rifle.note_shot` is a no-op for a tick it has already seen, so
> the shooter charging its own bolt and the host confirming the same tick back
> are one event, not two. The bolt is never sent, only derived, which is also
> what stops a shooter being charged its own latency.

> **The bolt being worked unscoped did not change that, and the reason is worth
> recording (v0.12.1).** Making the cycle start at the unscope rather than at
> the shot looks like it must put the bolt on the wire: it now depends on when
> the rider came off the scope, which is a function of input over time, and a
> latch for "this rifle has been worked" is exactly the derived-but-unreplicated
> variable the M3 lesson below is about.
>
> It needs neither. Because scoping back in is blocked for the whole cycle, **a
> scope that came up after the shot is itself the proof that the cycle ran** —
> nothing else can lift the gate. So the question is one integer comparison
> against `Rider.scope_up_tick` / `scope_down_tick`, which are the same fact as
> `scope_time` in the unit a fire tick can be compared against, and which are
> replicated for the accuracy curve's sake anyway. The gate in
> `Rider._advance_scope` and `Rifle.cycle_start` are one rule read from two
> places, and that is load-bearing: soften the gate and the predicate becomes
> wrong rather than merely generous.
>
> **What this buys is the late message.** The pair is bookkeeping about the
> scope, not about the shot, so it is recorded whether or not a peer knows a
> shot happened. A client fires at 1000 scoped since 990 and releases at 1005;
> the host learns of the shot at 1030, but it has already simulated 1005–1030
> from that client's own input, so it holds `up=990, down=1005` and derives the
> bolt home at 1059 — the shooter's own answer, with no resimulation and no
> latency charged. A replicated latch cannot do this: it would have been
> computed through 1005–1030 with a stale fire tick and started the cycle at
> 1030, costing the shooter 400 ms it did not spend.
>
> **The host asks with live values and needs no bound for it.** It evaluates at
> the fire tick while holding the pair as it stands now, which may be older than
> that tick (the usual case, the shooter's clock running ahead) or newer (the
> late message). Newer only ever forgives, because `up` can have passed the shot
> only by a re-scope the gate allowed, and it allows one only once the cycle
> finished — so a newer pair turns blocked into clear and never the reverse.
> Older reaches the same answer by the third branch of `cycle_start`.
>
> **The one impurity, stated rather than hidden.** The gate reads
> `last_shot_tick` inside the tick function and that is not rollback state. Its
> blast radius is two peers, because `_set_prediction` turns prediction off for
> riders a peer has no input for, so no third peer ever simulates the shooter's
> seat. The only divergence window is a shot message delayed past the host's
> simulation of the release; the host then does not block the re-scope, its
> state wins, and the first branch has both peers agree the bolt is clear. A
> stalled link therefore means the shot effectively did not cycle the bolt —
> shooter-favouring, bounded and self-healing, which is the direction every
> other trade in this path leans. The host's scope ceiling is one-sided the
> helpful way too: a gated peer claims a *lower* scope time, which is always
> accepted, so `scope_mismatches` cannot be tripped by the gate.
>
> **The fully pure alternative was considered and rejected:** "the scope cannot
> come up within 900 ms of coming down, shot or no shot" removes the impurity
> entirely, and changes the quickscope loop everywhere rather than only after a
> shot.

> **Anything that indexes rollback state has to roll back with it.** This was
> M3's worst bug and the one most worth keeping. A turnaround mirrors a rider's
> `distance` onto the far side's rail and flips its `side` in the same instant:
> the two numbers only mean anything together. `side` looked derivable - it is a
> pure function of the shared timeline - so it was a plain variable rather than
> netfox state. A rollback then restored the distance and not the side, and the
> resimulation found the side already swapped, concluded there was nothing to do,
> and left the rider with an unmirrored distance on a mirrored rail.
>
> It struck only the rider whose input crossed the network, because that is the
> only input late enough to force a resimulation - so **one rider mirrored and
> the other did not**, and a pass that should have begun 412 m apart began 9 m
> apart, with the riders practically on top of each other. The fix is to make
> `side` replicated state, paired with the distance it indexes, and to leave the
> display path deriving only the heading, which is not state and has no
> transition to miss.
>
> **And the price of the fix is worth stating, because it looks like a
> regression.** A remote rider's side now arrives with its distance rather than
> being worked out locally, so a client is a tick or two behind the host at the
> one instant the side changes - two sample ticks in 599, measured. That is the
> correct trade: the alternative pairs a present-tick side with a stale distance,
> which is the half-swapped rider all over again, just transiently. The round
> check therefore counts a mismatch on a sample that straddles a swap as lag and
> a mismatch anywhere else as a fault, rather than allowing a budget of
> disagreeing ticks.
>
> Three things hid it. It needs a resimulation to land on one particular tick of
> a three-second turn; it needs the drip supply rules, because only there can a
> rider spend three rounds in one approach; and it needs those three rounds to
> hit horses, because a pair at the -60% speed floor rides a pass slowly enough
> for late input to matter. The default supply rule hands out one round a pass
> and never reproduced it in four runs.

> **M3 revision: the lists define the pass, and the turnaround is the game's.**
> Two changes after the first playable build, and the second came out of the
> first.
>
> **The barrier is as long as the pass** rather than a fixed 120 m. Riders begin
> level with its two ends and close alongside it the whole way, and it closes in
> with the ladder — 500 m down to 140 m. It is withdrawn altogether through a
> turnaround and re-laid shorter, which is what lets a rider cross the centre
> line wherever its pass left it, and it leaves the turnaround with no cover in
> it at all.
>
> That made the barrier a thing a shot has to be resolved *against at a tick*:
> its length is a pure function of the shared timeline, derived identically by
> the shooter and the host, exactly as a rider's side and heading already were.
> A fixed barrier would have resolved a rear shot against cover that was not
> there.
>
> **The turnaround now hands back an even start.** A pass ends when both riders
> have withdrawn to the next pass's line; the turnaround wheels each one round,
> crosses it over and leaves it *on* that line. So throttle decides the shooting
> and when the crossing happens, and never where the next pass begins. Measured:
> every pass now starts at exactly the ladder's separation with both riders on
> the same mark — 380.0 m, both at 160.0 m — where before it drifted with how
> they had ridden (385.9 m, and 229 m when the rollback fault was in).
>
> **A horse only ever travels the way it is facing**, which is what decides the
> order of the movements and why they are driven by position rather than by the
> clock. A rider short of the line runs out to it and then wheels; one that
> overshot wheels first and canters in. The first version spun everyone on a
> fixed schedule and then hauled them to the line, which reversed a horse 100 m
> at a canter.
>
> **And the heading had to become replicated state, for the same reason the side
> did.** Deriving it from the timeline only works while a turnaround runs to a
> fixed schedule; once *when* a horse spins depends on *where* it is, the heading
> is simulated, and anything simulated has to roll back.
>
> **A capped withdrawal measured longer, not shorter.** Bounding the ride-out at
> 6 s looked like it would keep the early passes moving. It did the opposite:
> the ground the player no longer gallops has to be cantered by the turnaround
> instead, at a slower scripted pace, and the gap between passes came out at
> 19.3 s against 16–23 s for an uncapped one that the player rides. The cap is
> gone; a rider at its slowest still reaches the line, so a ride-out always
> ends, and the rail-end backstop still makes a draw unreachable. How long a
> withdrawal takes is now the player's choice, paid for with an exposed back.

> **M3 result: the round plays, and three faults came out of playing it twice
> rather than once.**
>
> The phase is a timeline, not a current phase. The host schedules each
> transition for a tick a little ahead (`phase_lead_ms`, 200 ms) and every peer
> derives its phase from the same list of entries, broadcast whole for the
> reasons the lane mapping is. That is what makes the round survive rollback: a
> resimulated tick asks about a phase it has already been through and gets the
> same answer. `tools/round_check.sh` measured the consequence — host and client
> agreed on phase, pass, round **and both riders' sides at all 320 sample
> ticks** of a two-pass round at 80 ms / 5%.
>
> **A one-off write to rollback state is not a state change.** Placing riders on
> the line at a round start was a write made between tick loops, and
> `distance`, `lateral` and `speed` are netfox rollback properties: netfox
> restores what it had buffered and resimulates, so the placement survived only
> until the next late input. It looked like it worked, because the *first* round
> of a match is placed before there is any history to restore. The second round
> began its first pass **229 m apart instead of 500**, wherever the previous
> round had happened to end — with the whole ladder shifted under it and the
> ammunition thresholds measured against the wrong gap. The fix is to hold the
> rider on the line *inside* the tick function, every tick of `ROUND_START`,
> which also makes it idempotent and rollback-proof by construction. Nothing but
> a test that plays two rounds could have found it.
>
> **Predictions have to be keyed by who fired, not just when.** A shot's
> prediction was filed under its fire tick alone. Two riders quickscoping on a
> rhythm fire on the same tick routinely, and the first resolution to arrive was
> then matched against whichever prediction sat under that tick — so a shot
> resolved *exactly* as predicted was reported as a divergence, because it had
> been compared with somebody else's shot. M2's sweep never saw it: there, one
> peer fires at a time. The key is now `(lane, tick)`.
>
> **The horse's neck shields the centre of the chest, at every separation on the
> ladder.** Not a quirk of the greybox, and sharper than "the horse blocks body
> shots": a charging rider has its own horse's neck between it and the opponent,
> and the neck's top (2.135 m) sits above the centre of the chest (2.05 m) and
> below its upper edge. There is a vertical ordering, and all three parts of it
> decide how a round is won - a level shot at the chest's centre is the horse's
> to take, the upper chest (2.5 m) is a wound, and the head is a kill. This is docs/DESIGN.md's "horse body blocks shots and protects
> the rider" falling out of the geometry rather than being special-cased, and it
> decides how a round is won. It is pinned by a unit test, and it is why the
> round check aims at the chest on the first pass — exercising the block and the
> degrade, and leaving both riders alive to ride the turnaround — and at the head
> afterwards.
>
> **The turnaround is a change of coordinates, and it has to cost nothing.**
> Riders swap sides, so a turn mirrors the rider's distance onto the far side's
> rail — a large change to the numbers. It is made at the one instant where it
> moves nothing: the horse has been hauled to a stop and walked onto the tilt
> plane itself, so the lateral is zero and mirroring puts the rider back exactly
> where it stood. Asserted at 1e-6 m rather than within a tolerance, because the
> continuity is by construction and not by a rate being fast enough.
>
> **A transition announced for *now* is a transition two peers disagree about.**
> Every phase change is scheduled a little ahead for exactly this reason, and the
> round start was the one exception - scheduled for the current tick, because
> that is when the host decided it. For the two or three ticks the message took,
> a client was still in the previous phase, and a round start is the transition
> where that shows: it puts the riders back on their own sides of the tilt, so
> the two peers briefly disagreed about which half of the arena each rider was
> on. One sample tick in 320. Benign to look at and not benign at all to shoot
> through, since a shot resolved in that window is resolved against a pose the
> shooter never saw.
>
> **Two riders can kill each other, and crediting both is a draw.** It happens
> at a closing pass where both have a round left, a tick apart. The guard
> against a second round-end looked at the phase *in force*, which is still
> CHARGE because the end is scheduled ahead - so both kills were credited and
> the score moved for both riders. docs/DESIGN.md's repeating 140 m pass exists
> precisely so that no draw is reachable, so the rule is now **the first kill
> decides the round**: the second rider still dies, and the scoreboard is not a
> function of how many bodies. Checking the newest *scheduled* entry rather than
> the one in force is the whole fix.
>
> It is not a rare case: both drip runs of the round check produced one, and both
> came back two kills and one win, 1:0. A simultaneous exchange is what a closing
> pass with a round left on each side produces.
>
> **One flake worth recording rather than smoothing over.** The below-ENet proxy
> run of the shot check clamped 2 rewinds at 80 ms round trip once in five runs,
> where the window should not engage until past 500 ms. It passed three
> consecutive standalone runs with none, and the failure came inside a full suite
> run on a busy machine - which fits the cause: through the proxy, loss and
> retransmission are real, so a stalled reliable packet can leave a client's view
> time more than 250 ms behind the host. The headline assertion held in the
> failing run too (no unexplained divergences; the one disagreement was
> attributed to the clamp that caused it). The assertion is deliberately left
> strict rather than given an allowance of clamped rewinds: M2's four
> relaxations were wrong about where the design stopped working three times out
> of four, and a budget here would hide a real clamp.

> **Still not claimed:** the feel of any of it. Nobody has ridden a round on a
> stick or a mouse yet, so the turnaround's three seconds, the 200 ms phase lead
> and the default supply rule are all unplayed numbers. Deck-class hardware
> remains untried, as it has since M2.

### Two riders on one horse (M5)

Two players sharing one mount splits what M1 built as a single node. `Rider`
fused the horse, the rider and the rifle and carried all seven replicated rails
scalars; from M5 the horse is a **`Mount`** and a `Rider` is a **seat** on it.

```
Mount (lane) ..................... host authority, the rails scalars
├── RollbackSynchronizer
│     state: Mount.{distance, lateral, speed, lateral_velocity, lean, side, heading}
│            Primary.{aim_yaw, aim_pitch, scope_time}
│            Second.{aim_yaw, aim_pitch, scope_time}
│     input: Primary/Input.{...}   <- the primary's peer fills this in
│            Second/Input.{...}    <- the second's peer fills this in
├── TickInterpolator ............. the mount's position and rotation
├── Rider "Primary" (seat 0) ..... aim, scope, condition, Rifle, Input
└── Rider "Second"  (seat 1) ..... aim, scope, condition, Shield, spyglass, Input
```

**One synchronizer carries both players' input, and netfox is built for it.**
`PropertyConfig.get_owned_properties()` filters per *node* — a property is the
local peer's if `property_entry.node.get_multiplayer_authority()` says so — and
`_submit_input` decodes an arriving packet against
`get_properties_owned_by(sender)`. So each peer transmits only the input node it
owns, to the mount's authority, and the host decodes each client's packet
against that client's own property set. This was read out of netfox rather than
assumed, because M1 found four faults in exactly this layer and every one of
them left the game looking like it worked.

**Who drives is a function of the tick, not an authority.** The primary drives,
and on its death the second inherits — which looks like it wants
`set_multiplayer_authority` moved mid-round. It must not be: netfox caches
authority in `process_settings()`, so an authority that changes mid-round is a
transition two peers apply at different ticks. Instead **both seats always
submit a full input set and the mount reads whichever seat is driving**, where
`driver_seat_at(tick)` is a pure function of the death ticks. A seat that is not
driving has its throttle, weave and lean ignored. Nothing's authority ever
changes, and the answer is the same the second time a resimulation asks.

**The reseat is delayed on purpose, and the delay is a netcode number.** When the
primary dies the survivor clambers into the saddle, which moves its hitboxes —
and a client learns of the death half a round trip after it happened, so a pose
that changed *on* the death tick would be a pose the shooter and the host
disagree about for exactly as long as the message was in flight. So the reseat
happens `RoundTuning.reseat_ms` (500 ms) after the death tick, comfortably more
than the round trip the design supports, and it is derived from the death tick
rather than scheduled — which makes it answerable for past ticks too, the moment
a peer knows the death at all.

**The corpse is out of the saddle before the survivor is in it (v0.18.2).** Until
v0.18.2 the dead primary stayed slumped where it sat and the survivor reseated
into the same space. Now every dead rider, in 1v1 and 2v2 and in either chair,
slumps, topples off a side and lies face down in the lists until the round ends
(`RiderFall`). It is clear of the saddle by 80% of `reseat_ms`, so the timing
follows if the netcode number is retuned. The side is rolled from the death
tick and the seat, so every peer and the killcam see the same fall, and it
flips if the rolled side would land the body on the tilt or the outer rail. A
dead rider has no hitboxes, so all of this is drawing: nothing in `sim/`
changed. The reseated survivor sits up into the primary's body, because the
hunched one has its legs tucked for the front seat. The killcam's ghosts carry
death ticks now and read the replay's clock, so a replay shows the fall too.

**Your own plate is not in your own scope (v0.18.3).** A plate screening its
primary's head is held high, 0.9 m in front of the raised sight, and until
v0.18.3 it sat on the second's body layer, so it filled the primary's glass
whenever the second covered it. A bot second does that by default inside
`BotDifficulty.screen_from_m()`, so it was most of the killing range. The plate
now has its horse's layer (`MountView.plate_layer`), and a scoped camera leaves
it out with its own torso and banner. It never stopped its own team's rounds,
because the rewind skips the shooter's lane, so this hides nothing that matters
to the shot. The second's body stays drawn for the primary it protects.

**The primary's raised sight is a function of the formation, not of who is
alive.** The sight clears the second's head whenever a second is *claimed* for
the round, and it does not drop when that second dies. Keying it to aliveness
instead would move the shot's origin by nearly a metre at a tick a client learns
about late — and the host bounds a shooter's account of its own origin, so that
would arrive as a refused claim rather than as a wrong answer. The lane-and-seat
mapping is broadcast reliably and changes only between rounds, so both peers
always agree about it.

**A target is `(lane, seat)`, and the ray order is total.** `LagCompensation`
considered riders in ascending lane order because a distance tie goes to whatever
was tested first. With four bodies on two mounts the order is: for each mount in
ascending lane order, the horse, then the shield, then each seat in ascending
seat order — and the world last, as before. Keying the pose table by
`lane * 2 + seat` makes an ordinary sort produce exactly that.

**The shield is destroyed as a tick, like every other consequence in this
game.** `shield_broken_tick` rather than a boolean, so "was the plate there at
tick N" has one answer however many times a resimulation asks it — the same
reason wounds are ticks and not counts.

### Two players on one machine (M6)

Splitscreen is the first thing in this project that breaks a **one-to-one**
assumption running through every layer since M1: that a peer is a player. The
sim keyed a seat to a peer id, the fire RPC derived the shooter from the
*sender*, readiness was declared by a machine, and the client layer built one
camera, one scope and one HUD. None of that is wrong for 1v1 or for M5's four
processes; all of it has to learn to count.

**Decided in M6**, these being the questions the milestone was built to:

| Question | Decision |
|---|---|
| Split orientation | **Side by side.** Each half keeps the full screen height, so a 500 m silhouette keeps every pixel of its height in the scope |
| How many local players | **Two**, and the second is optional at every stage: one player sees exactly the game M5 shipped |
| Device assignment | **Press to claim.** No fixed pairing; the device that presses the join key takes the chair, be it keyboard + mouse or any pad |
| Where bindings live | **`project.godot`, unchanged.** A device is a *filter* over the existing action map, not a second set of actions |
| Which chairs a pair may take | **Any two free ones.** One team for the online 2v2 the milestone asks for, or opposing lanes for a couch duel |
| Seat ownership | **`(peer, slot)`, not `peer`.** A `SeatTable` holds it, and it is the one place the "one peer, two chairs" rule is written |
| Who fires | **The shot names its seat.** The host validates that the sender owns that seat rather than deriving it from the sender |
| Who is ready | **Per seat.** A machine with two players waiting is two chairs not ready, and the round forms when both have pressed |
| Hiding a rider's own torso | **Per camera, by cull mask.** Visibility is a property of a mesh and splitscreen has two cameras looking at it |
| The killcam | **One replay, two windows.** Both players watch the same kill from the killer's eye, one rig per half; either may skip it |
| The score and the herald | **Per half.** Each player reads their own chamber, condition and glass; the pennants are the same on both |

**Side by side is a decision about the scope, and it is arithmetic.** Godot's
`Camera3D.fov` is vertical and `keep_height` is the default, so a viewport's
*height* is what maps degrees to pixels. Two halves of 640×800 leave the
vertical field of view at 75° over the full 800 px, and a rider at 500 m is
exactly as tall on screen as in single player. Stacking them instead gives
1280×400 and halves that: the silhouette the whole art direction is built to
keep readable loses half its pixels, in the one game mode where a second player
is sitting next to you making the shot harder. The cost is horizontal view —
about 62° instead of 96° — which takes some of the tilt barrier out of frame
and is the right thing to spend, because the barrier is judged by its distance
rather than read at range.

**A device is a filter over the action map, and that is what keeps the
bindings honest.** The naive splitscreen input is a second set of actions —
`ride_left_p2` and so on — which doubles every binding and gives two players
subtly different controls the first time one is edited. Instead `InputDevice`
reads `InputMap.action_get_events()` and keeps only the events belonging to one
device: key and mouse events for the keyboard-and-mouse player, and the
`InputEventJoypadButton`/`InputEventJoypadMotion` events of **one pad id** for a
pad player. It then polls those through `Input.is_physical_key_pressed`,
`Input.is_joy_button_pressed` and `Input.get_joy_axis`, with the action's own
deadzone. So the bindings in `project.godot` remain the single place a control
is defined, and an action that gains an event gains it for both players at once.

**`Input.is_action_just_pressed` cannot be used at all**, and this is the part
that bites. It is global, so either player's trigger reports as both players'
trigger. Every edge in the client layer — the trigger, the seat keys, ready,
skip — therefore goes through a device, which tracks its own previous frame.
The one genuinely shared input is the mouse, which exists once: it belongs to
whichever player claimed it, and `InputEventMouseMotion` is routed by the same
filter.

**Hiding a rider's own torso becomes a cull mask, because visibility is not a
per-camera property.** M4 stopped a rider drawing its own torso and banner once
the camera was standing inside them. With one camera that is `visible = false`;
with two it would blank a body the *other* player can legitimately see — and in
a 2v2 the other player may be the second sitting 0.7 m in front of it. So each
seat's own parts are put on their own render layer (`2 + target_id`), every
camera draws every layer by default, and a view clears exactly the bit of the
rider it is following while that rider is scoped. One mesh, two cameras, two
answers.

**Nothing about the wire changes shape.** A splitscreen pair is one peer holding
two seats, so it sends two input sets through the one `RollbackSynchronizer` its
mount already has — the same path M5's two separate processes used, because
netfox filters owned properties per *node* and both input nodes have the same
authority. The host decodes one packet carrying both. That is why the done-when
is a pair *joining*: a pair hosting proves the views, and only a pair on the far
end of a link proves the ownership.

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

> **Planned at v0.22.2:** phase 2 is M23, and `SteamTransport` serves **Open Field only**. The
> matchmade modes ride on dedicated servers over ENet instead, because they run on Azure,
> where a server has a public address and needs no relay. GodotSteam comes prebuilt, fetched and
> checksummed rather than built here. See [Online play](#online-play-m23-m28).

### Host migration

Chosen, but scheduled late (M9) — it's the most complex networking item here. What matters now is that it stays *possible*: `MatchState` must be a **fully serializable snapshot** of the authoritative sim (round number, pass index, scores, per-rider position/ammo/wounds/shield, RNG seed) from the very first commit. Migration then becomes "serialize, elect, transfer, re-handshake" rather than an archaeology project.

> **M9 result: the four verbs were the easy part. Two kinds of identity were
> not.**
>
> The bet above paid off — `MatchState` needed no archaeology, and the whole
> handover is in `scripts/net/host_migration.gd` plus one method on `MatchSim`.
> But a dead host cannot be asked for anything, which decides the shape of all
> four verbs:
>
> 1. **Serialize** — the host broadcasts a whole `MatchState` to every peer,
>    **reliably**, twice a second *and* the instant anything decisive changes: a
>    wound, a kill, a round, a chambered round, a round spent. The cadence alone
>    was not enough and the check proved it twice — a host killed between
>    heartbeats handed its successor a rifle with the spent round still in it.
>    Reliably because a snapshot is a little over 2 KB, which is above ENet's
>    1392-byte MTU: an unreliable packet that has to be fragmented is dropped
>    *whole* when any one fragment is lost, so at 5% loss a tenth of the
>    heartbeats would have gone missing in bursts, for no saving.
> 2. **Elect** — the host also publishes an ordered succession roster with each
>    peer's address and the port it would listen on. **A client is connected to
>    the host and to nobody else**, so when the host goes it cannot ask who else
>    survived: every peer walks the same published order from the top, and a
>    candidate that does not answer within three seconds is given up on. Three
>    peers that cannot see each other reach the same answer with no negotiation.
> 3. **Transfer** — the elected peer listens, restores the newest snapshot, and
>    re-seats the arena from it.
> 4. **Re-handshake** — the rest dial it and are given back *their own* chairs.
>
> **Two things do not survive a migration, and both are identity rather than
> state.**
>
> - **A peer id names a session, not a person.** Godot 4.7 draws them at random
>   (the M0 spike finding) and a reconnect draws fresh ones, so every id in the
>   seat table names nobody the moment the host changes. Chairs are therefore
>   also keyed by a **token** a machine mints for itself and presents again on
>   the way back in. A chair whose owner is dialling in is *held* — empty, so a
>   short-handed round rides without it, and still named, so its owner gets it
>   back rather than the arena being dealt out again. The slot is held with it,
>   because a splitscreen pair is one token in two chairs and only the slot tells
>   them apart.
> - **A tick names a moment in an epoch that has ended.** `NetworkTime.start()`
>   sets netfox's counter back to zero, and every condition in this game is
>   remembered as the tick it landed on. Restored as it stands, a snapshot's
>   wounds all land a thousand ticks in the future — which reads as a pair of
>   unhurt riders with whole plates. So the successor **rebases** the whole
>   account by one offset (`MatchState.rebase`), which preserves what every one
>   of those ticks is actually asked: how long ago, and in what order.
>
> **The pass is re-ridden from its line, under a new `PHASE_REFORM`.** That was a
> design choice rather than a necessity — and it pays for itself twice. A
> migrated host inherits an **empty** `HitboxHistory` for every mount but the one
> it was riding, because the old host's samples died with it; `PHASE_REFORM` is
> not an armed phase and is deliberately longer than the 250 ms rewind window, so
> by the time anybody can pull a trigger there is a past to resolve it against.
> It is also the window the survivors dial in through. A ride-out or a turnaround
> cannot be re-ridden — neither starts anywhere in particular — so a migration
> during one re-forms on the *next* pass's line.
>
> **The freeze needed no pause flag anywhere in `sim/`.** Stopping netfox's clock
> stops every rider, phase and timer in the simulation, because all of them are
> functions of the tick. `NetClock.suspend()` is the whole of it.
>
> **Three things this does not do.** It does not survive the elected peer dying
> *during* a handover (the order is walked once). It does not work behind NAT,
> since the roster carries the addresses the host observed — a transport
> concern, and `SteamTransport` (M10) answers that question with a lobby member
> id instead. And a peer's token is taken at its word, so a peer on the same LAN
> could claim a chair that is not its own; that is what a real identity buys, and
> it arrives with M10 as well.
>
> **A side left empty forfeits, after two seconds.** The short-handed rule - a
> 2v2 a rider short rides 2v1 - is right, but a side with *nobody* on it is not
> short-handed, and `_round_decided_at` skips an empty lane rather than deciding
> against it, so a 1v1 whose opponent quit would have ridden on for ever with
> nothing to decide it. The delay matters as much as the rule: a departure is a
> moment and an abandonment is a state. Chairs are legitimately empty while their
> owners dial back in, and a rule that fired on the disconnect itself also handed
> somebody the match when everybody closed their windows at the end of a session,
> which M4's check reported as the match ending twice.
>
> **ENet's defaults had to be tightened.** A peer is given between 5 and 30
> seconds of silence before ENet reports it gone, which is sensible for a link
> that might come back and useless for a host that has been killed: the match
> simply stood still. Now ~2 s, which survives the worst link this project tests
> at (250 ms round trip, 5% loss) and notices a dead host while the players are
> still looking at the same pass.

### Pausing a match (v0.13.1)

Escape opens a menu over the pass. Whether that menu *stops* the pass is
`NetClock.is_solo()` — peers rather than `is_server`, because a practice host
nobody joined is as offline as a session with no socket, and a practice host
somebody did join is not. Offline the tree is paused; online the menu only
covers, and the panel says which it is, because a player who believes the game
is paused and is in fact still rideable is the one failure this screen can cause.

> **This is the third time this project has had to freeze a match, and the first
> two answers were both wrong here.**
>
> M9's handover freeze is `NetClock.suspend()`: stop netfox's clock and every
> rider, phase and timer in the simulation stands still, because all of them are
> functions of the tick. That is still the right answer for a handover and it is
> still what the section above describes. It is not a pause, because it also
> closes the transport — and `NetworkTime.start()` sets the tick counter back to
> **zero** on the way in again, which would date every wound in the match a
> thousand ticks in the future. The other obvious answer, a pause flag in
> `sim/`, is the one this project has refused since M3: every condition is
> remembered as the tick it landed on, so a flag would have to be consulted by
> everything that reads a tick, for ever.
>
> So a pause is `get_tree().paused`, which stops netfox emitting ticks without
> touching the session. **The danger is not the stopping. It is the starting.**
> netfox notices a pause (`NOTIFICATION_UNPAUSED`) and recovers by reading its
> tick back off `NetworkTimeSynchronizer`, whose clock is
> `Time.get_unix_time_from_system()` plus an offset — wall clock, which does not
> stop for anything. Left alone, a three second pause snaps the counter forward
> 180 ticks *without running them*, and `RoundFlow` being a timeline of
> scheduled ticks, the phase jumps most of a pass ahead while the riders stand
> on the start line. That is M9's tick-rebase problem arriving from the other
> direction, and it is silent until something desyncs.
>
> **`NetClock.thaw()` therefore sets both clocks back to the frozen tick and
> stands netfox's own recovery down**, which is exactly what
> `NetworkTime.start()` does on the way in. The tree is unpaused first, because
> that is when netfox latches the notification; overruling it afterwards is what
> makes this deterministic rather than a race with the length of one frame.
>
> **The input gate is a separate job, and it cannot be done with the event
> queue.** Per-player input is *polled* — `InputDevice` reads
> `Input.is_physical_key_pressed` and friends directly, which is the whole
> reason that class exists (M6) — so `set_input_as_handled()` reaches nothing
> that matters: not riding, not the trigger, not readiness, not the seat keys,
> not the killcam skip. `InputDevice.suspended` gates `raw_strength` (not
> `strength`: `vector()` reads the raw value, so a gate one level up leaves the
> aim stick live), `just_pressed` and `_just_joy_pressed`. The poll keeps
> recording what the hands are really doing, so a key held right through the
> pause is held-and-already-known when the gate lifts and no edge fires on
> resume.
>
> **`tools/pause_check.sh` is the only check in `tools/` that makes a claim
> about an addon's internals**, and it is deliberately sharp about it: with the
> realignment removed it reports "the tick counter moved 181 after the thaw
> while 0 tick(s) ran". It is the thing to run first after a netfox bump.

### Rendering & Deck budget

- **Mobile renderer**, chosen deliberately: the stylized flat-shaded art needs no SDFGI, volumetrics, SSAO or SSR, and Mobile has lower bandwidth cost plus cheaper MSAA — which matters doubly for 2-viewport splitscreen. Decide this in M0; migrating renderers after shaders are written is expensive.
- Baked lightmaps + one `DirectionalLight3D` with shadows.
- MSAA 2× (silhouette clarity at range is the whole art direction).
- Rider/horse LODs must **preserve silhouette** — no aggressive decimation that collapses the 500m read.
- Targets: **1v1 at 60 fps, 1280×800 on Deck**; 2P splitscreen 60 fps with resolution scaling.
- **The camo shader is the first thing this project draws with anything but a flat colour (M8), and its cost should be stated rather than assumed.** Triplanar is **three texture fetches per fragment** on a painted surface, where `MountView.flat` had none at all — it is an `albedo_color` and nothing else. It buys needing no UVs on the greybox and no re-authoring at M11; what it costs is those fetches on the hide, the neck, the barrel and the scope, which are a small part of the screen at any range this game is played at. Against that: one material instance is shared by every mesh wearing a camo, so a 2v2 is four materials and not twelve, there are no extra draw calls, no transparency, no screen-space passes, and the mask is a 256² single-channel tiling noise. Nothing here changes the draw count or the pass structure the Mobile renderer was chosen for.
- **Measured on a Deck at v0.18.1 (below); unmeasured there until then.** `--profile=SECONDS` is in the shipped build (M6) and prints a frame and GPU budget; from M11 it also prints draw calls, primitives and video memory, and `tools/perf_check.sh` runs every configuration twice - once with the models and once with `--greybox`, which draws the primitives the game had before the art pass. That makes the art's cost a measured difference rather than a remembered number. What it does not do is make this desktop a Deck, which is why `tools/deck_check.sh` (v0.18.1) runs the same flags on one.

**Decided at M11, and the numbers are this desktop's:**

- **Baked lightmaps are off the plan.** This section called for them since M0, and they cannot be had: `docs/DESIGN.md` also locks "one arena, data-driven", so the geometry is generated from `ArenaLayout` at run time ([ArenaBuilder]) and a lightmap bake needs an authored scene with a UV2 unwrap. The two decisions are incompatible and the data-driven one is the load-bearing one - it is what lets the lane length, the tilt height and the pass ladder be numbers. So the arena keeps one `DirectionalLight3D` with real-time shadows and a sky-ambient `Environment`, which is what it has had since M1.
- **Two shadow splits over 180 m, down from four over 320 m.** Each parallel split is another pass over every caster, and on a 700 m lane with four riders, two horses and a dressed arena that is the most expensive thing in the frame after the two viewports. What a shadow is doing here is grounding a horse on the turf, which happens within a few metres of the camera; at 300 m it is a smudge in the fog. The arena's dressing casts none at all.
- **Everything repeated is a `MultiMesh`, cut into 100 m chunks with a visibility range.** The outer rails are solid for the whole 700 m (`StaticWorld`), so dressing them honestly means a fence that runs the whole way - seven hundred draw calls a side as nodes, one as a `MultiMesh`. A single `MultiMesh` is culled whole, so chunking it is what stops the far end of the arena being drawn at all; the fade lands inside the distance fog, so nothing pops. The barrier's own stone is one `MultiMesh` ordered from the crossing outwards, and the length of the lists is `visible_instance_count`.
- **The figures are far cheaper than the primitives they replaced; the dressing is what costs, and it costs draw calls.** Godot's `CapsuleMesh` at its defaults - 64 segments by 8 rings - is **3,456 triangles**, and a greybox mount is four of them before any boxes. Quaternius's horse is **690** triangles and the knight **956**, so a whole dressed mount with two riders, two rifles and a plate comes to about **10,400**. **Corrected at M12: that figure was a bug, not a budget.** `RiderView._process` re-showed each rider's greybox capsule every frame after `_ready` had hidden it, so 6,912 of those triangles were a primitive being drawn *inside* the knight - two thirds of the total, invisible, in the arm that was supposed to show what the art costs. The generated figures draw **2,678**. What the art pass adds is the arena: measured at 1280x800 on an RTX 3080, `--greybox` against the models is **0.43 ms to 0.60 ms at one viewport and 0.56 ms to 0.78 ms at two**, with draw calls going from **105 to 139** and from **136 to 219** - each viewport draws the dressing for itself, which is the one number a second viewport genuinely doubles. A frame that never reaches a millisecond cannot tell anyone whether this fits in 16.67 ms on a Deck, which is precisely why the Deck number is the one that matters.

**Built at M17 (v0.17.0), measured on this desktop (RTX 3080, 1280x800):** the far plane is 16 km; the land is about 63,000 triangles in 42 meshes, faceted, casting no shadows; the mountains are 130 triangles each, fog-free under their own haze; the sky's radiance is unread and kept at 32²; and everything placed on the land is a `MultiMesh` batched by kind and by slice of bearing. Against `--greybox` the world costs 0.05 ms of GPU at one view and 0.14 ms at two, which says nothing about a Deck. What it adds that a Deck will feel is **draw calls (66 to 177 at one view, 113 to 335 at two) and triangles (25k to 145k at one view; 568k from the menu's high camera, which sees the whole world)**. Those are the numbers the Deck arm has to answer, and the Low preset already halves the land's trees.

**Built at M18 (v0.18.0), measured on this desktop (RTX 3080, 1280x800):** `perf_check` rides every arm in a clear noon now, so a number is one world's from run to run, and adds two storm-at-night arms - the rain round every view, the torches and their shadow pool, the lightning. A storm at night costs **0.47 ms of GPU at one view against 0.37 for a clear noon (0.15 for `--greybox`), and 0.72 against 0.54 at two (0.23)**; draw calls 183 and 350 against 190 and 337. Every arm sits at this monitor's vsync. None of that says anything about a Deck, and the Deck number is still owed.

**Measured on a Steam Deck at v0.18.1 - the debt M4, M6 and M11 ran up, paid.** An LCD Deck (Jupiter) on SteamOS 3.9.5 (RADV 26.2, gamescope 3.16), in Game Mode, the build launched by Steam from the library as a player launches it, at the panel's 1280x800. `tools/deck_check.sh` rode 20 arms three times each, interleaved, all in the heaviest world (Forest on Hills, seed 1818; the menu rides its own roll). Medians, in ms. GPU is the whole frame's: every view and the window's own pass.

| Arm | GPU | Frame, unpaced | p99 | Draw calls | Triangles |
|---|---|---|---|---|---|
| 1v1, clear noon | 1.91 | 4.24 | 6.3 | 178 | 221k |
| 1v1, `--greybox` | 1.86 | 4.02 | 6.7 | 69 | 25k |
| Splitscreen | 2.30 | 4.64 | 6.9 | 327 | 397k |
| Splitscreen, `--greybox` | 2.15 | 4.20 | 6.2 | 113 | 58k |
| Menu (the attract joust) | 3.99 | 6.09 | 10.0 | 363 | 339k |
| Menu, `--greybox` | 3.05 | 4.30 | 7.6 | 91 | 37k |
| Splitscreen, clear night | 2.74 | 5.22 | 8.0 | 331 | 399k |
| Splitscreen, storm at night | 2.95 | 5.94 | 9.6 | 339 | 409k |

- **Both targets are met, with room to spare.** The dearest frame in the game is the menu's, at 4.0 ms of GPU - a quarter of 16.67. The dearest match is a storm at night in splitscreen, at 3.0. Unpaced, the slowest arm averages 6.1 ms and its 99th percentile is 10.0. Under the Deck's own 60 fps cap, as shipped, 1v1, splitscreen and the menu dropped no frame (none over 25 ms), and none of the 60 runs had a frame over 50 ms.
- **The unpaced frame is the CPU's, not the GPU's.** The GPU is 45-75% busy at 800-1000 MHz of its 1600; the main thread holds the frame. So the unpaced frame time follows the CPU clock the Deck picks (2.0-3.3 GHz here), and its spread across passes is wider than most differences between arms. GPU time is the stable number and the one to compare.
- **What the art costs a Deck:** 0.05 ms of GPU at one view, 0.15 at two, and 0.94 in the menu, whose camera sees the whole world. Draw calls go from 69 to 178, 113 to 327 and 91 to 363. Against the frame rather than the GPU, the one-view difference is inside the spread.
- **The presets.** Low saves 0.59 ms of GPU at one view and 0.67 at two. **Medium saves nothing on a Deck** (1.89 against 1.91, and 2.30 against 2.30): there, one orthogonal shadow costs what two splits do. Splitscreen render scale 0.85 saves 0.23 ms and 0.7 saves 0.39.
- **M18's costs, settled.** Night adds 0.44 ms of GPU to splitscreen and a storm 0.65. Torch shadows off takes back 0.12 and Weather effects Reduced 0.02. The torch pool and the per-view particles are real costs, and small ones.
- **Power**, from the Deck's own sensors (`tools/deck/telemetry.sh`). At the shipped 60 fps the APU draws 4.0 W in 1v1, 4.4 W in splitscreen and 4.8 W in the menu: an estimated 5.0, 4.8 and 4.6 hours on a 40 Wh battery, allowing 4 W for the screen and the rest. That is the rated capacity, because this Deck's fuel gauge reports nothing. Unpaced it draws 6-11 W. Nothing passed 69 °C.
- **Loading.** The arena is up with its world 1.1-1.2 s after launch. A world computes in 322 ms off the frame (worst 372, inside `world_check`'s 400) but **takes 77 ms to put up (worst 86), twice the 40 ms the desktop budget allows**. That is a stall of about five frames, behind the black veil, so a player sees a fade and not a hitch. Worth watching if the veil ever lifts sooner.

**Proposed Deck defaults - recommendations only, nothing built.** None of the fallbacks is needed. High, render scale 1.0 in splitscreen, Menu background Live, Torch shadows on and Weather effects Full all hold 60 fps with the GPU at a quarter of its budget, so a Deck should get the same defaults as anything else. Two things the numbers do suggest: Medium should either come to mean something on the Mobile renderer or go; and if battery life matters more than headroom, a 40 fps cap is the lever to measure next, since the APU's draw climbs from 4-5 W at 60 fps to 6-11 W unpaced.

**Three faults stood between the instrument and an honest number, all fixed at v0.18.1.** (1) From M14 every `--profile` match was measured with vsync on: the arena's own `SettingsApply.apply` undid the profiler's vsync-off. M18's "every arm sits at this monitor's vsync" was this. The hold now survives it. (2) Game Mode paces every game to the screen. Its frame limit lives in gamescope's WSI layer, which offers no vsync-off present mode while tearing is off and paces even mailbox, so the headroom arms run without that layer (`DISABLE_GAMESCOPE_WSI=1`) and the shipped arms with it. (3) The warmup began at boot, before M17's first world was up; it now begins when the veil lifts.

**When to run it again:** at milestones that change what is drawn - viewports, art, the world, sky and weather, lights, the menus' backdrop. `RECORD=1` appends to `docs/perf/deck.tsv`, and the next run prints each arm's difference from these rows.

**Planned at v0.16.3 for M17-M18, unmeasured until built:**

- **Torch shadows come from a small pool.** Only the torches nearest the cameras (at most four at once, across both views) are real shadowed `OmniLight3D`s. The rest are emissive and flicker unshadowed. Omni shadows render into the positional shadow atlas, which the arena has never paid for, so the Torch shadows setting and the Low preset drop the pool's shadows and `perf_check` gains a night arm.
- **The ground is cut into tiles because of the light limit.** The Mobile renderer lights a mesh with at most eight omni lights, and today's ground is one 740 m box. Torch-lit ground has to be tiles small enough that no tile sees more than eight torches.
- **The far plane rises past 1200 m for the mountains.** Depth precision is not the worry, since Godot 4 uses reverse Z. The cost is what the far plane lets in, so the mountains are few, low-poly, cast no shadows and carry their own haze rather than the gameplay fog.
- **The sky shader keeps its radiance work off the frame:** the radiance updates when the conditions change, and the clouds drift in the background pass only.
- **Weather particles are per view,** so splitscreen pays twice. Reduced halves them and Off draws none.

### Progression

```
ProgressionStore (interface)
├── LocalProgressionStore   [now]    user:// save file
└── ServerProgressionStore  [M26]    validated, matchmade-only stats for ranked
                                     (the C# service's record - see Online play)
```

Tracked: kills, deaths, headshots, no-scopes, shields broken, horse hits, and rounds won / matches won / matches played each split **1v1 / 2v2 / combined**. Combined is **derived, never stored** — three numbers where two would do is three numbers that can disagree.

`CamoDefinition` is a Godot `Resource`: pattern texture ref, 2–4 palette colours, target slot (horse / rifle), unlock criterion. Until M16, per your direction, **everything was unlocked from the start**, behind a single `unlock_rules.all_unlocked` flag — so flipping unlocks on was a one-line change, not a redesign. **M16 flipped it** (settled at Start M16), and each criterion now names the column it counts in (`unlock_bucket`): all six shipped camos count against **people**, at the thresholds M8 wrote; **practice** is there for camos added later. Unlocks are judged on the local save; ranked's server-validated record (`ServerProgressionStore`) is still the later seam, and a peer's published paint is never checked against anything, because a camo is never a hitbox.

**Decided at Start M16 (built at v0.16.0):**

- **The save is version 2, and profiles are addressed by a minted id.** Up to eight; ids are never reused, so a seat remembering "p3" can never come to mean somebody else after a deletion. The session still addresses the store by local slot, and the store maps each slot to the profile that seat rides as - so `StatsTracker` and the arena did not change. A version 1 save is migrated on the first boot, written straight back, and kept beside the new one as `progression.json.v1`.
- **Grandfathered, not confiscated.** Everything was unlocked until M16, so a player may be wearing a camo they have not earned under the new rules. It stays on (`Profile.kept`) until they take it off; taking it off locks it like the rest. A hand-edited save wearing something neither owned nor kept is put back on the starters.
- **Titles are criteria in code and words in `lines.json`** (`TitleBook`), on the same three numbers as a camo - column, counter, threshold - and the same functions, so a camo and a title cannot disagree about what "earned" means. Picked, never automatic; "Prestige Squire" owned by everybody.
- **What a match earned is told from a copy of the record taken as it started.** Asking "what has this profile earned" loads every camo definition, which M8 learned is exactly what must stay off the match-startup path; so the tracker copies the sheet (eighteen integers) at the start, and the comparison runs once the match is over.
- **Titles cross the wire as text beside the names**, cleaned and capped like a name; the name cap grew from 24 to 30 so an honorific fits. Command-line names (`--name`) wear no title.

The camo shader reads a mask channel baked into the models marking paintable surfaces, so one material serves every camo on both horse and rifle at zero extra GPU cost.

**Decided at M8:**

- **Two buckets, because M7 made practice a match you can lose.** A kill off a champion bot goes through the whole shot path and is a real kill; counting it beside a kill off a person makes a lifetime record mean nothing, and throwing it away leaves anybody with nobody to play an empty armory for ever. So every counter exists twice — **people** for a match where every chair held a person, **practice** for anything with a bot in it, the range dummies included — and the armory shows both columns. The bucket is latched per match and sticky, so a match cannot be half of each.
- **Only an id crosses the wire.** The definitions are baked into the build, so a loadout is two `StringName`s: the host collects one per peer as it seats it and republishes the table on the same cadence as the seat mapping and the rules. Nothing cosmetic enters `sim/` and the rewind has never heard of it, so a loadout arriving late, early or never cannot change who got shot. Every id is resolved against the library at **both** ends, so an id a build does not have is a cosmetic non-event rather than a null material.
- **A chair wears the starter paint until its owner's declaration lands**, which is about three seconds: the host seats a joining peer the moment ENet reports the connection, but that peer only declares in `MatchSim.begin`, after netfox's clock sync. The window closes before anybody rides, because a match waits to be readied.
- **Triplanar in object space, not UV and not world space.** The greybox primitives have a UV layout that stretches a pattern along the capsule caps and breaks it at every box seam; triplanar needs none, so M11 can swap the meshes without re-authoring anything. World space would fix the pattern to the arena and let a galloping horse slide through its own paint. The mask value is **quantised** into a palette band rather than interpolated — camo is flat shapes of colour, and blending them gives tie-dye.
- **The banner, the body and the plate never take paint.** A rider at 500 m is about 20 px tall and the banner is what makes a team readable at that range; the body is how you tell whose rider that is, and the plate has to be findable at 400 m because baiting it out is the tactic it exists for. A camo is a silhouette-breaking device by definition, so it goes on the hide, the neck, the barrel and the scope and nowhere else. Palettes are also held to 0.35 of luminance spread, checked by a unit test over every shipped camo.
- **The pair share one horse, so the primary's horse camo wins.** Two riders can have chosen two and the animal can only wear one; the primary is the chair that carries the rifle at the start of a round, the one the killcam frames, and the only one that exists in a 1v1. The rifle is painted per chair instead, which makes a handoff repaint it for free.
- **One profile per local slot.** M6 made two people on one sofa genuinely separate, and their paint is the one thing that is purely theirs.
- **Cosmetics stay off the match-startup path, and this had to be learned the hard way.** The views asked what the starter camo was in `_ready` — inside `MatchSim._spawn_mounts`, before the session connects — and answering it loaded all eight camo definitions. That shifted the handshake by enough to change the tick each peer recorded the lanes filling on, which shifted its rider's input phase, which moved both riders: M2's shot check went from landing 13–15 hits in 17 to landing 11, with hit registration itself never in doubt. So the starter ids are **constants** (`CamoLibrary.STARTERS`), `by_id` reads one file rather than eight, the views paint flat greybox until a table is published, and the loadout exchange is **coalesced and deferred half a second** (`PAINT_SETTLE_TICKS`) instead of riding along with every republication of the seat mapping. A unit test pins that naming a starter reads nothing off disk. The general rule this is an instance of: a cosmetic lookup on a timing-sensitive path is not a cosmetic change.
- **A save is written through a temporary file, parsed back, and the previous one kept as a backup.** The obvious implementation truncates the live file and then writes, so a crash in between leaves a zero-byte record — the one place this game can lose something a player cannot get back. A file that will not parse is moved aside rather than deleted or reused.

---

### Art, audio and the herald (M11)

**Decided at M11:**

- **The art is fitted to the hit volumes, not the other way round.** `hitboxes.gd` has said since M1 that the model and its constants "move together or the game lies", and an art pass is exactly where that goes wrong: a model is scaled by eye, it looks right, and from then on there is a horse's head you can see and shoot through. So the rider's pose is **solved** rather than authored - the upper arm is turned until it points at the far end of its own arm capsule, the forearm continues down it, the knee and the boot are aimed inside the horse's body capsule, and the whole figure is then slid until its skull sits on `HEAD_CENTRE`. Move a constant in `hitboxes.gd` and the drawn rider follows it. `tools/pageant_report.gd` skins every vertex on the CPU into that pose and measures it, because skinning happens on the GPU and there is no read-back.
- **Aimed at points, never turned by angles.** The horse and the knight are two different artists' armatures: the knight's feet are inverse-kinematics targets parented to the root rather than to the shins, and its forearms, thighs and feet share no axis convention. "Rotate the thigh 70 degrees about X" is a guess per limb. A target point needs no such knowledge, and `Skeleton3D.set_bone_global_pose` does the frame conversion against the rig that actually exists - the textbook alternative, conjugating the rotation into the parent bone's basis, worked on the arms and quietly did nothing recognisable to the legs.
- **The horse's head is tucked down its own neck capsule, every frame.** Quaternius's horse stands with its head up at 2.14 m; the neck capsule runs from the withers *down and forward*, which is a horse at the charge. Left alone the drawn head stood **26 cm** clear of anything solid, at the height a rifle is levelled through. Tucked, the worst excursion anywhere above the body capsule is 7 cm. It is also what a galloping horse does.
- **The legs are drawn and are not solid, and that is stated rather than hidden.** The hit model has one capsule for the body and one for the neck, both starting half a metre off the ground. A horse without legs is not a horse, so the legs are drawn; a round that passes through one carries on into the turf and resolves as the world either way. The measured figure is in the report and the check prints it every run.
- **The rifle and the plate are built from numbers, not downloaded.** They are the two objects the shot path reads: the muzzle is where a tracer starts, the sight is where the camera stands, and the plate's extent *is* `SHIELD_HALF`. A model would have to be trimmed back to those numbers anyway.
- **The scope is a tube around the camera, open at both ends.** The scoped camera stands at `sight_offset`, which is the rifle mount's own origin. The first build put a capped scope 20 cm in front of it and the scoped view became a black disc with a bright rim - the player looking at the back of their own scope. Co-axial and uncapped, the camera stands inside it and back-face culling makes it vanish; from outside it is a scope. The barrel then has to come off that axis, which is what a telescopic sight is.
- **The rifle is dropped from its own camera as the scope comes up.** A box barrel read as a thin line; a modelled rifle has a fore-end, a mount and a breech, and at 14 degrees of field of view 40 cm from the camera they fill the bottom third of the glass. `CameraRig.hide_own_parts_blend` already drew the torso and the banner in third person and dropped them when scoped, which is exactly the rule the rifle wanted.
- **Nothing is loaded on a machine with no window.** Putting the models into `mount.tscn` would load a skinned mesh, a skeleton and six animation tracks inside `MatchSim._spawn_mounts` - on the match-startup path, in every headless harness in `tests/net/`. M8 learned what that costs: a camo lookup there shifted the handshake enough to move both riders and took three hits out of seventeen off M2's shot check. A headless peer draws nothing, so it loads nothing, and `--greybox` makes that a configuration the build can be put into deliberately.
- **Every sound is generated from numbers by `tools/gen_audio.py`**, standard-library Python and nothing else - the same call M8 made for the camo patterns. There is no recording to licence, credit or remove; a sound is re-tunable by editing a parameter; and each is seeded by its own name, so regenerating reproduces the committed bytes, which the check verifies. A generated asset that cannot be regenerated is a binary blob with a story attached.
- **A shot is heard when it arrives, not when it is fired.** This game is played at 140 to 500 m, where sound takes 0.4 to 1.5 seconds to cross the lists. An enemy rifle is therefore a round that has already hit you followed, most of a second later, by the crack that says where it came from - which is what being shot at from a distance is, and it turns the enemy's fire into information rather than noise. Your own rifle is not delayed: your ear is at the muzzle. The two are different code paths because they are different events: `shot_fired` is local and immediate, `shot_resolved` is the host's answer on every peer.
- **Near and far are two recordings, not a filter.** Air does not just dull a report over 400 m; it removes the transient entirely and adds a tail the near one never had. The pair are generated separately and chosen by distance.
- **A bot's rifle is not your rifle, and the cue log is what found that.** `shot_fired` fires on the shooter's own machine - and a bot's machine is the host, so on a practice run the host is "the shooter" for a knight 300 m away. Its rifle went off at the player's own muzzle and then again, correctly, 877 ms later. The fix is a lane test; the lesson is that an audio bug is invisible until you write the cues down.
- **The mix is five pan buckets, because Godot pans a voice by its bus.** Continuous panning needs a bus per simultaneous voice. Five fixed positions are inaudible as quantisation on sounds a tenth of a second long - the same call the camo shader makes when it bands a mask into a palette instead of interpolating it. In a corridor game it barely matters anyway: two riders close down parallel lanes four metres apart, so at any range worth shooting at the enemy is within four degrees of dead ahead. The stereo field speaks at the crossing, and the check has a run that goes there.
- **Carry is a distance, not a volume.** A rifle carries twelve times the reference distance and a hoof carries 1.2. That table is the entire mix: it is why a shot is plainly audible across a 500 m pass and why the horse under you drowns out nothing.
- **The arena is not all one material (v0.13.3).** Every solid in it answered `ZONE_WORLD`, so `SoundBank.impact_for` had one answer for all of them and the lists thudded like turf. The lists are stone and the outer rails are wood - `ArenaDressing` says so in as many words, and it is drawn that way - so `hit_wood` went on the rails, a generated `hit_stone` went on the tilt, and `StaticWorld` stopped throwing away the box id it had already built. The surface rides out on the resolved shot *only for a world hit*, beside `zone` rather than folded into it: a new zone would have reached the ear for free, and would also have walked into every `match zone` in the damage and scoring paths, where a case nobody added is a world hit quietly reading as something else. **This was worse than silence, because silence gets reported.** A tilt that thuds like turf is a thing nobody writes a bug for.
- **The horse snorts off replicated state, like its own feet (v0.13.3).** Three things ask for one: a round forming, the horse picking up into a gallop, and a slow cadence counted in `NetworkTime.tick` while it stands between rounds. None of them is a frame timer, for the reason the hoofbeats are not - a cue the pageant harness cannot reproduce is a cue it cannot check. **Two of the three are 500 ms apart**, because `round_start_ms` is 500: the snort at the line and the snort at the charge would land on top of each other on every first pass, and the sound is 0.34 s long. Rather than drop a trigger, one horse cannot snort twice inside 1.5 s - so the line gets one snort, and every pass after a turnaround gets its own.
- **The menus make a sound, and one helper decides what it is (v0.13.3).** The lobby, the armory and the pause menu were built at three different milestones and wire their controls three different ways; `UiSound` is what stops that becoming three different clicks. Flat on the herald bus, which is where the hit marker already goes and which `play_flat` has named "the menus" since M11 while nothing played one. **A move is silent while the mouse is down**: clicking a button gives it focus and then presses it, so without that the mouse makes two sounds where a pad makes one. The sliders are left out entirely - `value_changed` fires about seventy-seven times in one drag.
- **Boot owns a mixer, because the title screen never had one (v0.13.3).** The only `AudioMixer` in the game was the arena's, built and destroyed with the match, so the two screens that exist before a match had nothing to play through. `_build_buses` finds buses by name and no-ops if they are there, which is what lets the arena build its own over the top. **And the mixer runs through a pause**: an offline pause really freezes the tree, and a voice under a frozen node does not play, so the one menu that exists over a running match was the one menu that could not be heard. Its delayed cues still wait for the match - a rifle report crossing 400 m of lists is the world talking, and the delay it counts down is distance rather than wall-clock time.
- **Hoofbeats are counted off the ground, not the clock.** Integrating speed times frame delta gives a cadence that depends on the frame rate, so the same pass sounds different on a 60 Hz machine and a 160 Hz one and a harness cannot reproduce its own result. A beat every stride-over-four metres of `Mount.distance` is the same beat everywhere, and it cannot skate.
- **The herald decides announcements; the HUD shows them.** Until M11 every line was a `Hud.say` beside whatever signal had fired, which works until two land on the same tick - and then a round chambering wipes out "A KILL". Announcements now carry a weight and the loud ones hold the line for 1.6 seconds. One herald per player, because a splitscreen pair can be on two different teams and "ROUND TO YOU" is a fact about a chair.
- **One horn, however many people are watching.** Two heralds calling the same round on one machine would blow the same note twice a frame apart, which is a flam rather than a fanfare. Slot 0's horn sounds; both players read their own line.
- **The meta layer gets exactly one place to speak, and this is it.** A kill is named for *how it was taken*: a shot from the hip is a NO-SCOPE, a shot inside the 180-280 ms snap window is a QUICKSCOPE, and anything else is named for its zone. Then the range, because that is the sincere half of the same sentence. FIRST BLOOD is once a match and a DOUBLE has to be inside one round - a plain tick window called the opening kill of round 2 a double on the closing kill of round 1.

### Generated art (M12-M13)

**Decided at M12, before any of it was built:**

- **The art is generated from numbers in this repository, and that is the art direction rather than a licence tidy-up.** `kit_art.gd` already made the argument for the rifle and the plate: "a model somebody else chose the proportions of would have to be measured and trimmed back to these numbers anyway, so they are built from them." Everything a player looks at is answerable to `hitboxes.gd`, so everything a player looks at is built from it. What M11 proved is that the fit discipline works; what it also showed is that most of the work in an art pass is trimming someone else's proportions back to constants this repo already holds.
- **Faceted low-poly, flat colour, and it is the shipped look.** Hard edges, one flat colour per surface, no authored textures anywhere. This is not a blockout waiting for real art - it is chosen because the whole read is a silhouette at 500 m, and a silhouette is the one thing faceted geometry gets right for free. It also costs less than what it replaces: a dressed mount is budgeted **under 7,000 triangles** against about 10,400 today - of which, M12 found, 6,912 were a greybox capsule drawn inside the art. Achieved: **2,678**.
- **Baked and committed, not assembled at load.** `tools/gen_art.gd` runs through `tools/godot.sh` and writes `.tres` into `resources/art/generated/figures/`. **Text, not the `.res` this decision originally said** - and the reason is the check rather than taste. Godot's *binary* writer mints a random five-character `scene_unique_id` for every resource in a file, so the same `ArrayMesh` saved twice gives two files of identical length differing in five bytes; that id cannot be pinned from script, being rejected outright on an `ArrayMesh` and silently swallowed on a material as a Godot 3.x `SpatialMaterial` remap. The text writer has no internal-resource table for a single resource and mints nothing. Measured on 4.7.2. Text also costs about 89 KB for the whole figure set and is readable in a diff, which for a generated asset is strictly better than a reproducible binary. Baking buys an editor preview while scenes are authored and a load that costs nothing, and the generator stays the readable source. The deal is the one `tools/gen_audio.py`'s sounds already have: the check regenerates every model and diffs the bytes, because a generated asset that cannot be regenerated is a binary blob with a story attached.
- **No skeletons. The gait is a function of speed.** M11 already posed the knight by hand with its `AnimationPlayer` removed, and already overrode the horse's head bone every frame after the animation ran - two thirds of the way to this already. Rigid parts hinged at named joints finish the trip: a gait phase advances off `Mount.distance` rather than the clock, four legs ride a canter offset, and the body bobs with speed. A baked clip is honest at exactly one speed - M11's was `HORSE_STRIDE_SPEED = 7.2` and the game rides from 8 to 18 m/s. Faceted geometry also hides a hinge, which skinned geometry is what you need to avoid showing one.
- **The paint rule is a surface split, not a UV layout.** `camo.gdshader` samples triplanar in object space and says in as many words that the meshes can be replaced without re-authoring anything, so the generated models need **no UVs at all**. What they need is the split paint already selects on: surface 0 takes a camo, surface 1 never does - hide against mane, hooves and eyes; armour against the visor. Object-space sampling does mean the camo scales are tied to the mesh. **This predicted a re-tune and was wrong, with the sign the other way round** (settled at M12): `pattern_scale` is tiles per unit of object space and the greybox was authored in metres, so M8 tuned those numbers against metres - it was *M11* that was off, carrying a 6.905-unit object space that multiplied the pattern by 3.24 with nobody re-tuning anything. Authoring at 1:1 returns the pattern to the scale it was chosen at, and no camo definition changed.
- **The volumes still decide the shape, and the instrument still measures it.** `tools/pageant_report.gd` keeps its four thresholds - 10 cm excursion, 8 cm skull drift, 2 cm muzzle, 0.5 cm plate - and needs almost no change to read skeleton-free art, because it already falls back to walking node transforms when there is no skin. The 2.135 m top of the neck capsule and the 8.4 cm worst excursion M11 fought down from 25.7 cm are both inherited, not re-litigated.
- **`--greybox` survives, because it is what makes any of the numbers mean anything.** The primitives stay in the scenes and the A/B in `tools/perf_check.sh` keeps working. "Generated art is cheaper than downloaded art" is a claim about a difference, and a difference needs two runs of the same build on the same machine in the same minute.
- **Two milestones, because a horse is the hard one.** M12 takes the combatants and M13 the ground. A rifle is a straight line with a tube over it; a faceted horse that reads as a horse and not a sawhorse is the real risk, and splitting it keeps the thing most likely to need several iterations away from the thing that is mostly placement numbers already written.

**Decided at M13, building the ground:**

- **The ground is answerable to the placement numbers, the way a figure is answerable to the hit volumes.** A prop stops nothing, so `tools/pageant_report.gd`'s thresholds have nothing to say about a tree. What a prop *can* get wrong is its size: the dressing lays fence panels end to end a metre apart, stacks tower courses every 1.6 m and flies a pennant off a 2.2 m post, and every one of those numbers was written against a downloaded model of a particular size. So `DressingSpec.EXTENTS` declares the box each prop must fit in, the generator measures what it built against it, and a prop that outgrows its placement cannot be committed. Over the box is a fence that overlaps itself for 700 m; under it - and this is the half nobody would have noticed - is a gap between every panel.
- **And the scale factors are gone, which is the same proof M12 printed.** M11's dressing scaled somebody else's export into place: `0.9 / 1.45` for a fence panel, `tilt_height / 1.31` for the lists, `1.6` for a tower course, `2.6` for a tree. Every one was arithmetic about a file this repository did not write. The props are authored in the arena's own metres, the check asserts that every instance transform in every chunk has an identity basis, and the only two scales left in `ArenaDressing` are the ones that mean something: the layout's own `tilt_height` and `tilt_thickness` on a unit lists panel, so moving the tilt height still moves the stone, and the seeded 0.8-1.3 jitter that keeps a wood from looking stamped.
- **"Lane colour is the only saturated thing on screen" is a measurement, because it is a claim about every table at once.** It cannot be kept true by a comment next to one palette: the next prop, or the next sky tweak, is written somewhere else by somebody who never read it. `tests/client/dressing_palette_test.gd` reads all three tables - the prop palette, `ArenaBuilder.COLOURS`, and the sky and fog - and holds the ground under **0.35** of HSV saturation and the sky under 0.45, while requiring both lane colours to clear **0.60**. It also asserts the *gap*, because two tables that each pass their own number could still sit a hundredth apart. Saturation and not brightness: the turf and the stone are allowed to be light or dark, and what finds a 20 px rider at 400 m is hue. Two exemptions, both stated: lane colour, which is the thing that is supposed to be saturated, and the practice dummies, which are targets in a training mode rather than scenery.
- **Pavilions are the one thing M13 adds rather than replaces, and they are placed to stay out of the way.** A rider's whole world is the corridor between the rails with the opponent dead ahead, so a new object belongs beside that corridor and behind the line a pass starts on. Four tents, outside the rail and inside the tower ring. The seeded wood then had to be kept out of them by rejection - the scenery is scattered anywhere between the rail and the edge of the drawn ground, which is exactly where the tents now stand, so without it a large tree grows through a tent roof in the same place on every peer for ever. Rejecting a placement is still a function of the same seed, so every peer rejects the same ones and the arena stays identical everywhere.
- **A pennant is painted the colour of the lane it marks.** The rails are the outer edges of the two lanes, so a pennant can say whose side of the lists it is on - the one piece of information the scenery carries. It does not compete with the silhouette the art direction exists to protect: the dressing fades out at 340 m, well inside the fog, so at the ranges a pass is fought at the only saturated colour on screen is a rider's own banner.
- **The banner is two crossed panels now, because the plate it replaced was one.** This document makes the banner the thing a rider is spotted by at 500 m unscoped, and the greybox plate is thin across X - read broadside from beside the horse and as a bright line from in front of it, which is where an opponent always is. A second panel across the first costs twelve triangles and presents cloth from every bearing. It hangs from exactly the foot M11 fitted by screenshot, because `--greybox` still A/Bs against that plate and moving the banner would make the comparison one of two different arenas.
- **The armory preview instances the real horse and the real rifle.** It had been rebuilding four primitives from `mount.tscn`'s and `seat.tscn`'s numbers, because standing up those scenes would put a `Mount` - rails, a `Rifle`, netfox synchronizers - in a menu with no session. `MountArt` and `KitArt` need no simulation at all: they are art. That also fixes what the preview is for, since M12 made the camo scales tiles per unit of the figure's own object space and the preview was showing them on a capsule's. The primitives stay as the `--greybox` fallback.
- **Two bugs that only a picture could have found, and both had passed every check.** A horse with no camo published yet drew **white**: `MountArt.paint(null)` meant "the model's own colouring", which an imported mesh has and a generated one does not, and two ordinary paths pass null - the second or so between a mount spawning and the loadout table arriving, and `Loadout.BARE`, which is a player choosing "no paint" in the armory. And an arrow slit or a doorway standing proud of a wall was **wound against the cull** and simply was not drawn: every other shape the generator builds is closed, so whichever faces the engine keeps the silhouette is the same and only the shading tells, while a single flat quad has no such cover. The fix is the one the banner always had - emit the quad twice, wound opposite ways. Neither bug was visible to the fit report, which measures where geometry is, or to the forge report, which reads back which surface a camo lands on. `tools/ground_shots.sh` exists because of them.

### The wider world, weather and time (M17-M18)

**Why.** The lists sat on a 64 m x 740 m strip of turf (`StaticWorld`'s ground box, 20 m past each rail) in fog that filled the background with flat grey. The menu's HIGH and still cameras sit outside that edge and look straight at it. The fix is a world around the arena, not a bigger arena: the lane, the tilt and the pass ladder do not change.

**Decided at planning (v0.16.3, 2026-11-14), before any of it was built.** Asked as 26 questions over seven rounds.

**The world (M17):**

- **No edge is ever on screen.** From every rider pose, the scope, the attract cameras (trackside, chase, HIGH, still) and the lobby spectator camera, everything below the horizon is ground, hill or mountain. This is measured (the M17 row), not hoped for.
- **Four landscapes and three terrains, rolled per match.**
  - **Valley:** alpine, with peaks on every side.
  - **Countryside:** farmland and hedgerows, with mountains on one or two sides.
  - **Moor:** open, sparse and rocky.
  - **Forest:** a treeline walls the field, with peaks over it.
  - **Terrains:** **Hills** (a flat field, then rolling hills), **Bowl** (the field in a shallow amphitheatre) and **Plain** (flat to the fog). The lane is dead flat in all of them.
- **Landmarks suit the landscape.** The kinds are a castle on a hill, a village and farms, forest belts, and windmills and watchtowers. Each landscape rolls a subset by its own weights (village and windmills in the countryside, watchtowers on the moor). A castle can stand anywhere.
- **The mountains are Forge meshes**, faceted like everything else. They are grand and hazy: about 1-2 km tall, several km out, blued by haze. They are committed as `.tres`, regenerated byte for byte by `forge_check`, and placed by seed. Their haze is their own and is tied to the sky colour, because the gameplay fog (density 0.0012) would erase anything past 2 km.
- **A generated shader sky** replaces `ProceduralSkyMaterial`. It has a gradient, sun and moon discs, stars, and soft drifting clouds that thicken into overcast.
- **The flat field is solid; hills and mountains are scenery.** `StaticWorld`'s ground box grows to the edge of the flat field, so a stray shot anywhere near kicks dust and plays `hit_ground`. **The field is one size in every terrain**, a number in `ArenaLayout`, so the simulation never reads a cosmetic roll. `ground_margin` stops sizing the wood, which gets a band of its own.
- **One roll per match.** Ride Again, a lobby rematch and every attract rematch roll a new world. A room's rematch has no scene change (`Room._conclude` → `restart_match`), so the world is rebuilt live, behind a fade.

**Time and weather (M18):**

- **Fixed for the match, and look and sound only.** No bullet, horse or hit reads the weather. **A rider reads at the 500 m opening pass in every combination**, and that is measured (the M18 row).
- **The low sun sits across the lane.** Dawn and dusk put the sun low to one side, so neither rider looks into it and long shadows fall across the lists.
- **Night is bright and moonlit.** It has silver-blue moonlight and stars, and banners and pennants glow in their lane colour. Torches along the lists are bright enough to throw **flickering shadows** (a pool, under Rendering & Deck budget). Torches are lit at dawn, dusk, night and in storms.
- **Snow is a winter scene.** Ground, trees, roofs and mountains go white, and the lane stays a trodden track.
- **The storm:**
  - flashes that light the field
  - bolts over the horizon
  - thunder delayed by distance (`SoundField` already delays sound by its speed)
  - now and then a strike on a tree or tower near the field, never on a rider

  The schedule is keyed to the match seed and `NetworkTime.tick`, so every peer and every killcam sees the same bolt.
- **The touches:**
  - drops or flakes on the scope glass, light enough never to block the reticle
  - wind sway on trees, pennants and banners, harder in a storm
  - wet ground and puddles in rain
  - ground impacts that splash in rain or puff powder in snow
- **The audio**, generated in `tools/gen_audio.py`:
  - rain and storm beds, with thunder claps and rolls
  - night: crickets, an owl and torch crackle
  - dawn and day birdsong
  - a snow hush: muffled wind and a quieter crowd

  New loops join `SoundBank.LOOPING` and `every()`.
- **The colour rule bends for the sky at dawn and dusk only.** Those skies may glow past the 0.45 sky ceiling. Ground and props stay under 0.35 in every preset, the winter palette included, and both lane colours keep their 0.60 floor. `dressing_palette_test` reads every preset.

**Choosing and showing:**

- **Random by default, and the host may pin any of the four.** There are four rows, Landscape, Terrain, Weather and Time, each with Random. They appear in the lobby room (online and Same Couch) and on Custom rules. A Duel always rolls.
- **The odds:**
  - weather: Clear 40, Rain 25, Snow 20, Storm 15
  - time: Noon 40, Dawn 20, Dusk 20, Night 20
  - landscapes and terrains: equal
  - any weather in any landscape
- **The Training Yard rides in Clear at Noon** (landscape and terrain still random), and Custom can pin anything.
- **Named short and plain:** Clear / Rain / Storm / Snow; Dawn / Noon / Dusk / Night; Valley / Countryside / Moor / Forest; Hills / Bowl / Plain. The names appear in:
  - the room's rules and its summary (`MatchRules.describe`)
  - the Discord mode line ("Practice 1v1 · Knight bots · Storm, night")
  - one small line on the pause menu and the results page

  There is no herald line.
- **Settings (the Tinkerer):**
  - **Weather effects:** Full / Reduced / Off, covering particles, scope drops and sway. The Low preset picks Reduced.
  - **Torch shadows:** on/off, and off on Low.
  - **Reduced flashing** is the existing *reduced flashing and shake* toggle, which from M18 also turns lightning into a soft glow. One switch covers every flash in the game, rather than two with the same name.

  There is no local "always clear" override: weather never hides a rider, so there is nothing to opt out of.

**The architecture:**

- **`scripts/world/` holds data and no rendering**, so the endless mode can build it without a match.
  - `WorldPick`: `seed`, `landscape`, `terrain`, `weather` and `hour`, with `to_dict` / `from_dict` in `MatchRules`' style (values checked, defaults for anything unknown).
  - `LandscapeParams`: a resource of numbers (palette, tree and forest density, hill amplitude, mountain coverage, landmark weights, the winter palette), with four presets in `resources/world/` and `blend(a, b, t)`.
- **`MatchRules` carries the picks, not the roll.**
  - Four keys default to `&"random"`, so `menu_check`'s `rules_are` comparison still compares what a page launched.
  - The host resolves them into a `WorldPick` when a match begins (`MatchSim` begin and `restart_match`).
  - It publishes the pick beside the rules on the same cadence (`_publish_assignment` → `_publish_rules`). A late joiner gets it for free, and a migration successor keeps its last copy, as it keeps the rules.
  - `MatchState.rng_seed`, serialised but unused, is the candidate home for the seed.
- **A client builds a default world and swaps when the pick lands.** `TournamentGrounds._ready` builds the arena before the session exists, so the swap works the way `_on_rules_published` raises the dummies today. Nobody rides before the pick arrives, because a match waits to be readied.
- **Rendering moves out of `ArenaBuilder._build_lighting`** into three parts under `scripts/arena/`:
  - **`Vista` (M17):**
    - terrain built at run time from seeded height functions per shape, in faceted tiles (culled, and small enough for the light limit)
    - Forge mountains and landmarks placed by seed
    - forest belts as chunked `MultiMesh`es
    - the road

    The old grey ground mesh is hidden and its collision kept, as the rails' already are. Its parts live outside the `Dressing` node, whose children `ground_report.gd` asserts.
  - **`Daylight` (M18, built at v0.18.0 over `Atmosphere`):** takes an hour and a weather, and gives the sun or moon (one `DirectionalLight3D`, always across the lane), colours, ambient, fog and sky uniforms.
  - **`Weather` (M18, built at v0.18.0):**
    - particles near each `PlayerView`'s camera, separated by cull layers as the bodies are
    - the lightning schedule
    - the wet and winter material switches
    - the torch light pool
- **`--greybox` counts the vista as art**, so the A/B in `perf_check` measures what the world costs. Headless runs build none of it, except the larger ballistic field.

**The endless-mode seam (built now, used later).** The endless road mode (jousts, shops and events along a road, ridden until you fall) belongs to a later session and is not designed yet. These four hooks are built in M17-M18 for it and tested, and **a match never calls them**:

- **A road past the lists**, out to both horizons and generated like everything else: the road that mode travels.
- **A continuous clock.** Time is an hour from 0 to 24, and Dawn, Noon, Dusk and Night are stops on it. `Daylight` evaluates any hour, so the day can roll on as the road goes by.
- **Smooth transitions.** The live world can blend weather and hour to a target over N seconds, for example a storm rolling in between stages.
- **Blendable landscapes.** A landscape is a `LandscapeParams` of numbers, so a road can drift from Countryside into Valley rather than cut.

What the seam does not promise is streaming, or a world that scrolls. A match's world is built around the lists, and how the endless mode chains places together is its own design.

**That mode is designed now (v0.20.1): [The Long Road](#the-long-road-m21-m22).** It chains places as a fresh spot beside the road for every joust, built behind a page, rather than a world that scrolls.

**Decided at Start M17 (built at v0.17.0):**

- **The field reaches 100 m past each rail and each end of the lane** (`ArenaLayout.ground_margin`, 20 m until now): 224 m by 900 m, solid, in every world. The towers, the pavilions and the near wood stand on it; the land eases up from its edge, more slowly the higher this world's hills are.
- **The road runs through the ends of the lists** - along the lane's axis to each horizon, beside the lists between them, 26 m outside the lane - **and only the endless mode builds it.** A match's world has no road (`WorldPlan.of(..., with_road = false)`); `tools/world_check.sh` asserts both halves.
- **A pine joins the trees.** The Valley and the Forest lean on it, the Countryside keeps the broadleaf trees, and the Moor is sparse and mostly stone.
- **The rules pages show Landscape and Terrain only until M18.** All four rows travel with the rules from M17; Weather and Time get their rows when picking them changes something. **From M18 (v0.18.0) all four show**, on Custom and in the room.
- **One hero landmark in view, two to four far off.** The hero stands 250-500 m beyond the field on a knoll, built larger than life (the castle 1.6x, anything else 1.9x), and its kind has its own weights per landscape (`LandscapeParams.hero_weights`) because a farm a mile off is scenery while the hero has to read from the saddle. The first pictures showed true-size watchtowers and villages as a few pixels in the haze. In the Forest the hero's knoll stands 28 m higher, to clear the treeline.
- **Hill height is rolled per match**: 15-80 m, times the landscape's own multiple (the Valley's is 1.25).
- **The Low preset thins the world**: half the land's trees, and the far landmarks' small buildings. The land, the mountains, the hero and the near wood stay.

**Decided while building it:**

- **A rim, not a bigger map.** A ray just under the horizon from three metres up meets flat ground seventeen kilometres off. So from 4.5 km out the land rises, inside the fog, until it stands 260 m high by 9 km. Every ray below the horizon meets it, and the mountains stand on it. That is what makes "no edge is ever on screen" true rather than likely.
- **The land is faceted patches with skirts.** The field is flat tiles (a column per lane side and the middle, 150 m long, for M18's torch limit). Then come rings of 15 m cells out to 600 m past the field, 60 m cells out to 3 km, and 400 m cells out to 12 km: about 63,000 triangles in 42 meshes. Rings of different cell size do not meet vertex for vertex, so every patch hangs a skirt from each edge, and a crack shows a skirt, never the sky.
- **Computed off the frame, adopted behind a veil.** `Vista.compute` is pure arithmetic (the plan and every vertex) and runs on a `WorkerThreadPool` task. `Vista.adopt` makes the nodes. `WorldSwap` fades out, computes, adopts and fades in, and it waits for a killcam to finish, because a match ends on a kill and the rematch's world is published while the final replay plays.
- **The first world is waited for, not guessed.** The plan had a client build a default world and swap when the pick lands. The pick arrives with the first rules a peer is sent, a frame or two after the session is up, so a default world would be computed only to be thrown away. The arena starts behind the veil instead, and builds the default only if three seconds pass with no pick.
- **The pick rides in the rules' own message** (`_rpc_rules(rules, world)`), so there is no new path: whenever a peer is told the rules, it is told the world. The host's roll is seeded once per session (`--world-seed` for the checks) and rolls again at every `restart_match`; a pinned row is honoured as soon as the host sets it (`WorldPick.satisfying`), so the room's arena shows what will be ridden.
- **The sky stops drowning in the fog.** Godot fogs the background sky in full by default (`fog_sky_affect` 1), which is why the old sky was flat grey whatever colour it was given. The generated sky draws its own horizon haze in the fog's colour, and the fog leaves it alone. Ambient light comes from a colour and nothing reflects the sky, so the radiance map is kept at its smallest. The clouds drift only in the background pass.
- **Mountains carry their own haze**, tied to the horizon colour, and their feet melt into it entirely, because they stand on a rim that is itself inside the fog.
- **The near wood moved from the tournament's dressing into the world.** It is the landscape's now, and `ArenaDressing` keeps only what is the same in every world: rails, lists, towers, pavilions and pennants.
- **The Forge's normals were inside out, from M12 to v0.16.3.** `Forge.tri` stored `(b - a).cross(c - a)`, which for a triangle Godot draws points away from whoever sees it. A box under a sun straight overhead drew its top black. Every check reads where vertices are, and they were right, so nothing caught it. A render of a Forge cube beside a `BoxMesh` did, because the new terrain was lit correctly and the props on it were not. Every model was regenerated; the bytes changed and the geometry did not.

**Decided at Start M18 (built at v0.18.0).** Ten questions in three rounds.

- **The fog thickens a little, and is capped.** Rain, storm and snow thicken the gameplay fog by up to a quarter, two fifths and a half at the heaviest fall, and never past 0.0018 (from M1's 0.0012). How much that costs the 500 m read is measured, not assumed (below).
- **How hard it falls is rolled per match:** light, steady or heavy (`WorldPick.intensity`, 0.35 / 0.65 / 1.0, equal odds). It is part of the roll rather than a rule row, and it is rolled after everything M17 rolled, so a seed still builds the world it built at M17.
- **Torches every 50 m down both rails**, halfway between the pennants and a metre outside the rail: 28 of them.
- **The four times are fixed stops on the clock.** No jitter: every Dusk is the same Dusk, so the sixteen combinations the check renders are the sixteen anyone rides.
- **Lightning every 20 to 40 seconds, at any time, the charge included.** About one a pass. Both riders see the same flash, so it favours nobody.
- **A struck tree burns, then smoulders.** It burns for 45 seconds, then smokes; the smoke is gone four minutes after the strike. A struck tower only smokes.
- **Snow lies on every top** - the lists, the rails, the towers, the pavilions, the roofs, the trees - and on no rider or horse. The lane stays a trodden track.
- **Three touches beyond the plan:** horses' breath steams in the snow and at dawn, hooves throw spray in the rain and powder in the snow, and embers drift off the torches. Not blowing leaves.
- **The Deck stays with its own session.** M18 adds the storm-at-night arms to `perf_check` and hands over the commands; the Deck run is somebody else's session, as before.

**Decided while building it:**

- **The clock is `Atmosphere` (`scripts/world/atmosphere.gd`), numbers and no rendering.** Its stops are pre-dawn (4:30), first light (5:18), dawn (6:30), noon, dusk (18:30), last light (19:42), twilight (20:30) and night (23:00), eased between. The one `DirectionalLight3D` is the sun by day and the moon by night, and it changes body only between last light and twilight and between pre-dawn and first light, while it is too dim to be seen moving. **The first build swapped it between twilight and dawn**, so the light swung across a sky that was already bright; `tests/sim/atmosphere_test.gd` walks the whole day in three-minute steps and caught it. Weather is laid over the clear sky: cloud, a duller and cooler light, the capped fog, wind, and what falls.
- **The weather is four numbers for the whole world** - snow, wet, wind and the lane-colour glow - as shader globals in `project.godot`. Every prop wears `shaders/scenery.gdshader` (snow on the faces that look up, darker when wet, sway by height above its foot), the banners and pennants `shaders/cloth.gdshader` (glow and flutter), and the land `shaders/land.gdshader`, which carries each facet's winter colour beside its own (computed by `Vista` on the worker, with rock on the steep faces and the lane trodden). So the endless mode can snow a land in, or rain one wet, without rebuilding anything.
- **Lightning is `Lightning` (`scripts/world/lightning.gd`): one strike in each 30-second slot, set off the slot's middle by up to five seconds.** So two strikes are 20 to 40 seconds apart by construction, and the strike nearest any tick is found by looking at three slots rather than replaying the storm. A third are sheet flashes in the cloud, about a fifth strike near the field, and the rest are bolts 1.8 to 5.2 km out. A near strike hits a tree of the near wood beside the lists or one of the four towers, never anything in the lane.
- **The 500 m read is measured against a clear noon in the same world, not against a number.** At 500 m the M1 fog already takes most of a banner's colour at a clear noon: its most saturated pixel through the scope is about 0.12 of saturation, and a first measure that looked for lane-coloured pixels found none by day. So the far rider is rendered with and without, its banner found by where it is rather than by its colour, and the weather has to leave at least **70% of the contrast it has at a clear noon** - the banner through the scope, the whole rider at the hip. The wind is stilled and the rain held for the two renders, and only the rider's own box on screen is counted, or the hip measure (eight pixels) wanders by a factor of four between runs.
- **Rain and snow are a box of particles per view, on a render layer only that view's camera draws** (bits 10 to 13; `CameraRig.weather_bit`). Scoped, the view's rain leaves its layer and drops land on the glass instead (`scope_overlay.gdshader`), kept off a clear disc round the aim point and off the reticle's lines.
- **Every torch is a light; four nearest any camera also throw shadows.** A torch reaches 12 m, which stops short of the lists: the barrier is one mesh the length of the lane, and the Mobile renderer lights a mesh with at most eight omni lights. The field's 150 m tiles each see at most eight.
- **Thunder is heard from where the bolt landed**, through `SoundField`, so a far roll arrives up to fifteen seconds after its flash. A killcam replays the flash and not the thunder.
- **The Low preset picks the weather's cheaper settings the way a preset picks**: choosing Low sets Weather effects to Reduced and Torch shadows off, and either can be turned back up.
- **Found by looking at the pictures, and by nothing else:** clouds that stayed white on a black night sky; puddles that read as sheets of white paper from the saddle; flames that burned out to white; and the views meant to show the torches did not frame one (the torches were there - fifty metres apart they are easy to miss).

### The field and the tourney (M19-M20)

**Why.** Ride Alone has had a locked TOURNEY tile since M14. A tourney is a ladder of opponents, and the game's opponents are three tier labels with no face: "Knight (bot)", the starter camo and a plain banner. So the tourney needs a field first, and once there is a field every mode that seats a bot wants it. M19 builds the field; M20 builds the tourney on it.

**Decided at planning (v0.18.5, 2026-11-15), before any of it was built.** Asked as 57 questions over fifteen rounds. Where an answer was typed rather than picked, it is quoted.

**The field (M19):**

- **Six tiers**: Page · Squire · Hedge Knight · Knight · Banneret · Champion. Squire, Knight and Champion keep their exact numbers. Page goes below Squire, and Hedge Knight and Banneret go between. A tier is still a set of human limits and never a hit roll, and still a strict progression down every column (M7).
- **Four riding styles:**
  - **Rusher:** sprints to deny your scope-in window and force close exchanges.
  - **Marksman:** brakes to steady the sway and takes the 400-500 m shots.
  - **Ambusher:** holds its rounds and punishes a back in the turnaround.
  - **Weaver:** heavy weave and lean, hard to pin down and slow to settle its own shot.

  **A style is how a bot rides and when it shoots, never how well it aims.** Accuracy is the tier's. In 2v2 the style belongs to the team: a Rusher team's second holds the plate up early, and a Marksman team's keeps the glass up.
- **128 built-in knights.** In the user's words, "a built in list of knights, that exist across all devices that this game is installed on."
  - The roster is generated from numbers in this repo, committed and regenerated byte for byte, like the art (M12). So it is the same on every install.
  - A knight's name, epithet, device, tier, style and camo are **fixed for ever**: they never rise or fall, and none retire.
  - There are 128 so that the biggest field, a 2v2 of 32 teams with 63 bot knights, still varies.
- **The names are full mashup**: "Ser N0sc0pe the Bold". The word tables are drafts in `lines.json` for review, like every other joke line. The pageant is still played straight; the name belongs to the knight, not to the herald's tone.
- **A heraldic device on every knight's banner**, in a muted tone of the lane colour: a darker or greyer red on red. The banner is what makes a team readable at 500 m (M8), and lane colour stays the only saturated thing on screen (the palette test, M12-M13), so a device can only take saturation away. People's banners stay plain.
- **Any camo, earned or not**, as a preview of what is out there to earn. The tourney's own camos (M20) go on Champions only.
- **Named knights everywhere a bot rides:**
  - Duel
  - the Training Yard's Sparring and Custom
  - the lobby room's and Same Couch's chairs, where FILL THE CHAIRS rolls styles at the rules' tier
  - the attract joust

  The dummy and the mobile bot stay what they are: targets, not knights.
- **Picking a bot:** choose a tier and a style (Random by default) and a matching knight is drawn from the roster, or use **CHOOSE KNIGHT** to pick one by name and settle a rivalry.
- **A record against each knight, per profile:** met, beaten, knocked out by, rode with. **THE ROLL**, a fourth Armory tab, lists all 128 on the showcase with that record.
- **Discord may name a knight** (the Discord row, amended): "Duel 1v1 vs Ser N0sc0pe". A knight is a character shipped with the game, not a person. A person's name is still never shown.

**The tourney (M20):**

- **Single elimination, 4 / 8 / 16 / 32 entrants** (16 by default), so two to five matches win it.
  - **Every match is best of 3**; a setup row makes the final best of 5.
  - A third-place match is a setup row, off by default.
- **"Starting from the bottom" is a ramp, with mixing.**
  - Early rounds lean to low tiers and late rounds to high ones. Each opponent is drawn from a blended spread, so a Knight can turn up in round 1 and a Squire can upset its way into a semi-final.
  - **A grade shifts the whole ramp:**
    - **Village Fair:** mostly Page to Hedge Knight.
    - **County Tourney:** Squire to Banneret.
    - **Royal Tourney:** Hedge Knight to Champion.
    - **King's Joust:** Knight to Champion.
- **The bots' own matches are rolled, not ridden.** They resolve instantly, on tier odds nudged by style matchups (Rusher beats Marksman beats Weaver beats Ambusher beats Rusher), to plausible scores. Upsets happen.
- **A loss puts you out.** The end pages show your placing and who won it.
- **2v2: you always ride primary.** Your partner is either a knight, picked from the field at the partner tier or rolled, or a second player on the couch riding as your second.
- **Couch entrants.**
  - In 1v1, two couch players may both enter, "drawn at random". They may meet in round 1, and that match is a splitscreen duel. Otherwise one rides full screen while the other watches.
  - In 2v2, "the 2nd player can either ride as the second or as a separate entry", with a knight as their partner.
- **One venue for the whole tourney.**
  - Landscape and Terrain are setup rows, Random by default and rolled once. The same seed builds the same ground every match.
  - The venue gets a generated name ("The Tourney at Ashvale").
- **A season per tourney.**
  - A winter tourney rolls Clear or Snow; any other rolls Clear, Rain or Storm.
  - The weather is rolled per match within the season, and stays fixed for the match.
- **The day goes by.** Time defaults to **Through the day**: the matches spread from dawn to night, and the final rides under the torches.
  - The day uses hours between the four measured stops (morning, early and late afternoon, evening), so the 500 m read (M18) is measured at those hours too.
  - Random and the four pinned times are the alternatives.
- **The weather changes behind the bracket page without a rebuild**: the same ground, with a new sky eased in.
- **The setup page** is one page with three tabs. RIDE is on each tab, and the last setup is remembered.
  - **The Field:** teams, entrants, grade, partner, final, third place.
  - **Conditions:** season, weather, time, landscape, terrain.
  - **Rules:** the ammo rule and rounds a pass (the Duel's standard by default), and the **tourney code**. Entering a friend's code rides the very same draw, names, venue and weather plan.
- **The draw is revealed** before the first match. The names slam into their slots, with your first opponent last and the code on screen. There is no redraw.
- **The herald calls the match**, with no card: "SEMI-FINAL — SER N0SC0PE". The round names are plain: Round of 32, Round of 16, Quarter-final, Semi-final, Final.
- **After a win, the Reckoning ([UI_FLOW.md](UI_FLOW.md) §4.8), then the bracket.**
  - The bracket is a mirrored tree on parchment with the menus' mashup, its two halves converging on the final. It shows your path in neon, every entrant's device and name, the scores, and the fallen struck through. A 32 opens on your quarter.
  - **The round animates in**, and any press skips it.
  - An upset gets a stamp, the airhorn and a sparkle.
  - **Any entrant can be scouted:** device, tier, style and results so far. Tier and style are shown, not hidden.
- **The end:**
  1. the final bracket
  2. your road: your placing, and every match with its opponent, score, conditions, and your kills, headshots and no-scopes
  3. a champion's ceremony: fanfare, the herald crowning you and a trophy, or a nod to the winner if it was not you
  4. the spoils
- **Saved after every match**, with one tourney in progress per profile.
  - The tile offers RESUME, or a new draw that abandons the old one after a confirm.
  - **Pausing a tourney match offers YIELD or WITHDRAW.** YIELD forfeits the match and puts you out. WITHDRAW goes back to the menus, and the match restarts at 0-0 on resume.
- **It counts in the practice column**, as anything with a bot in a chair does (M8). New with it:
  - a tourney record: entered, won and best placing, by size and grade
  - tourney titles
  - tourney camos, the first in the practice column
  - **a trophy shelf** in the Armory, with a cup for each size and grade won

  "Tourney Tryhard", which meant 10 match wins against people before tourneys existed, becomes a tourney title. Whoever holds it keeps it.

**The crowd (M20, reaching every mode):**

- **Heard and seen.** Generated cheers, gasps and groans on kills, near misses, broken plates and upsets, and faceted stands of generated spectators beside the pavilions. They must pass the palette, no-edge and Deck budget checks like everything else.
- **Where:** fullest in a tourney and loudest in its final. Also online (Open Field, and matchmaking when it comes), Same Couch, and the attract joust, ducked under the music.
- **Not in Duel or practice.** In the user's words, these "are inherently done without the crowd or fanfare as they are practice and a personal 1v1/2v2 fight". There are no stands, and today's ambient crowd loop goes silent there too. The herald stays.

**The multiplayer tourney** (designed here, built later with Casual and Ranked Joust). *Amended at v0.22.2: it is the GRAND TOURNEY (M27), in [Online play](#online-play-m23-m28). Ready-up replaces the ~60 s fill, it is casual only, and it is 8 entrants. One match at a time while everyone watches, rolled bot matches, and spectating after a knock-out all stand.*

- **One match at a time while everyone watches**, as at a real tourney. That is also how a one-match session already works, and the shape couch entrants give the single-player build. Bot-vs-bot matches are rolled, as in single player.
- **Knocked out:** spectate any match through to the ceremony, or leave. Either way you keep your placing and spoils.
- **Matchmade:** the lobby fills with people for about 60 s, or until it is full. Then bots fill the rest and the draw is made. Bots are shown as bots.
- **Casual and Ranked tourney queues, both**, built with Casual and Ranked Joust.

**How it is meant to be built.** This comes from a read of v0.18.4; the build sessions settle the rest.

- **Tiers.**
  - SQUIRE, KNIGHT and CHAMPION keep enum values 0-2. `int(tier)` seeds the aim wander and the trigger hash, so renumbering would move every `bot_check` number.
  - PAGE, HEDGE_KNIGHT and BANNERET come after them, ordered by an `ORDER` list.
  - Page is written by hand. Hedge Knight and Banneret are derived from their neighbours (geometric means for the ratio columns, averages for the skills), so retuning Knight moves both.
  - One `DUEL_KEYS` replaces the five hard-coded tier lists.
- **Styles.**
  - `BotStyle` is a layer applied over the tier. PLAIN is today's bot, so every harness reads the same.
  - A style may touch only the riding and "when" columns: `engage_range_m`, `steady_skill`, `cover_skill`, the weave and the throttle period. It also has flags of its own: hold for the turnaround, keep weaving scoped, and the second's screen and glass bias.
  - A test enumerates every other column and pins it to the tier's.
  - Like the rest of the bot, it is hashed from the tick and never rolled.
- **The roster.**
  - `tools/gen_roster.gd` writes `resources/knights/roster.json` from a fixed seed, the word tables and the camo ids. The knights are spread across the six tiers, with at least four in each tier and style.
  - It is loaded at boot. Asking whether an id is a knight is a shape check that reads nothing, because a lookup on the match-startup path moved the bullets once (M8).
- **The device** is one packed integer: field, charge, tone and placement. One shader include draws it for both the banner cloth and the menu icons, and it is set as material parameters when the rules land.
- **The wire.**
  - A chair's bot (`MatchRules.chair_bots`) is a tier key or a knight id, so only an id crosses the wire, as with a loadout.
  - The host turns tier + style into a knight before it publishes the seats, so a migration successor rides on with the same knights.
  - A bot chair's camo is the knight's, published on the deferred paint path.
- **The record** is `progression.json` version 3: a sparse map per profile from knight id to the counts. The version 2 file is kept beside it as `.v2`, as M16 did.
- **The tourney model** is `scripts/tourney/`: plain data with no nodes. It holds the config, the draw, the bracket, the rolls, the day plan, `rules_for(match)` and the code. Each purpose has its own seeded generator, so a tourney code reproduces everything. Plain data is what lets a multiplayer host publish it whole later.
- **The world.**
  - A pinned world in the rules (the tourney's seed, landscape and terrain, with the match's weather and hour) is used instead of a roll.
  - A separate sky seed keeps two storm matches from sharing one bolt timetable.
  - A `WorldSwap` branch eases the weather and walks the hour forward on the same ground instead of rebuilding it.
  - The in-between hours avoid the sun-to-moon swap at 19:42-20:30.
- **The director** is a dormant node at a fixed path in every arena, like Room, host-decided and published whole.
  - Between matches it records the result, rolls the rest of the round and saves. It then sets the next match's rules and seats and restarts the match in the same scene, behind the results and bracket pages.
  - A host-only plan of which local seat rides decides couch entrants. A benched player's view gives way to the rider's.
- **The crowd** is a rule (none / gallery / tourney / final), so every peer agrees and a migration keeps it.
  - The command line keeps the gallery, so existing cue-log checks hold.
  - The stands are their own node outside the dressing, so `ground_check`'s counts do not move. They go up behind the world's veil.

**Known risks, carried into the milestones:**

- Anything new on the match-startup path can shift netfox's timing (M8). The shot check runs A/B.
- Rebuilding a bot's driver when its knight changes resets its timing state.
- The Deck has to carry a crowd, a storm and a night in splitscreen, and its number is still owed.
- The in-between hours are unmeasured until M20 measures them. An hour that fails the read is dropped, not relit.
- An older build that opens a version 3 save drops what it does not know on its next write.
- **The multiplayer tourney's open problem:** a host who leaves between matches closes the room (M15), and a tourney is mostly between matches. That session must solve it.

**Settled at Start M19 (v0.19.0, 2026-11-15), and built.** Ten questions in four rounds.

- **The names** draw half from leet medieval names ("Lancel0t", "Gu1nevere") and half from gamer
  words ("N0sc0pe", "Lagspike"), about one in eight wrapped as "xX_Name_Xx". The honorific is Sir,
  Dame or Ser, as a player's can be. The word tables are in `lines.json` ("knights"), **drafts for
  review**.
- **The epithet hints at the style and the tier**: each style has its own words in three bands, low
  (Page, Squire), mid (Hedge Knight, Knight) and high (Banneret, Champion). A Page Rusher is "the
  Hasty", a Champion Rusher "the Relentless".
- **The devices** are a field division (eight), a charge (twelve, classic and gamer: cross, saltire,
  star, crescent, roundel, lozenge, chevron, annulet, crosshair, hitmarker, skull, crown), one of four
  tone pairs and one of four placements. No two knights share one.
- **An even spread**: 21 or 22 knights a tier. Knight, Banneret and Champion hold 64, enough for
  M20's biggest King's Joust with no repeats. The styles are dealt in turn, 32 each and at least five
  in every tier.
- **The page shoots on close passes only**: the three closest (280 m and in), slowly and loosely,
  never at the head.
- **Styles are strong**: readable from the saddle inside one pass.
- **THE ROLL hides a knight until it is met**, ridden with or against. An unmet knight is a grey
  shield, "???" and a shadow on the showcase. CHOOSE KNIGHT lists only knights already met.
- **The herald names the knight** on round 1's call ("SER N0SC0PE THE BOLD — KNIGHT, RUSHER"), and
  nothing on the HUD after that.
- **A Duel or Sparring pick shows a reveal card** with RIDE and no redraw. Backing out and asking
  for the same tier and style shows the same knight until one has been ridden against.
- **The draw favours knights not yet met** (three to one), and never gives the same knight twice
  running when another fits.
- **The roster is provisional until M20.** The names may change once after review, and M20's
  tourney camos go on Champions. From M20 on it never changes.
- **The attract joust** is two knights from Knight up, named in a caption.
- **In 2v2 each knight rides its own style.** A team's second plays its own knight's second habits,
  and FILL THE CHAIRS rolls each chair's style apart. This amends "the style belongs to the team".

**How it was built, where it differs from the plan above:**

- **The ambusher shoots at a back from the moment the horses cross**, riding out to the line as well
  as in the turnaround. Turnaround shots alone were 300-500 m and hit nothing. It keeps its last two
  rounds through the charge, and fires the rest at 80% of its tier's range. Waiting until 45% had a
  knight going for the head with every round and missing them all.
- **The weaver weaves wide, not quick.** A horse crosses the lane at 4 m/s at best, so a quicker
  weave never reached its edges and measured narrower than a plain knight's.
- **A style may also move the throttle's centre and swing** (`cruise_throttle`, `throttle_swing`).
  A rusher's sprint needs them; a plain bot's are M2's 0 and 0.6.
- **A tier key is still a plain bot.** `--bot=knight` on the command line rides today's bot with no
  name or style, so no harness number moved. A knight is `--bot=k042`, or a tier with
  `--style=random`; the menus always ask for knights (`MatchRules.bot_style`).
- **The ids are "k000" to "k127"**, shuffled across the tiers so an id says nothing about a knight.
- **Found, and left for later (fixed at v0.20.2): a plain bot fires into its own aim clamp.** A rider's aim stops 170
  degrees off its heading, so once the horses have crossed, a target more than about 25 m behind is
  past it, and a bot that still wants the shot fires where the clamp left the rifle. The ambusher
  waits for the arc (its whole style is backs); the plain tiers do not, because the fix moves
  bot_check's numbers (a squire fired ten such rounds in one measuring run). Worth fixing with a
  re-baselined bot_check.

**Settled at Start M20 (v0.20.0, 2026-11-15), and built.** Twelve questions in three rounds.

- **Lively odds.** A tier apart the favourite wins 70%, two apart 85%, three or more 95%. A style
  that beats the other's is worth 8 points (Rusher beats Marksman beats Weaver beats Ambusher beats
  Rusher). About one knight in six comes from a tier just outside the grade's band.
- **The roster is locked as it is.** The names stand; the 21 Champions took the tourney camos and
  every other knight kept exactly what it wore at M19. From v0.20.0 it never changes.
- **Venue names are full mashup**, like the knights: "The County Tourney at N0scope Green". The
  word tables are drafts in `lines.json` ("venues").
- **The code is twelve characters in three groups** from 31 that cannot be misread (no 0/O, no
  1/I/L): "8HZV-XAGY-5ZRH". Eleven carry the setup rows and a 24-bit seed in mixed radix; the
  twelfth is a check that catches any one character mistyped and any two neighbours swapped.
- **Eight tourney camos, a horse and a rifle for winning each grade** at any size: Homespun and
  Hearthwood (Village Fair), Heraldic and Pewter (County), Damask and Silvered (Royal), Gilt and
  Crowned (King's Joust). In the practice column, muted like every camo, and Champions wear them.
- **Sixteen cups: the grade is the metal, the size the shape.** Wood, pewter, silver, gold; a cup
  for a 4, two handles for an 8, a lid for a 16, a tall crowned cup for a 32.
- **The shelf is a fifth Armory tab, in 3D**: four rows by grade on a wooden shelf, the cups not
  yet won as dark outlines.
- **Titles:** Tourney Tryhard (10 entered; whoever held it under the old rule keeps it), Fair
  Favourite, County Champion, Royal Champion, King's Champion (win that grade), Participation
  Trophy (out in your first match), Giant Slayer (knock out a Champion), Bracket Buster (win a 32).
- **The ceremony is in the arena**: the camera orbits the champion's rider, the cup rises over the
  saddle, fanfare and airhorn, the herald crowns them. A nod to a knight who won it.
- **The spectators are animated and sided**: they sit, stand, bounce and throw their arms up, and
  each side of the lists wears its lane's colour, greyed, on its hats.
- **The crowd loves an underdog**: a cheer for any kill, a gasp at a near miss, a groan for a broken
  plate, and a roar and the airhorn when the lower tier wins. A person counts as a Hedge Knight.
- **The crowd is present in the mix**: clear reactions a beat after each event, under the herald and
  the shots; louder in a tourney, loudest in its final.

**Decided while building, as defaults:**

- **A bot team in a 2v2 is two knights of one tier**, so a team has one rank for the odds.
- **The day's hours**: 2 rounds ride dawn and night; 3 add 14:00; 4 ride dawn, noon, 16:30 and
  night; 5 ride dawn, 09:00, 14:00, 19:15 and night. The third-place match rides at the final's.
  The four new hours are held to the 500 m read by `tools/tourney_check.sh` (section 11).
- **"Out in the Round of 16"** rather than "top 16 of 16": a first-round exit is everyone.

**How it was built, where it differs from the plan above:**

- **The director lives in `scripts/arena/`** (`TourneyDirector`), not `scripts/tourney/`, which
  stays plain data. It is at the same fixed path in every arena and wakes only for a tourney.
- **The tourney record is on the `StatSheet`** (`StatSheet.tourney`, read by `TourneyRecord`), so
  a tourney title or camo is earned the way every other one is, from the sheet. `progression.json`
  is version 4; version 3 is kept as `.v3`. The tourney in progress is a separate draft,
  `progression.tourney.json`, keyed by the first profile it was drawn for.
- **A couch lineup moves the riders between the local seats**: a match seats its riders as local
  slots 0 and 1 in its own order (`MatchSim.seat_locals`), the store's seats, names and paint
  follow, and `SplitscreenManager.set_lineup` gives each window its player's device and hides a
  benched player's. The tourney addresses its people by profile id, never by seat, and puts the
  seats back when it leaves.
- **The stands are past the near wood**, level with the pavilions: the wood is seeded across the
  whole band beside the rails, so a stand inside it would have trees through it in some world, and
  keeping trees out would have moved every world's placements.
- **A round never forms under a tourney page** (`MatchSim.hold_start`): the director starts each
  match when RIDE or NEXT MATCH is pressed.
- **The tourney pages size their margins from the page, not the scroll.** `MenuPage._fit` sizes the
  reading column from the scroll area, whose minimum width includes those margins; in a 64 px
  headless window the two chased each other until the message queue ran out. Found by a headless
  tourney run, not by any check of the menus.

### The Long Road (M21-M22)

**Why.** Ride Alone's middle tile has been locked since M14, labelled THE LONG RIDE and "Story mode". M17-M18 built the endless seam for it: a road, a continuous clock, eased skies and blendable lands. No match has called any of it since. The brief (TODO.md) asks for "an endless (not really endless, just long), procedurally generated rougelike gamemode where the player goes on a journey down a road where they get challenged/challenge people on the journey", with:
- shops, upgrades and powerups, and events;
- checkpoints;
- tiers and styles stepping up "blended together, so its not just X amount of easy in a row";
- time and weather that "change/progress to give more variability and some continuity between the matches".

M21 builds the road. M22 builds the purse.

**Decided at planning (v0.20.1, 2026-11-15), before any of it was built.** Asked as 89 questions over 23 rounds, the last two prompted by comments on the written plan. Where an answer was typed rather than picked, it is quoted. The user changed course four times during the session, and the later word stands in each case:
1. **"A knight seeks to join"** was passed over, then put back: "I have changed my mind, add the "A knight seeks to join" that turns a 1v1 into a 2v2 run."
2. **Games of chance** were added mid-session: "simple, roadside/in-town gambling/games of chance type events for players to wager crowns. These should be themed to the half sincere medieval, half quickscoping modern."
3. **The tile's subtitle** came from a plan comment.
4. **A couch player may take the joining knight's seat**, also from a plan comment.

**The road (M21):**

- **The tile becomes THE LONG ROAD, "Ride till you die'd".** The subtitle is the user's own, misspelling included.
  - A new locked tile, **STORY** ("Story mode"), holds the place of TODO.md's other single-player idea: a goal and a princess, on a fixed path chosen on an FTL-style map.
  - The Long Road deliberately leaves that map to it.
- **Not endless: a destination, then a ride-on.**
  - The road runs to **the capital**, a generated royal city. There you ride a best of 5 against **the King's Champion** before a full stand. Winning it banks the trophy.
  - You may then **ride on** for score, but **past the capital there are no more checkpoints**. Your remaining lives are the whole of the rest of the run.
  - A run to the capital is about **2-3 hours, over several sittings**: about 30-40 jousts.
- **The road comes in stretches.**
  - There are **about seven stretches** to the capital, each of 6-8 stops. **A town** ends each one: the checkpoint, with a smith, a stable, an inn and a tavern.
  - **Before each town, its gate's boss.** This is the town's champion: a knight a tier above the stretch, best of 5, with one perk (M22) shown on the map.
  - **A stretch is joust-heavy:** about 4-5 jousts, one shop or inn, and one or two events, then the gate and the town.
- **One road, with forks.**
  - A fork comes every 2-3 stops. It usually splits two ways, and now and then is a crossroads of three.
  - You choose the next stop by its icon (joust, shop, inn, event, den).
  - There is no branching map: that belongs to Story.
- **You get challenged, and you challenge.**
  - **Blockers** stand in the road. You ride them, or Bribe your way past (M22).
  - **Offers** are optional, found at a fork: a tier harder, for a bigger purse and more renown.
- **The joust's length is set by its stakes:**

  | Joust | Format |
  |---|---|
  | Quick skirmish | Best of 1 |
  | Most jousts | Best of 3 |
  | Gate bosses, the King's Champion | Best of 5 |

- **Every death costs a life.**
  - 1v1: "Start 3, cap 9".
  - 2v2: start 5, cap 12. One pool for the team, and either rider's death costs one.
  - A life buys a body: **after a death, rider and horse come back fully fresh** next round.
- **Wounds carry over.**
  - A living rider's wounds (each −25% speed, +60% sway, +20% bolt time), and the horse's lameness (−20% speed a hit, to the −60% floor), stay from round to round and joust to joust. They go only when mended at an inn or with an item (M22), or when you die.
  - So "replenish health" means mending.
  - **Opponents' wounds carry too, but within their joust only.** A knight you wound stays wounded until they fall or the joust ends.
- **After a lost joust you choose:** a rematch against the same opponent, or ride past and give up the purse.
- **The pause menu** offers:
  - **YIELD:** lose the joust, spend a life, ride past.
  - **SAVE & QUIT:** back to the menus. On resume the joust restarts at 0-0.
- **Checkpoints are fall-backs, and fall-backs are limited.**
  - Out of lives, you go back to the last town exactly as you were when you reached it: lives, crowns, gear and rival. The road ahead is the same road, because it comes from the run's seed.
  - **A run starts with one fall-back.** More are bought in towns (a Pardon, M22) or granted by events. With none left, the run is over.
- **Autosaved after every stop**, one run per profile, so you can quit anywhere and resume at the stop you were on. Each town's snapshot is kept for the fall-back.
- **Four grades shift the whole ramp**, as the tourney's do:
  - Pilgrim's Way · Drover's Road · Knight's Road · King's Highway
  - A harder grade starts higher, reaches Champions sooner and pays better.
- **The ramp blends.** Each stop's tier is drawn from a spread that slides along the road (the tourney's model), with the odd one from just outside it.
  - On the default grade, Pages and Squires come first.
  - **Champions first appear around stretch 4**, and are common only in the last stretch and the ride-on.
- **Styles phase in.** Early stops are mostly plain knights with the odd Rusher. Each stretch adds a style, and by the back half all four are in the mix.
- **Who you meet:**
  - **The 128 knights**, each at most once a run, so THE ROLL fills as you ride.
  - **A rival.** The first knight to beat you in a joust you then ride past returns as a blocker one or two stretches later, a tier up, with a perk. There is one rival at a time.
  - **Road folk**: highwaymen, a drunk squire and the like. They are a fixed cast of about 24-32, the same on every install and fixed for ever, like the knights. They are mostly low tiers with plain devices, and THE ROLL lists them in a section of their own.
- **Each joust is a fresh spot beside the road**, and the road is drawn: this is where the M17 seam is finally used.
- **The lands drift.** Each stretch heads from its land toward the next and blends across it, so Countryside slowly becomes Valley. Towns stand where lands meet.
- **Days pass.**
  - Each stop moves the clock on a few hours, with a day counter ("Day 4, dusk").
  - About a quarter of stops fall at night, under the torches. An inn lets you sleep to morning.
- **All four seasons, one year to the capital.**
  - You leave in early summer and arrive in spring, about two stretches a season. The ride-on keeps turning the year.
  - **Autumn and spring are new**: turned leaves and stubble, then blossom and fresh green, in the generated world's palettes.
- **Weather moves in fronts.**
  - It steps once per stop: clear, then rain, then storm, then back; in winter, into snow. Each step is weighted by the season, so a storm builds over several stops.
  - It stays fixed during a joust (M18's rule holds), and there is no forecast.
- **Between stops: the ride, then the map.**
  1. **A ~5 s ride, skippable.** A camera alongside your horse cantering off down the road, the lists falling behind.
  2. **The road map, a parchment strip**, like an illuminated manuscript. The road winds up the page, the stops are little painted glyphs, and your banner is the marker. The margins take the land's and the season's tint.
  3. The next spot is built behind the map.
- **What the map shows:**
  - every stop's kind up to the next town;
  - who an opponent is (tier, style, name) only for the next stop or two;
  - more with a Scout's report (M22).
- **The crowd goes "By place, growing with renown"**:
  - none in the wilds;
  - a few at roadside villages;
  - a full stand at a town's gate and at the capital;
  - more as your renown grows.
- **Renown is the run's score.** It comes from wins, style, bosses and events, and is never spent. It ranks your runs, and it is what the ride-on is for.
- **The HUD adds lives, and the wounds and lameness you rode in with.** Crowns and perks stay on the pages.
- **The end of a run:**
  1. an epitaph ("Felled by Ser N0sc0pe, Day 9, the Moor");
  2. your road: towns, bosses, the rival, your best kill, renown;
  3. unlocks and spoils (M22).
- **Setup:**
  - Team: 1v1 or 2v2, and the partner.
  - Grade.
  - Kit (from M22).
  - **A road code**, shareable as the tourney code is.
  - **Match rules**: the ammo rule and rounds a pass.
- **A bot partner is a named knight who grows.**
  - They start low and climb a tier at each town.
  - **They ride at the road's tier, under their own name, device and camo, for that run only.** THE ROLL and every other mode keep their fixed tier. This is the one exception to M19's "fixed for ever", settled at planning.
- **A couch second: "Shared lives, own purses, swap seats at towns".**
  - Each player earns and spends their own crowns.
  - A win's purse and clean-win bonus split evenly. Style bonuses go to whoever fired.
  - The second earns an assist share for spotting and for the plate.
- **The second seat can change hands.** In the user's words: "When a 1v1 match turns to a 2v2 match via the "A knight seeks to join" optionally let the bot be replaced by a 2nd local player. This should be an option at towns and right after getting it."
  - **At any town the seat can go either way**: couch player to knight, or knight to couch player.
    - This includes a run that started with a couch second.
    - If that player leaves, a knight at the stretch's level takes the seat.
  - **A replaced knight waits at the inn.** They stay with the run, keep climbing a tier a town, and take the seat back if the couch player leaves.
  - **A couch player arriving mid-run brings a small stake**, about one joust's winnings. They ride in whatever rider gear was bought for that seat.
  - **There is no other drop-in.** A 1v1 run becomes 2v2 only when a knight seeks to join.

**The purse (M22):**

- **The coin is crowns.**
- **Crowns are earned by:**
  - winning jousts (more for higher tiers and bosses);
  - style: headshots, no-scopes, quickscopes and long kills, read off the herald's kill calls;
  - clean wins;
  - wagers, events and games.
- **Upgrades come from four places:**
  - town shops (the smith and the stable, stock rolled per town);
  - road merchants (odder stock, higher prices);
  - boss spoils (one of three, free);
  - events.
- **Gear lasts the run, one of each:**

  | Gear | What it does |
  |---|---|
  | Bigger chamber | +1 round a pass |
  | Quick bolt | A faster bolt cycle |
  | Steady hands | Less sway, and wounds add less of it |
  | Hair trigger | A wider quickscope snap window |
  | Breastplate | The first torso hit each joust is only a graze |
  | Great helm | Once, a headshot becomes a wound; then it breaks |
  | Destrier | A faster horse that horse hits slow less |
  | Buckler | A one-shot plate in 1v1, like the second's |
  | Range-finder | A range readout in 1v1, like the one the second's glass gives the primary |
  | Scout's report | The map names opponents further ahead |

  Rider gear is bought per seat, a bot partner's included, from your purse. Horse gear covers the team.
- **One-use items fire on their own when they apply.** There is no new button. A toggle on the map holds one back.

  | Item | What it does |
  |---|---|
  | Mend | Heals a carried wound |
  | Farrier | Heals the horse's lameness |
  | Extra life | One more life |
  | Field dressing | Mends a wound between rounds |
  | Second wind | A would-be death knocks you from the saddle instead, and you remount next round with no life lost |
  | Remount | **The "respawn second"**: a fallen second climbs back on a few seconds later, in the same round |
  | Bribe | Waves a blocker through |
  | Lucky charm | Rerolls a shop's stock or a boss's spoils |
  | Pardon | One more fall-back |

- **Some upgrades have a catch.** A few shop items trade one thing for another, such as Glass cannon: +1 round a pass, but any torso hit kills. Some events curse you; an inn or a shrine lifts it.
- **Opponents carry perks too:**
  - Gate bosses and your rival always carry one, shown on the map.
  - From stretch 4, the odd ordinary knight carries one.
  - In the ride-on, knights carry more the further you go, and outnumbered jousts get more common.
- **Events are a short card with two or three choices.** Any choice that is a joust or a range is played for real.

  | Event | What happens |
  |---|---|
  | Inn | Rest: mend, sleep to morning, buy a life. Also in every town |
  | Shrine | Leave crowns or pray: a blessing, nothing, or now and then a curse |
  | Toll bridge | Pay the toll, or joust the keeper |
  | Wager | A knight offers a joust for stakes, and you bet on yourself |
  | Ambush | You alone against a horse carrying two, for a rich purse |
  | Trick-shot range | Hit marks at range for crowns, on the Training Yard's targets |
  | Village tourney | A 4-entrant bracket, best of 1, for a prize |
  | Roadside find | A chest or a dead knight's pack: crowns or an item, sometimes cursed. "Roadside find can sometimes be a trap for a suprise joust" |
  | Rival's challenge | Your rival waits on the road |
  | A knight seeks to join | Only in a 1v1 run, free, and you may decline (the offer can come again). They bring two lives into a shared pool and raise its cap to 2v2's 12. They grow a tier a town, like a setup partner, and a couch player may take their seat (above) |

- **Games of chance**, half sincere medieval, half quickscope.
  - Each is a short animated page: dice tumble, the wheel spins, the cups shuffle, the reliquary cracks open.
  - They are found at **den** stops on the road, and as a game in every town's tavern.
  - Stakes are capped, and the house keeps a small edge.

  | Game | What it is |
  |---|---|
  | Crown & Scope | Crown & Anchor reskinned. Three dice with the faces Crown, Scope, Lance, Horse, Skull and Chalice; bet on a face, paid per die that shows it |
  | Rota Fortunae | The medieval Wheel of Fortune, spun like a battle-pass prize: crowns, an item, a curse, or LOSE IT ALL |
  | Thimblerig | A cutpurse hides a chambered round under one of three cups. He is quick, and possibly cheating |
  | The Reliquary | A pardoner's sealed loot box, rarities Common, Blessed and LEGENDARY: crowns, an item or a road-only trinket |
  | Heads or Headshots | A coin toss for **a life**. In the user's words, "the consequence of being wrong is losing a life (getting headshot). This should pay well and add +1 respawn for being right." |

  **The dealer won't toss for your last life** ("No. You need that one."). At the life cap, a right call pays crowns instead of a life.
- **Roguelite unlocks.** Milestones and feats unlock new upgrades into the pool and new **starting kits** for later runs. They include:
  - reaching each town for the first time;
  - reaching the capital;
  - beating each kind of boss;
  - feats such as a joust won without a round lost, or an ambush survived.

  A kit is picked at setup. There is only Plain at first; later ones might be the Marksman (Steady hands), the Pilgrim (+1 life, fewer crowns) or the Pauper (no gear, more crowns).
- **The usual rewards too:** Long Road camos and titles, and a Shelf trophy for each grade ridden to the capital. Every joust counts toward THE ROLL. It all counts in the practice column, as anything with a bot in a chair does.

**Before M21: five rounds a pass (v0.20.2).** TODO.md asks for the base supply to go from three rounds to five.
- `RifleTuning.ammo_cap` is three today. The Rules page's 1-6 rounds a pass is silently clamped to it.
- Bigger chamber and Glass cannon need room above the base.
- So the base goes to five everywhere and the cap to seven, as a patch of its own, with its own questions, before M21. Its main work is the drip thresholds, the Ambusher's held rounds, and re-baselining `bot_check` and `shot_check`.

**Settled at Start v0.20.2 (2026-11-15), and built.** Six questions in two rounds, and one asked again once a measurement contradicted it. Also changed by measurement: `knight_check`'s spoils run now rides a Rusher Champion, because an Ambusher Champion (a quarter of the draw) could not finish a first-to-3 against an idle rider inside 240 s, on v0.20.1 as well.
- **The drip's marks are 450 / 350 / 250 / 180 / 120 m**, one just inside each step of the ladder. A pass from 500, 380, 280, 200 and 140 m earns 5, 4, 3, 2 and 1. (Offered instead: keep 400 / 250 / 120 and add two far out, for 5, 3, 2, 1, 1.)
- **A full chamber is five, not the cap.** Nobody holds more than a full pass hands out without gear: under the carrying drip, holding fire banks to five and no further. Under the fixed rule a full chamber is the rounds a pass. Seven is the ceiling only gear reaches (`MatchRules.full_chamber`, `MatchSim.chamber_size`). The HUD draws a full chamber's pips, so no pip is always empty.
- **The Ambusher holds four**: one shot in the charge and four at a back, as it fired one of three at M19. The first answer was three, on the claim that it would clear `field_check`'s 40%-at-a-back floor. Measured, it did not: two charge shots a pass killed riders before any turn came, and only 3 of 17 shots were at a back over two pattern offsets. Asked again with the numbers, the answer was four: 5 of 9 at a back, the same as M19's Ambusher shot for shot.
- **Saved 3s become 5, once.** The Custom page, the last room and couch rules, and the tourney's last setup were saved when 3 was the standard. On the first launch they read as 5. The menu prefs then carry `standard_rounds`, so a 3 picked afterwards stays a 3. A tourney in progress keeps its rules.
- **The picker offers 1-7 everywhere**: Custom, the room and the tourney setup. A tourney code from before still reads the same tourney. Seven a pass has a block of its own above the old codes, holding every row but rounds; a top row of radix two would not have fitted eleven digits.
- **Plain bots wait for the arc too.** M19 left them firing into their own aim clamp, for a re-baselined `bot_check`, and this was that re-baseline. `bot_check` now counts a bot round fired with the aim at the clamp at a target past it, and fails on one. On v0.20.1 the Squire's tier arm fired 8 of its 28 rounds that way; v0.20.2 fires none, with the same 8 hits and 2 kills. A round where only a loose tier's wander pushed the aim to the stop, with the target inside the arc, is a real aim: it is reported as `clamp_edge` and not asserted on.
- **Two harness changes the five rounds forced, both measured.** `bot_check`'s duel harness waited for 300 m to fire, and a Champion kills from the 500 m line in under three seconds. At three a pass the harness got its one kill in ten rounds only when the Champion ran dry; at five it never fired at all (0:9). It now fires from 500 m (`--fire-within`), and both rifles land: 9:4 to the harness, which is reported, not judged. And `field_check`'s styles now sum two pattern offsets, as its ladder does. At one offset the Marksman put 5 of 12 shots past 400 m; at the other, 22 of 25.
- **For M22:** Bigger chamber and Glass cannon raise a chair's full chamber (and the fixed rule's count) by one, up to the cap. They are an argument to `full_chamber` per chair, never a write to the tuning.

**How it is meant to be built.** This comes from a read of v0.20.0; the build sessions settle the rest.

- **The road model is `scripts/road/`: plain data, no nodes**, as `scripts/tourney/` is.
  - It holds the config, the run (stretches, stops, forks, the ramp, the sky plan of clock, season and fronts), the code, and the run's state: lives, carried condition, purses, gear per seat, items, fall-backs, renown, the rival and the knights met.
  - Every roll comes from its own `rng_for(purpose, key)`, so a road code rebuilds the road and a fall-back meets the same road ahead.
- **The director is a dormant node at a fixed path in every arena**, beside `TourneyDirector`.
  - Its pages go over the live arena on `RoomScreen.stack`, in `scripts/ui/road/`.
  - A round never forms under a page (`MatchSim.hold_start`). The next stop's rules and seats are set behind the map.
- **The save is `user://progression.road.json`**, beside the progression file as the tourney's draft is. It holds one run per profile, written after every stop, with the last town's snapshot inside.
- **Carried condition is a rule.** The rules carry each chair's condition into the round: wounds and horse hits as counts, so only numbers cross the wire, as with `chair_bots`.
  - A mode flag stops `_apply_round_boundary` clearing a living rider. A death still clears.
  - The sim stays the authority on condition. The director reads results and writes the next joust's rules.
- **Lives are the director's**, counted from the deaths the sim reports. A last life lost mid-joust ends the joust, and the fall-back follows.
- **Gear and perks (M22) are ids per chair in the rules**, read where the tuning is read.
  - They are arguments to the rifle, rider and damage maths, never writes to the tuning resources, as the field of view is.
  - A bot's perks take the same path.
  - **New sim events:** Remount (a dead second reseated mid-round), and a perk that changes a hit's outcome (Breastplate, Great helm). Both must replay in the killcam and survive a host migration's snapshot.
- **The partner's road tier** travels with their knight id, so a chair can be "this knight, at that tier".
- **The world.**
  - Long Road worlds build with `with_road = true`.
  - **The road beside the lists ran through M20's +x stands** (stands at x ≈ 35-39 m, the road at 35-41 m). Settled at Start M21: the road moved out to 45-51 m. No match world has a road, so only road worlds' digests changed.
  - `WorldPick` gains a blend (two lands and a fraction), and `WorldSwap` and `ArenaBuilder` take a blended `LandscapeParams` instead of always loading a preset.
  - Each joust is a full rebuild behind the ride and the map: about 1.2 s of veil on a Deck.
- **Seasons are palettes.** Autumn and spring go in `LandscapeParams` beside the winter colours. Every joust builds a fresh world, so a season can be baked into the colours at compute rather than added as a fifth shader global. Winter keeps `qsj_snow`.
- **Joust hours come from the hours already held to the 500 m read**: the four stops and the tourney's 09:00, 14:00, 16:30 and 19:15, never 19:42-20:30. Any new hour is measured as M20 measured its own.
- **The ride is client-only, like the ceremony.** A rig alongside the person's horse moves down the road's points at a canter, with the gait driven by speed (M12). Nothing in the sim rides it.
- **Road folk come from their own generator and file.**
  - `tools/gen_roadfolk.gd` writes `resources/knights/roadfolk.json`, with ids that cannot be mistaken for "kNNN".
  - The 128 are never regenerated.
  - Asking whether an id is a knight or road folk stays a shape check.
- **Records.**
  - The `StatSheet` gains a `road` record by grade: furthest stretch, capital reached and best renown. Titles and camos are earned from the sheet as the tourney's are.
  - Unlocks and kits are kept per profile.
  - `progression.json` becomes version 5, with version 4 kept as `.v4`.
- **The crowd** rule gains the road's levels (none, roadside, gate, capital) and a renown scale on the count.
- **Smaller pieces:**
  - **The pause menu** swaps in YIELD and SAVE & QUIT, as it does for a tourney.
  - **The HUD** gets a lives row and the carried condition on the road.
  - **Couch seats** move between local slots at towns the way the tourney's lineups do, addressed by profile id. RESUME asks for the devices again (Squire Up).
  - **Discord:** "The Long Road · Day 4, the Moor · vs Ser N0sc0pe". A knight may be named; a person never is.

**Known risks, carried into the milestones:**

- **Carried condition breaks an assumption every system makes: that a round starts clean.** The killcam, the replay, a migration's snapshot, the stats and the bots' own sway all have to agree on a rider who starts wounded.
- **Anything new on the match-startup path can shift netfox's timing (M8).** That includes carried condition and perks in the rules, so the shot check runs A/B.
- **Remount and Second wind break "one death per seat per round"**, which the round flow and the stats rely on.
- **A rebuild every joust on the Deck.** Adopting a world costs 77 ms there (twice the budget), behind the veil, at every stop. The Deck number from M20 is still owed.
- **Autumn's reds and oranges sit near the lane colours.** Lane colour must stay the only saturated thing on screen (M12-M13), and a rider must still read at 500 m in every season.
- **A run lives for weeks.** Its save must survive builds that come and go.
- **Balance.** Every death costs a life, starting from three. Lives, prices and purses are tuned by riding pilot runs, not on paper.

**Left for the build sessions** (Start M21 and Start M22), as numbers and names:
- **The road:** how many stretches and stops exactly, the hours a stop, the grade bands and the default grade, which stops are skirmishes, and whether a gate boss can be ridden past.
- **The purse:** purses, prices, renown weights, the house edge and the stake caps.
- **What the purse sells:** the perk list for bots, the curses, the kits and unlocks.
- **Names:** the camo and title names.
- **Looks:** the trophy, the capital's look, and the map's art.
- **Mechanics:** how the Buckler and a remounted second carry a plate, and how the road and the stands stop clashing.

**Settled at Start M21 (2026-11-15).** Twenty-two questions in seven rounds: twenty up front, one more once the plan met the roster, and one once a measurement missed the done-when. Every answer was the recommended option except two, marked *.
- **The road's shape.** Seven stretches. The seventh ends at the capital, with the King's Champion in place of a gate boss, so there are six towns and the capital. That comes to about 35 jousts.
- **M21 rolls the whole road.** Shops, events and dens are rolled now, so a road code and a saved run ride the same road once M22 lands. Until then those stops show on the map and are shut ("The cart is gone."); they only pass time. Inns work.
- **An inn in M21 mends and sleeps, free.** It heals every carried wound and the horse's lameness, and sleeps you to morning. No lives are bought until M22 prices them.
- **A gate cannot be ridden past.** A lost gate, or the King's Champion, offers only REMATCH. YIELD at a gate spends a life and rides it again.
- **The grades:**

  | Grade | Starts with | Champions from | Last stretch |
  |---|---|---|---|
  | Pilgrim's Way | Pages | stretch 6 | Knights to Champions |
  | **Drover's Road** (default) | Pages and Squires | stretch 4 | Bannerets to Champions |
  | Knight's Road | Squires and Hedge Knights | stretch 3 | mostly Champions |
  | King's Highway | Hedge Knights and Knights | stretch 2 | Champions |

  Gate bosses ride a tier above their stretch, and the King's Champion is always a Champion. The ride-on is Bannerets and Champions, with Champions commoner the further you go.
- **Road folk ride the skirmishes**, best of 1. Knights ride best of 3; gates and the capital best of 5.
- **A bot partner starts at the grade's start:** a Page on Pilgrim's Way and Drover's Road, a Squire on Knight's Road, a Hedge Knight on King's Highway. They climb a tier a town, up to Champion.
- **In a 2v2, a death freshens the fallen rider and the horse.** The survivor keeps their own carried wound.
- **The road moves out past the stands**, to x 45-51 m. Both stands stay where every other mode has them.
- **Snow lies all winter.** Through the winter stretches the ground is white whatever the weather; snowfall is weather on top.
- **Mixed woods.** In autumn the broadleaf trees turn muted rust, ochre and brown, some go bare, pines stay green, and the fields are stubble. In spring the green is fresh, and a few trees carry pale white blossom. All of it stays under the scenery ceiling.
- **The capital is a walled city on a hill**, the hero landmark: curtain walls, towers, a keep, and roofs packed inside. A town's gate is the same kind of landmark, smaller.
- **Road folk are named as the knights are, half medieval and half quickscope**: a plain name and a trade, such as "Black T0m, Highwayman", with no Ser or Dame. They are **provisional until M22**, then locked as the roster was at M20.
- **Past the capital, met knights return**, those met least first. Before it, each knight rides you at most once a run.
- **Renown in M21** comes from wins, by the opponent's tier. Offers pay half again, and gates, the rival and the King's Champion pay more. Headshots, no-scopes, quickscopes and long kills add a little each, and a clean win adds a bonus.
- **Best runs are kept from M21:** a road record per grade (furthest stretch, capital reached, best renown), so `progression.json` becomes version 5 now, with version 4 kept as `.v4`.
- **\* Out of lives before the first town ends the run.** There is no fall-back to the road's start.
- **\* A rematch is the same joust:** the same spot and the same sky.
- **The clock moves about four hours a stop** (two to six), and the capital comes around Day 9. An inn sleeps you to the next dawn.
- **Heavy noon weather is lifted, game-wide.** The road's read over 88 worlds found two that sat just under the 70% floor at the heaviest fall: summer rain at noon (67%) and winter snow at noon (69%), through the scope. The road was not the cause: without it those worlds read 72% and 67%. M18 had measured 16 other worlds, worst 74%. So by day, rain now thickens the fog by 10% instead of 25%, and snow by 30% instead of 50% (`Atmosphere.DAY_RAIN_FOG`, `DAY_SNOW_FOG`). Night keeps all of it, because the banners' glow carries the read there.
- **Road folk ride plain.** The plan said the first stops are "mostly plain knights with the odd Rusher", but every one of the 128 has one of the four styles. So the road folk ride plain, and the first stretches lean on their skirmishes. Knights phase in by style: Rushers in stretch 1, then Marksmen, then Ambushers, and Weavers from stretch 4.

**Built at v0.21.0 (2026-11-16).** Where the build filled the plan in:
- **The data** is `scripts/road/`: `RoadConfig`, `RoadCode` (twelve characters like the tourney's, with a salted check so the two never read as each other, and the kit row held for M22), `Road` (the stretches, stops, forks, ramp, lands, seasons and fronts, a pure function of the code), `RoadRun` (the run's state and its fall-back snapshot) and `RoadStore` (`progression.road.json`).
- **A stretch** is six to eight steps: four or five jousts, one inn or shop, events and dens for the rest, then the gate. The first step is always a joust. A fork comes at the second or third step, then every two or three; one in five is a crossroads of three. Every option at a step shares its spot and sky, so the world goes up behind the map before you choose. The ride-on rolls stretches of seven with no gate and no town.
- **Skirmishes** take 70% of stretch 1's jousts, falling to 10% by stretch 7. If no road folk of the tier are left, the nearest tier's ride; if none at all, a knight.
- **Who you meet is drawn as the map names them** (the next step or two), from who has been met. A fall-back puts that back, so the road ahead meets the same riders.
- **The rival** waits at a joust step of the next stretch or the one after, a tier up. A knight above their own tier rides as `kNNN@tier`, the key the partner uses. Both are copies for that chair only: the knight's record and THE ROLL keep its own id and tier.
- **The clock** moves two to six hours a stop. Joust hours snap to the eight held ones, with night from 20:00. Any stop that would land between 01:00 and dawn is reached at dawn: the riders camped. Measured over 25 runs to the capital: Day 7-12, and 12-38% of stops at night.
- **Carried condition** is `MatchRules.carry`, `carried` (wounds by chair) and `carried_horse` (hits by lane). Round 1 stamps them at its own start tick (`MatchSim.bring_condition`). Each later boundary keeps a living rider's wounds, and freshens a fallen rider and their horse (`MatchSim.carry_condition`, static, run on every peer). Only lane A's condition crosses into the next joust.
- **Renown** for a win is 10 / 15 / 22 / 30 / 40 / 55 by tier. A skirmish pays ×0.6, an offer ×1.5. A gate pays ×2 + 40, the rival ×2 + 25, the King's Champion ×2 + 300. A headshot adds +3, a no-scope +5, a quickscope +2, a kill from 350 m +3, and a clean win +10.
- **The crowd**: a village stop has a 30% chance of being in view of a village, which brings a gallery. A gate has the tourney's stand and the capital the final's. Renown fills each toward full at 1,500 (`MatchRules.crowd_scale`, a subset of the full crowd's seats).
- **The world**: `WorldPick` gains `land_b`, `blend`, `season`, `road` and `place`, all left out of a pick that has none of them. Every other mode's picks, plans and digests are unchanged. `LandscapeParams.for_pick` blends two presets and bakes in autumn's or spring's turf and fields. `Atmosphere.of` lays snow all winter. `Vista` gives broadleaf trees seasonal crowns by a hash of where they stand: autumn 30% rust, 30% ochre, 22% brown and 18% bare; spring 12% pale blossom.
- **The places**: a gate's town is a walled ring of 62 m with towers, a gatehouse facing the lists, a chapel and 18-26 roofs. The capital is a 115 m ring on a broad knoll, 500-750 m out, with the castle as its keep and 55-70 roofs. Both are built from two new Forge parts, `city_wall` and `city_tower`, and both are grander than life, as every hero is.
- **The road moved out** to x 45-51 m (`WorldPlan.ROAD_BESIDE` 36). It clears the stands' backs by 5.6 m in 200 worlds.
- **The pages** are in `scripts/ui/road/`. Back on the map asks SAVE & QUIT. Back does nothing on a page that decides something (a rematch, a fall-back, riding on, leaving town), so a stray press never decides it. The ride and the capital's ceremony lend each view a camera (`PlayerView.lend`) and give it back. A second player who takes a knight's seat at a town, with no second device in the session, rides the arena again with both devices.
- **The capital's trophy** is the tourney's crowned cup in gold, until M22's Shelf trophy.
- **Harness flags** (`--road-pilot`, `-autoride`, `-carry`, `-lives`, `-set-lives`, `-at`, `-swap`, `-take-seat`, `-stop-towns`, `-yield`, `-option`) are in Boot's header.
- **What riding it found**, none of it visible to a unit test as first written:
  - a couch pair's chairs were an untyped array, which the sim refused, so every couch 2v2 broke;
  - a run saved at a town read back one step short, off its checkpoint;
  - the horse rode the ride backwards;
  - a town in view at 450 m was a speck;
  - the debug report and the scope's crosshair stayed up through the ride and the ceremony.

**Settled at Start M22 (2026-11-16).** Nineteen questions in five rounds. Every answer was the recommended option except those marked *.
- **The economy: about a piece of gear a town.** Some 250 crowns by the first town. Gear costs 150-250, items 40-120, a life at the inn 120, and a Pardon 300. The numbers are tuned by riding pilot runs.
- **Bribe and Lucky charm are buttons.** While you hold one, BRIBE stands on a blocker's stop and REROLL on a shop or a boss's spoils. Every other item fires on its own, and the map's toggle holds one back.
- **Remount costs the life.** The second's death is a death. Three seconds later they are back on, fresh, with a whole plate. Remount keeps the round alive, and Second wind saves the life.
- **The Buckler is up only while unscoped.** It is a round plate on the off arm, covering the chest toward the opponent, lowered while scoped. It stops one shot a round. Quickscoping keeps you covered and hardscoping leaves you bare (TODO.md's "punish hardscopers").
- **\* Perks are the gear, plus three for bosses only:** Iron will, Twin chamber (+2 rounds a pass) and Warhorse (horse hits do not slow it).
  - Iron will was offered as "a Second wind", but on a bot that saves nothing, because a bot has no lives.
  - So it is built as the boss catching a second wind in the saddle: once a joust, a hit that would kill them only wounds them. It was first planned as a Remount of their own, but a primary climbing back on mid-round would hand the rifle back and forth in a 2v2; a wound behaves the same in both.
- **Four curses:**

  | Curse | What it does |
  |---|---|
  | Palsy | +40% sway |
  | Rusted bolt | +25% bolt time |
  | Marked | Every opponent carries a perk |
  | Lean purse | Crowns from jousts ×0.7 |

  An inn or a shrine lifts a curse.
- **Five catches**, all of them shop items:

  | Catch | The gain | The cost |
  |---|---|---|
  | Glass cannon | +1 round a pass | Any torso hit kills |
  | Courser | A faster horse than the Destrier | Each horse hit slows it twice as much |
  | Blood money | +50% crowns | A death costs two lives |
  | Heavy plate | The first torso hit each round is a graze | The horse is 10% slower |
  | Long glass | Sway eases further out | A narrower snap window |
- **Trinkets are small passives for the run.** They come from the Reliquary only, and you can hold several.
- **Rota Fortunae's LOSE IT ALL takes the whole purse**, on a thin wedge (1 in 20).
- **Thimblerig is skill, with a cheat.** The shuffle is real and quickens with the stake. Now and then the round is palmed, and it pays 2×.
- **Heads or Headshots is a fair coin.**
- **The trick-shot range is one pass with five rounds**, past the Training Yard's dummies with no opponent. Each hit pays crowns, more for a head or a long one.
- **The kits:**

  | Kit | What it does |
  |---|---|
  | Plain | Always there |
  | Marksman | Sets off with Steady hands |
  | Pilgrim | +1 life, at the start and on the cap, but crowns ×0.75 |
  | Pauper | Can never buy gear, but crowns ×1.5 |
  | Gambler | 150 crowns and a Loaded die, but one life fewer |
- **The kits and the riskier gear start locked.** The catches, the Great helm, Remount and the LEGENDARY trinkets unlock through milestones and feats.
- **The Shelf trophy is the key to the capital**, in the grade's metal.
- **\* An ambush in a 2v2 run is your pair against a pair who both carry perks.** (Offered: your second is caught apart and sits it out.) In a 1v1 run it is you alone against a horse carrying two.
- **The names, as proposed:**
  - **Camos**, a horse and a rifle for each grade ridden to the capital:

    | Grade | Horse | Rifle |
    |---|---|---|
    | Pilgrim's Way | Sackcloth | Pilgrim's Staff |
    | Drover's Road | Drover's Roan | Ox-horn |
    | Knight's Road | Road Banner | Waystone |
    | King's Highway | Kingsroad | Regalia |
  - **Titles:**

    | Title | Earned by |
    |---|---|
    | Roadworn | Reaching a town |
    | Die'd | Being felled on the road for the first time |
    | Long-Ridden | Reaching the capital |
    | Gatecrasher | Beating 10 gate bosses |
    | Wayfarer | Meeting all 30 road folk |
    | Double or Nothing | Winning Heads or Headshots 3 times in a row |
    | Ride Till You Die'd | 3,000 renown in one run |
- **\* The code does not carry the kit.** (Offered: a code carries it, as a tourney code carries everything.)
  - A code rides the road, and the kit is the rider's own pick at setup.
  - M21's kit row stays in the code, always Plain, so every code reads the same road.
- **Gear is drawn.** The Buckler, the Great helm and the Breastplate are Forge parts on the figure, for you and for a bot that carries one.

**Built at v0.22.0 (2026-11-16).** Where the build filled the plan in:
- **Gear in the sim is `scripts/sim/gear.gd`.** A chair's ids travel in `MatchRules.gear` (target -> ids) and a horse's in `horse_gear` (lane -> ids), beside `remounts` and `dressings` (target -> count). Every one is left out of the rules' dictionary while empty, so every other mode's rules, digests and wire are unchanged. Each peer turns the ids into a `Gear.Mods`, and the rifle, the rider, the horse and `Damage` take it as an argument (`Rifle.bolt_ticks`, `total_sway_scale`, `in_snap_window`; `RiderTuning.speed_scale`). Nothing writes the tuning.

  | Piece | What it is, in numbers |
  |---|---|
  | Bigger chamber, Glass cannon, Twin chamber | +1, +1, +2 rounds a pass, to the cap of 7. Under the drips the extra is handed over at the pass start |
  | Quick bolt, Rusted bolt | The bolt ×0.75, ×1.25 |
  | Steady hands, Palsy, Saint's finger | Sway ×0.75 (and a wound adds half its +60%), ×1.4, ×0.9 |
  | Hair trigger, Long glass | The snap window's edges −20/+40 ms, +15/−25 ms. Long glass also eases sway to ×0.6 on a pass of 380 m or more, and to none at 200 m |
  | Destrier, Courser, Warhorse, Lucky horseshoe | Top speed ×1.05 with each hit costing ×0.6; ×1.10 with each hit ×2; hits cost nothing; each hit ×0.9 |
  | Heavy plate | The horse ×0.9 while its wearer drives |
  | Remount | Back on 3 s after the fall |
- **Gear that turns a hit is an outcome of its own** (`Damage.OUTCOME_HELM`, `_BREASTPLATE`, `_HEAVY`, `_IRON_WILL`), so every peer applies the same change to the same guard.
  - The order is the decision: the helm takes a headshot first. On the torso the Breastplate, then Heavy plate, graze before Glass cannon can kill. Iron will holds whatever still would.
  - The guards are spent by tick (`Rider.helm_tick` and the rest) and reset at round 1, so they last a joust; Heavy plate's resets each round.
- **A Remount is three ticks on the rider**: the fall, the climb back on, and any second fall. `is_alive_at`, `wounds_at` and `shield_intact_at` read them, so a rewind asks about the right body.
  - It is derived on every peer from the kill and the rules, and only lands while the primary rides on. A team wiped while its second was still getting up stays wiped.
  - The migration snapshot carries the ticks and the counts, but only when one happened, so an M21 snapshot reads as it did.
  - The killcam's ghost takes them through `Killcam.mark_seat`, which makes the killing shot the second fall rather than overwriting the first.
- **The Buckler is a 0.54 m plate, 0.40 m in front of the chest at 2.32 m**, swung by the aim's yaw through ±60° (`Hitboxes.buckler_plate`). It is up while the rifle is in hand and the scope is down; the hitbox history records that at every tick, so the rewind agrees. It is drawn in the plate's lighter lane colour.
- **The data is `scripts/road/`.** `RoadGoods` is the table and the prices; `RoadPurse` the economy; `RoadPack` the run's crowns, gear, items, trinkets, curses, kit and pool; and `RoadEvents`, `RoadGames` and `RoadUnlocks`. `RoadRun` is version 2 and reads a version 1 run (M21) on with Plain's purse. The pack is in every town's snapshot, so a fall-back puts the crowns and the gear back too.
- **The economy:**

  | | Crowns |
  |---|---|
  | A win, Page to Champion | 20, 30, 40, 55, 75, 100 |
  | By stop | Skirmish ×0.6, offer ×1.5, gate ×2 + 60, rival ×2 + 40, the King's Champion ×2 + 300 |
  | Style, to whoever fired | Headshot 5, no-scope 10, quickscope 4, long kill 5 |
  | A clean win | 15 |
  | A couch second's assist | A quarter of their primary's style while they are up, and 10 a plate |
  | Setting off (Plain) | 40 |
  | A life at the inn, a curse lifted | 120, 80 |
  | Stakes | 5 to 25 + 15 a stretch (150 at most), three plays a visit |

  Prices rise 8% a stretch, and a merchant's are ×1.3. A Knight pilot reached the first town having earned about 300 crowns in five jousts, a den and a wager.
- **Shops:** a smith shows four of the rider's gear and items, a stable three of the horse's and the road's, and a merchant four of anything. Stock comes from the road's seed and the run's pool, and rolls again for each Lucky charm. A piece is bought once a place, a new horse replaces the old, and a Pardon is a fall-back at once. A boss's spoils come after a gate and after the rival.
- **Perks:**
  - A gate boss and the rival carry one from the bosses' list, and the King's Champion two.
  - From stretch 4 an ordinary knight carries one 15% of the time, plus 5% a stretch.
  - Past the capital, 40% plus 10% a stretch carry one and some carry two. Marked gives everyone one.
  - A 1v1 run's ride-on jousts are two against one up to 40% of the time.
  - A road folk's skirmish carries none.
- **Events** are weighted per stop and fixed the first time a stop is reached. A rival's challenge needs a rival, a joining knight a 1v1 run, and an ambush stretch 2 or later.
  - An event's joust is a bout: a stop of its own (`Road.BOUT`) keyed under the event, so a fall-back meets the same one.
  - An unattended run takes the passive choice at a card and rides past a den and a boss's spoils, unless a harness says otherwise. So M21's road check measures what it always did.
- **The games' house edges, measured over 10,000 plays** (`tools/purse_check.sh`):

  | Game | Edge |
  |---|---|
  | Crown & Scope | About 4%. Three of a kind pays 10 to 1 |
  | Rota Fortunae | About 5% on a stake of the whole purse, steeper on a heavier one. LOSE IT ALL is one wedge in twenty |
  | Thimblerig | About 6% against an eye right six times in ten. He palms the round 12% of the time at the least stake and 30% at the cap |
  | The Reliquary | About 4-7% at every stretch, counting an item or a trinket at what a shop would ask. The box costs 75 and rises with prices |
  | Heads or Headshots | Fair: 50.5% heads |

  The dealer refuses a last life.
- **Unlocks**, read off the road record's new feats (`sheet.road["feats"]`):

  | Unlock | Earned by |
  |---|---|
  | The Marksman kit | The first town |
  | Remount | The second town |
  | Great helm | A gate boss beaten |
  | Glass cannon | Three clean wins |
  | The Pilgrim kit | The third town |
  | Heavy plate | The rival beaten |
  | Courser | The fourth town |
  | Long glass | A kill from 450 m |
  | Blood money | An ambush survived |
  | The Gambler kit | Five games won |
  | LEGENDARY relics | The fifth town |
  | The Pauper kit | The capital |

  A town counts the moment it is reached. The feats need no new version: `progression.json` stays at 5.
- **The road folk are locked from v0.22.0**, as the roster was at M20 (decided at Start M21: "provisional until M22"). `tools/gen_roadfolk.gd` must never write different folk.
- **The art:** `great_helm`, `breastplate` (and `breastplate_crouched`) and `buckler` in `figures/`, and `road/key.tres`, all regenerated byte for byte by `forge_check`. The Breastplate is painted a shade lighter than the cuirass, and the Buckler in the plate's colour. The key stands at the end of each Shelf row, one a road grade, and rises in the capital's ceremony.
- **What riding it and the shots found**, none of it visible to a unit test as first written:
  - an unattended den or boss's spoils played once and never moved on;
  - a bout's herald line named nobody;
  - a second player taking a joined knight's seat relaunched the arena 1v1;
  - a town reached only counted when the run ended;
  - the killcam overwrote a remounted rider's first fall;
  - Back on the pack did nothing;
  - the Buckler and the Breastplate vanished into the body's colour;
  - PLAY sat below the table, off the screen;
  - the wheel's words were cut;
  - the headshot's ring spilled off the felt;
  - the horseshoe read as a C.

  The Reliquary's first odds kept 26% at half-value and swung from −13% to 32% across stretches. A box priced and stocked with inflation holds about 5% everywhere.

### Online play (M23-M28)

**Why.** The Lists has carried two locked tiles since v0.16.1, CASUAL JOUST and RANKED JOUST, waiting on Steam (M10, skipped at v0.11.0) and a server-validated record (`ServerProgressionStore`). M20 sketched a multiplayer tourney and left it for "later, with Casual and Ranked Joust". The brief (TODO.md) asks for all three - "Casual Joust", "Ranked Joust" and "an Online Tourney Mode", the first two "added to the game in parralel" - using "the Steam Integration stuff skipped from M10 using the public testing app id". It also asks for the result to be "containerized for easy deployment on primarily Microsoft Azure", with Terraform, on "the free Azure pricing tier", because the user is "trying to learn Azure for an possible upcoming position". And it asks for "a couple markdown documents explaining the Azure build out", to refer back to while building it, while running it, and for that position.

So this is two projects in one: online play for the game, and an Azure build-out that is a learning artefact in its own right. M23-M28 build them.

**Decided at planning (v0.22.2, 2026-11-18), before any of it was built.** Asked as 72 questions over 18 rounds, the last five prompted by a read of the code. Where an answer was typed rather than picked, it is quoted:
1. **The role:** "Its a general role, combining both development and Cloud/DevOps". The build and the docs lean on both: the C# service and how it talks to Azure, and the Terraform, pipelines and operations around it.
2. **Budget guards:** offered Azure Policy as governance, the user wrote "Guard against expensive resources burning budget", so the policies exist to block costly mistakes.
3. **The second Steam account:** "I will sign into a different account on the Deck, but it is currently the same account."

**What the platform can and cannot do** (checked 2026-11-18; figures from secondary sources are marked, and all are confirmed in the portal at M25):
- **Container Apps takes HTTP and TCP, never UDP**, and external TCP needs a VNet. ENet is UDP, so a game server cannot sit there.
- **The free account's $200 credit lasts 30 days.** Keeping the free grants after that means moving to pay-as-you-go.
- **Free grants each month:**
  - Container Apps: 180k vCPU-s, 360k GiB-s and 2M requests.
  - Azure SQL's free offer: 100k vCore-s and 32 GB per database, auto-pausing when idle.
  - Log Analytics: 5 GB ingested.
- **ACR has no always-free tier.** Basic is about $0.167 a day (secondary source), the one fixed cost.
- **Container Instances bills per second**, about $0.0000125 per vCPU-s (secondary source). A cold start is reportedly 45 s or more, mostly image pull.
- **Steam's docs disagree** on whether a ticket for app 480 can be verified without a publisher key. **Proven at M23 (2026-11-19): it can.** A Web API ticket for app 480 verifies at `api.steampowered.com`'s `ISteamUserAuth/AuthenticateUserTicket` with an ordinary user key, and names the right account.

**The shape:**

```
 Player (Godot client, PC/Deck)                      Azure · East US 2
 ┌───────────────────────────┐  HTTPS + WebSocket  ┌──────────────────────────────────┐
 │ Online autoload            │ ──────────────────▶ │ Container Apps: C# API            │
 │  SteamIdentity (GodotSteam)│ ◀── match found ─── │  auth · queues · matchmaker ·     │
 │  queue banner · accept     │                     │  OpenSkill · records · admin      │
 └─────────────┬─────────────┘                     │  1 replica max, scales to zero    │
               │ ENet/UDP + join ticket             └───┬──────────┬───────────┬───────┘
               ▼                                        │ ARM SDK  │ EF Core   │ MI
 ┌───────────────────────────┐  POST result         ┌──▼─────┐ ┌──▼────────┐ ┌▼─────────┐
 │ ACI container group        │ ───────────────────▶ │create/ │ │ Azure SQL │ │ Key Vault│
 │ headless Godot server      │  (per-match secret)  │delete  │ │ free offer│ │          │
 │ one per match / tourney    │                      └────────┘ └───────────┘ └──────────┘
 └───────────────────────────┘
 ACR Basic · Log Analytics + App Insights · Budgets · Policy · managed identities
 Terraform (state in Azure Storage) · GitHub Actions (OIDC) · GitHub Releases
 Steam App 480: identity tickets, persona names, Open Field P2P (invites, lobby codes)
```

- **Steam carries identity and Open Field, not matchmade play.** Matchmade matches ride on dedicated servers over plain ENet to a public address, so a server needs no Steamworks.
- **Azure carries the rest:** a C# service on Container Apps that queues, matches, rates and records; one Container Instances server per match or tourney; Azure SQL; Key Vault; a registry; logs; budgets.
- **Open Field stays a listen server with host migration**, now reachable over Steam. Only the matchmade modes move to dedicated servers.

**Steam (M23 - M10, finished):**
- **GodotSteam, prebuilt.** Fetched and checksummed by a setup script into a gitignored path, neither committed nor built here: §Transport abstraction already warns against building it with MinGW. Loaded the way `qsj_native` is, so a missing library or a headless run means off and nothing else changes. Left out of the server export.
- **App ID 480 (Spacewar), as one setting.** An own App ID (Steam Direct, $100) comes before any public release. Until then players show as "playing Spacewar" and Steam's rich presence is not ours to set; Discord's is unchanged.
- **Identity is verified.** The client gets a Steam auth ticket; the service checks it with Steam's Web API (the key in Key Vault) and issues its own short-lived token.
  - **M23 first proves whether a 480 ticket verifies.** **It does** (`tools/steam_live_check.sh`, 2026-11-19), so identity is verified from the start and the ranked pages carry no "Unverified ranks." line.
  - Had it not, identity would have stayed unverified until an own App ID, the claimed SteamID believed and the ranked pages saying so.
- **Open Field gains Steam.** A `SteamTransport` behind the `NetTransport` seam: invite a Steam friend, or share a lobby code, and Steam's relay means no port forwarding. That is M10's own done-when.
  - ENet LAN and direct IP are unchanged and work without Steam running.
  - Host migration works over Steam, with a SteamID where M9 had an address. That closes the gap M9 left: it "does not work behind NAT".
- **Names:** the Steam persona name, with the profile's chosen honorific and title beside it ("Ser ShadowXCC · The Unhorsed"). Discord still never shows a person's name.

**The dedicated server (M24):**
- **Headless Godot where nobody sits in a chair.** A `--dedicated` mode and a `dedicated_server` export preset, as nOSS has.
  - It is detected by those, never by a missing display, since every harness is a headless player.
  - It builds on the zero-player path the attract joust and the tourney and road pilots already take.
  - Its frame rate is capped, since an uncapped headless loop spins a vCPU that is paid for.
  - It ships as a small Linux container image. Small matters: the image pull is most of a cold start.
- **Join tickets.** The service hands each player a ticket that is short-lived and bound to one match and one account, sent with the seat request. The seat token every peer sees is derived from it and is never the ticket, because seat tokens are broadcast.
- **No migration, and no succession order.** The order carries every peer's address, which is fine among friends and not among strangers.
- **A player drops out:**
  - Their rider rides on, neutral, and **can still be hit**. Today an empty chair cannot be hit, and its lane is abandoned after two seconds.
  - They have **60 s to come back into the same chair**, by M9's reseating by token.
  - After that, ranked is a **forfeit and a loss**. Casual puts **a knight in the chair** so the other player can finish.
- **The server dies:** the match is **void**. No rating or record moves; both players read "Server lost. Match void."
- **The result is POSTed by the server**, with a per-match secret from its environment.
- **Every server has a maximum lifetime.**

**The service and Azure (M25):**
- **C# / ASP.NET Core** (picked over Go, Python and Node as the most Azure-native, and the most transferable to the role) on **Container Apps**: consumption plan, scaling to zero, **at most one replica** because queues live in memory. REST, plus a WebSocket for queue events.
- **Azure SQL's free offer** (picked over Cosmos DB). The service never touches it while idle, so it can pause, and leaderboards are cached.
- **Key Vault** holds the Steam Web API key and the token-signing key.
- **Managed identities everywhere else**, so there are no passwords: to the registry, the vault and the database (Entra auth). The service's right to create and delete servers is scoped to one resource group.
- **Container Instances, one container group per match or tourney**, in East US 2 like everything else.
  - Creation starts **the moment a match is found**, during the accept prompt, so the prompt hides part of the cold start. A decline deletes it.
  - **Hard caps:** a most-at-once (beyond it, the queue reads "Servers busy") and a maximum lifetime.
- **ACR Basic**, the main fixed cost. **Log Analytics and App Insights.**
- **Terraform:**
  - Remote state in Azure Storage, made once by a bootstrap script.
  - **dev and prod** from one root with per-environment variables. prod stays up; dev is applied when infrastructure changes need testing, and destroyed after.
- **Budget guards**, against a ceiling of **$10 a month** once the credit is gone:
  - Budget alert emails at 50%, 80% and 100%, and on forecast, to the Azure account's email. The address lives in a gitignored variables file, never in the repo.
  - **Azure Policy denies** other regions and pricey SKUs.
  - A cost workbook.
- **Open to anyone with the build**, with rate limits; no allowlist. **Admin actions** (bans, opening and closing queues, the server caps) need an Entra ID token holding an Admin app role.
- **GitHub, private, with the full history.**
  - This ends CLAUDE.md's "for now this should just be a local git repository". CLAUDE.md changes at M25, and the user confirms before the first push.
  - **Actions sign in to Azure with OIDC**, so no secret is stored.
  - **On main:** the service's tests, both images, the gdUnit4 suite, and `terraform plan` against dev.
  - **On a `vX.Y.Z` tag:** the release builds go on a GitHub Release, and prod is deployed once the user approves. The game is distributed that way.
  - The multi-process net harnesses stay local and run before a release, as now.
- **Docker Compose** runs the service, a SQL Server container and the game-server image on this machine: the whole flow offline, and in the harnesses.
- **Builds are gated.** The queue pairs only the same build, and tells an older one to update.

**Casual and Ranked Joust (M26):**
- **Casual:** 1v1, first come first served, no skill involved.
- **Ranked:** 1v1, rated with **OpenSkill (Weng-Lin)**. It was compared with Elo (no uncertainty, so newcomers crawl and a small pool distorts it), Glicko-2 (good, but not built for teams) and TrueSkill (patented and trademarked by Microsoft, and the heaviest). OpenSkill has Glicko's fast placement and is built for teams, which 2v2 needs.
  - **Shown as the knights' tiers**, Page to Champion, each with divisions ("Knight II"). The number stays hidden.
  - **5 placement matches** ("Unranked · 3/5"), then a tier.
  - **No seasons:** one lifetime ladder. Uncertainty grows back slowly for the inactive. Seasons can come later from the stored history.
  - **The skill window widens until it finds anyone**, about every 15 s, since the pool will be small. OpenSkill's uncertainty makes a big-gap match move ratings less.
  - **Conditions are random**, as everywhere.
- **Queueing:**
  - **A 15 s accept prompt.** Whoever does not accept is taken out of the queue (with a short cooldown in ranked), and the other goes back to the front.
  - **The queue runs in the background** while the player browses the menus. A banner says so on any page, and "Match found" appears wherever they are.
  - **A found match can interrupt a local match**, Duel, Couch or practice. Accepting abandons it, and the rounds already ridden stay in the record, as on a quit. Tourney and Long Road come back to that joust through their own saves.
  - **The queue is off inside Open Field rooms** ("Leave the room to queue"), so nobody is pulled out of a session other people are in.
  - **Ping is shown**, and over about 150 ms the queue warns that shots may land late. Nobody is blocked.
- **The end of a match:** REQUEUE, REMATCH (casual only, both must press it, on the same server) and back to The Lists. Ranked never rematches, so ratings cannot be farmed.
- **Between strangers, quick-chat only.** Open Field keeps text chat.
- **An admin ban list:** a banned SteamID cannot queue, and is hidden from the leaderboard.
- **Stats:**
  - Matchmade matches count in the local record as Open Field does today, **under the current rule**: a knight in any chair, the casual leaver's included, makes it practice.
  - The service also keeps the verified casual and ranked record (`ServerProgressionStore`).
  - The game shows **the top 100 and your place**, and **your match history** (opponent, score, rating change).
  - Unlocks are still judged on the local save.

**The GRAND TOURNEY (M27).** This amends the M20 sketch above ([The field and the tourney](#the-field-and-the-tourney-m19-m20)). The ~60 s fill becomes ready-up, and Casual and Ranked tourney queues become casual only.
- **A tile of its own in The Lists, GRAND TOURNEY.** **8 entrants only.**
- **Lobbies, public and private.** A public lobby is filled by the matchmaker; a private one by Steam invite or lobby code.
- **Ready-up starts the draw at once**, with knights filling every empty place. The user's words: "Lobbies autoqueue when all players ready up, bots fill in the gaps."
  - **Public:** 2+ people, and anyone still unready 60 s after the rest is removed.
  - **Private:** 2+ people. The leader has the single-player setup: grade, best-of-5 final, third-place match, and pins for venue, weather and hour.
- **Public rules:** best of 3, the final best of 5, no third-place match. The knights' grade comes from the people's ranked tiers, County for the unranked.
- **One server holds the whole tourney, and one match rides at a time while everyone watches**, as M20 decided. Knight-vs-knight matches are rolled, as in single player.
- **People are seeded apart**, into different quarters, so they meet as late as possible.
- **Knocked out:** spectate to the ceremony, or leave, keeping the placing either way (M20).
- **A dropout** has 60 s to come back, then a knight of the lobby's grade rides their place for the rest. They keep the placing they had reached and earn nothing further.
- **Casual only:** it never moves a rating. It has **its own online record** on the Shelf (entries, wins, best placing), with **new online rewards**: titles, a trophy, and a camo for a first win.

**2v2 (M28):**
- **Teams form from duos or solos.** A duo comes from a Steam party invite. Solos are paired with each other, and duos are preferred against duos.
- **Roles:** a duo picks who rides primary. A solo queues as Primary, Second or Either, honoured where possible.
- **A separate 2v2 ladder**, with its own rating, tier, placements and top 100.
- **Couch pairs may queue casual 2v2 only.** Ranked needs each player on their own verified Steam account.
- **In casual, a solo with no partner after 60 s gets a knight as their second.** Ranked waits for people.
- **The Grand Tourney gains 2v2 brackets**: eight teams, from duos, paired solos, and knight pairs filling. *Default, to confirm at Start M28: an odd solo gets a knight second.*
- Everything before M28 stores teams from the start: queues, ratings, match records and server allocation. 2v2 then changes neither the schema nor the protocol.

**The Azure docs (`docs/azure/`).** Four documents, **teaching as they go**:
- Each Azure concept is explained the first time it appears.
- Each command comes with what it does, what to expect, and how to check it.
- "Why" boxes link back to this section.

| Doc | What it holds | Written |
|---|---|---|
| `BUILD.md` | From an empty subscription to a live service: the account, the tools, the bootstrap, Terraform, images, the first deploy, a smoke test | M25, grown at M26-M28 |
| `ARCHITECTURE.md` | The diagram above in full, why each service, and why not AKS with Agones, App Service, Functions or PlayFab; the cost model; the security model | M25 |
| `OPERATIONS.md` | Logs and metrics, alerts, scaling, rotating secrets, database backup and restore, cost checks, bans, rollback, teardown | M26 |
| `STUDY_GUIDE.md` | The condensed version: the concepts this build touched, mapped to AZ-900, AZ-104, AZ-204 and AZ-400, with talking points and "how would you scale this" answers | M27 |

**Left for each Start, with the defaults this plan assumes:**
- **M23:** the GodotSteam version, and the lobby code's format.
- **M24:**
  - A server's CPU and memory, set by measurement.
  - The lifetime caps (about 90 min a joust, 3 h a tourney).
  - The ticket format (a JWT signed by the service).
  - DTLS stays off, since tickets are short-lived and no secret travels in game traffic.
- **M25:**
  - The .NET LTS version.
  - Azure resource naming and the resource-group layout.
  - The policy list, the API surface and the schema.
- **M26:** divisions per tier, OpenSkill's parameters, the decline cooldown, and the Discord lines.
- **M27:** the rewards' names and the lobby's layout.
- **M28:** the party UI.

**Settled at Start M23 (2026-11-18).** Eight questions in two rounds, every answer the recommended option but one, marked *:
- **A room rides one carrier, picked on the Host page.** A Godot session takes one `MultiplayerPeer`, so a room open to Steam and to LAN/IP at once needs a peer that merges both, and a migration across carriers. Instead the Host page has **Over: STEAM / LAN & IP**, Steam by default where it runs. A Steam room still announces itself on the LAN, with its code, and a LAN joiner joins it through Steam.
- **The lobby code is the lobby id**, eight characters ("K7QM-2XA9"): the low 32 bits of the Steam lobby id in seven Crockford base-32 characters, and a Luhn mod 32 check. Nothing is searched for, so the lobby need not be listed and app 480's shared lobby list never comes into it. A lobby whose top half is not the usual one would be joined by its id in digits.
- **Anyone with the code may come in**, friends also by Steam's Join Game. Kick bars by Steam account.
- **\* Invites: both the game's own friend list and Steam's overlay.** The list works however the game was launched; the overlay's button shows only where the overlay is drawing.
- **GodotSteam 4.24** (2026-11-07), for its fix to how the multiplayer peer claims peer ids.
- **The 480 proof runs here**, with the user's Steam Web API key in the gitignored `.secrets/steam_web_api_key`, read by `tools/steam_live_check.sh` only.
- **A Steam invite during a match is asked first:** a toast, a JOIN on the pause menu, "Leave this match to join?", and the match's own way out. Accepted from Steam's UI, the pause menu opens with the question.
- **On a Deck, Steam's keyboard, else the game's.**
- Taken as defaults, and said so: a second player at a Steam machine keeps their profile's name; Steam names only online (Open Field), never in a Duel, the couch, a tourney or the Long Road; Steam's link timeout is 3 s; a forged token is seated as a newcomer rather than refused.

**What the build found:**
- **GodotSteam's peer can mesh a whole lobby, and is driven as a star instead.** Its lobby mode (`host_with_lobby` / `connect_to_lobby`) connects every member to every other. Everything above the seam - the seat table, the room, migration - was built on a client connected to the host alone, so `SteamTransport` uses `create_host` / `create_client` and the lobby is only the door: its owner is who is dialled.
- **The room keys its people by token too.** Binding a token to its account in the seating alone would have let a forged token overwrite the real member in the room. `HostMigration.claim` is the one door both go through: the request for a chair and the room's hello.
- **GodotSteam 4.24 does not bind Steam's `IsSteamRunningOnSteamDeck`.** The Deck is told by Valve's documented `SteamDeck=1` (or SteamOS in `/etc/os-release`); Steam can still refuse its keyboard, and the game's opens.
- **A person's SteamID passed for a lobby id** in the long form until the unit test caught it: the check looked at the universe only. It reads the account type now.
- **Steam names never showed in the real menus** - found by a picture, which named the room's host by profile. Boot asked NetClock whether the session was closed before the new session had said; NetClock still held the attract joust's, which always is. Each harness role starts fresh with the attract off, so the check passed. The name is decided from the launch now, and `steam_check`'s host rides after the attract joust and checks it.
- **The lobby code sat at the bottom of the room page**, out of sight below the rules - also a picture. It is in the room's status line now, always in view, and the On Steam block with INVITE A FRIEND sits under Your riders.
- **Every windowed check would have started real Steam**, showing the user "playing Spacewar" for the length of a check. `SteamLink` is off for a headless run and for any run naming a harness scene or script, unless `--steam`; the windowed checks pass `--no-steam` beside `--no-discord` too.

**Settled at Start M24 (2026-11-19).** Eight questions in two rounds, every answer the recommended option:
- **Tickets: fresh to sit, good to return.** A ticket must be under its two minutes to take a chair the first time. Once it has seated its account, the same ticket brings that account back to its chair for as long as the server lives, so a return never needs the service. A fresh ticket from the service works too.
- **A key per match (HS256).** The service makes a random key for each server, hands it over in the container's secret environment beside the report secret, and signs that match's tickets with it. A leaked key opens one match, and nothing is baked into the image.
- **The start: ready-up, with a 30 s cap.** Players press READY as everywhere; 30 s after everyone is seated, whoever is unready rides anyway.
- **A no-show voids the match, and is named.** Nobody arrives within 90 s: "A rider didn't arrive. Match void." The report names who never came, so M26 can cool them down. It may be the server's fault, so nobody loses rating.
- **Casual: the knight makes way.** A player back after the knight took their chair gets their horse back, wounds and all.
- **The stand-in knight's tier is the orders'.** A random knight of that tier from the 128. From M26 the service picks it from the leaver's ranked tier, Knight for the unranked; M24 defaults to Knight.
- **Distroless** (`gcr.io/distroless/cc-debian12:nonroot`): glibc and nothing else, no shell. The smallest pull and the least to patch; debugged from its logs.
- **A void keeps what was ridden in the local record**, as a quit does, and adds no win or loss. The online record moves for nobody.
- Taken as defaults, and said so:
  - **The orders** come in the environment: `QSJ_ORDERS` (JSON) and the two keys as secure variables `QSJ_TICKET_KEY` and `QSJ_REPORT_KEY`. Locally, `--orders=PATH`. See `ServerOrders`.
  - **The report is signed, not sent with a password:** `X-QSJ-Signature: sha256=<hex>`, HMAC-SHA256 of the exact body under the report key. Retried five times over about half a minute.
  - **The seat token is a hash of the match and the account.** Anybody can compute it and nobody can present it: a matchmade server takes only tickets. So a client knows its own without being told.
  - **The name is the ticket's**, the Steam persona the service read, with the player's honorific in front if they chose one. The client's word is not taken for it.
  - **A ticket names its build**, and the server refuses another: "Update the game."
  - **A client dials its server for 60 s**, every 2 s, the length the server holds the chair. LEAVE gives up at once.
  - **Lifetime: 90 minutes a joust.** At the cap the match is void ("Server time limit. Match void."), the report goes, and the server quits 45 s later whatever is happening. The tourney's 3 h is M27's.
  - **After the result the server waits** up to 30 s for people to leave, then quits; at once once they have. M26's rematch lives in that window.
  - **Free text is refused between strangers** on a dedicated server, ahead of M26's quick-chat-only rule.
  - **Ranked 2v2 (M28's to confirm):** a partner still riding means the leaver's chair empties and the side rides short; with nobody left on the side, it forfeits. The report names the leaver either way.
  - **DTLS stays off**, as planned: a ticket is short-lived and no secret travels in game traffic.

**What the build found:**
- **An absent rider is a sitting duck, and that decides most dropouts before the 60 s do.** Measured at 80 ms / 5%: a champion took three rounds off a neutral rider in about 20 s, one every 346 ticks, each on the first pass - a first-to-3 is over well inside the 60 s. That is the decided rule - the rider rides on and can be hit - so a ranked leaver usually loses the match by the score, a loss either way, and the forfeit is for a match that cannot be won by shooting. The check's opponent holds fire where it measures the forfeit and the knight.
- **The room stayed RIDING after its one match**, and a client's room screen clears every page while a match rides - the results page with it, the moment it opened. The server's room goes back to OPEN once it concludes, with nothing able to start again.
- **A client whose results were in read the server leaving as a lost link**, and would have dialled a server that had finished for 60 s and then said the match was void. Once the results arrive, reconnecting is disarmed and the session ending is expected.
- **A practice dummy is an index, -1 for none, and `bool(-1)` is true**, so the server's count of hits on an absent rider counted nothing. It reads `>= 0` now.
- **The stand-in report sink's SIGTERM handler deadlocked**, calling `shutdown()` from its own serving thread, and a stopped check left the port held. It leaves its loop by an exception now.
- **The server image is 41 MB to pull** (146 MB unpacked): a 73.5 MB Godot binary and a 3.4 MB pack on 37 MB of base. The export links nothing but glibc. Stripping visuals saves almost nothing, because the art is generated meshes.
- **A base64url key can begin with `-`**, and a command line then reads it as an option: one run in 64, the stand-in sink never started and the server tried its report five times and shut down without it (which is the behaviour wanted). Every key goes as `--key=...` now. M25 passes the same keys to `az`, Terraform and the service: the same care applies.
- **Three things only the pictures showed** (`tools/dedicated_shots.sh`): the forfeit Reckoning read "9 — 0" when no round had been ridden - a forfeit writes the winner's score up to the target to end the match, and the page showed that - so the results carry the score as ridden now ("0 — 0", "Odo forfeits."); the HUD under the results said WAITING FOR THE HOST, with no host to wait for; and the Pavilion's new chair line was in the big type and wrapped onto two lines, saying what the chairs below already said.
- **The first cold start measured nothing**: removing `:latest` only untagged the image, since `:0.24.0` still held its layers, so the "load" took no time. The check removes every tag now, and loads the game's layers back from a saved tar.
- **Godot asks `xdg-user-dir` for the desktop folder at startup**, through `/bin/sh`, and distroless has no shell, so a container's log opens with one harmless `ERROR: Cannot create pipe`. Nothing in the game calls it.

**Settled at Start M25 (2026-11-19).** Eleven questions in three rounds, and a twelfth when Azure refused SQL in East US 2 (below). Two answers differ from the recommended option, marked *:
- **The Azure account was opened on 2026-11-18**, the night before Start M25, so the $200 credit runs to about 2026-12-18.
- **Pushes go at milestone ends and on request.** Local commits stay automatic. A private repo on GitHub Free gets 2,000 Actions minutes a month.
- **Prod is approved by running a workflow.** GitHub Free cannot hold a private repo's deploy for a reviewer: required reviewers on private repositories need Enterprise. So a `vX.Y.Z` tag builds and tests and deploys nothing, and running **Deploy prod** (the button, or `gh workflow run`) is the approval.
- **.NET 10 LTS**, supported to 2028-11-14. .NET 8 and 9 ended on 2026-11-10, and .NET 11 (STS, 2026-11-10) ends on the same day as 10.
- **Shared, plus two groups per environment:**
  - `rg-qsj-shared`: the one registry, Terraform state, the budget, the policy and the cost workbook.
  - `rg-qsj-<env>`: the service, SQL, Key Vault and logs.
  - `rg-qsj-<env>-servers`: game servers and nothing else. It is the only place the service may create or delete.
- **Policy denies three things:**
  - any region but East US 2;
  - costly SKUs;
  - expensive services this build never uses.

  Cost tags are not required.
- **Release builds are made here** and uploaded by `tools/release.sh`: the same bytes the checks ran, Discord included. CI builds the two container images.
- **\* Admin actions: a CLI and a web page**, the CLI first. The answer was the page at first, then changed to both. The page is **plain**\*, a neutral ops console rather than the game's look. It holds **game servers** (with the caps and a test server), **bans**, **players and matches**, and the **queue switches**.
- **SQL: an admin group, and a service that only reads and writes.** An Entra group is the server's admin. The service's managed identity is a database user with read and write and nothing else, so schema changes run as a deploy step.
- Taken as defaults, and said so:
  - **Player tokens** last an hour, and are renewed with a fresh Steam ticket.
  - **The server says when it is ready.** The orders gain a `ready_url`, and the server POSTs a signed note there once it listens. Only then does the service hand out its address.
  - **Secrets go into Key Vault by script**, never through Terraform, so they are never in its state.
  - **The janitor reads container tags only**, so a sweep never wakes the paused database.
  - **Each workflow signs in as its own identity**: user-assigned managed identities with federated credentials, keyed to the workflow file.
  - **Migrations run as a Container Apps Job** whose identity is in the SQL admin group.
  - **On Compose, game servers are started through the Docker socket**, and SQL Server runs in a container.
- **Asked during the build, twice: dev's app runs inside prod's Container Apps environment.** The subscription may have one Container Apps environment per region (quota `ManagedEnvironmentCount` = 1), and prod's holds East US 2. Offered dev's environment in Central US, a shared environment, or a quota request, the user first chose Central US. That failed too: the subscription may have **one environment in all** (`MaxNumberOfGlobalEnvironmentsInSubExceeded`), which the per-region usages API had not shown. Offered a shared environment, an upgrade to pay-as-you-go, or skipping dev, the user chose **dev's app and jobs inside prod's environment**. dev keeps its own database, vault and Application Insights, its console logs land in prod's workspace, and tearing dev down never touches the environment (`host_environment` in `dev.tfvars`).
- **Asked during the build: the database is in Central US**, everything else in East US 2. Azure SQL refused this subscription in East US 2 ("Provisioning is restricted in this region"), and its capabilities API showed Central US, West US 3 and Canada Central open. Offered SQL alone in Central US (33 ms from East US 2, in the US), in Canada Central (22 ms), everything moved to Central US, or a support request to open East US 2, the user chose **SQL alone in Central US**. The policy allows Central US for SQL and nothing else. The free offer's region lock now holds every free database of the subscription there.

**What the build found:**
- **Azure SQL is closed in East US 2 for this subscription**, and in East US, West US, West US 2, North and South Central US. Only the server's creation said so, after the plan had passed. Free and trial subscriptions are kept out of busy regions. SQL's capabilities API (`.../providers/Microsoft.Sql/locations/<region>/capabilities`) tells which regions are open before anything is tried, and `docs/azure/BUILD.md` now starts with it.
- **The policy's first size rule would have blocked every game server.** "CPU greater than 2" compared a float with an integer, and Azure Policy will not order mixed types: the request fails with `InvalidPolicyEvaluation`, which works as a deny. The Azure CLI sends `1.0` and the .NET SDK `1`. `string()` refuses floats, and Terraform's `jsonencode` cannot write `1.0`. The rule is now raw JSON: equality against an allow-list holding both `1` and `1.0`. A throwaway container group found it before the service made a single server, and confirmed the fixed rule lets 1 vCPU through and refuses 3.
- **Entra wants an app's role and scope values unique, ignoring case**: the scope `admin` collided with the role `Admin` ("DuplicateValue"). The scope is `admin.api`.
- **azurerm 5.14 has no argument for SQL's free offer** (`useFreeLimit`), so the database is an `azapi` resource on ARM's 2025-01-01 API. And 5.x wants `logs_destination = "log-analytics"` beside a Container Apps environment's workspace.
- **One Container Apps environment in the whole subscription.** It surfaced only when dev's was created: first as `MaxNumberOfRegionalEnvironmentsInSubExceeded` in East US 2, then, in Central US, where the usages API (`.../Microsoft.App/locations/<region>/usages`) showed 0 of 1, as `MaxNumberOfGlobalEnvironmentsInSubExceeded`. The usages API shows the per-region quota only, so a recommendation built on it was wrong; the question was asked again with the new fact.
- **Entra's security defaults blocked the Azure CLI** mid-build (`AADSTS530035`), about three hours after its device-code sign-in. A second device-code sign-in reported success and saved nothing. The browser sign-in (`tools/az.sh login`, which opens a page here and returns to a local port) worked, so BUILD.md now leads with it.
- **M24's client driver read the room's state the instant it got a chair.** Over the internet, against dev on Azure, one client saw an empty mode and failed that one check, then rode the match to its end with the same digest as everyone else. The driver now waits up to 10 s for the room's state before checking it. A harness race, not a game fault: the chair and the room's state travel separately.
- **The Deploy workflow works end to end** (v0.25.0, run by hand after Start M25's session, 4 minutes): it built both images on a runner, pushed them, applied prod (recording the `moved` block, changing nothing), ran the migration and smoke-tested. The game server image it built **rode a match on prod** in the live check (39 s cold start, the same digest as before). It reported 96 MB where this machine reports 140 MB for the same export (74-75 MB of binary and pack in both): the two Docker versions count image size differently.
- **Application Insights leaves an alert rule behind.** It makes a "Failure Anomalies" smart-detector rule of its own, outside Terraform, which outlives a destroy. `tools/azure_destroy.sh` removes it, reading its id whole since the name has spaces.
- **Azure rewrites what it is given, and Terraform then wants to change it back.** A database asked for as `GP_S_Gen5_2` is stored as `GP_S_Gen5` with capacity 2. A consumption-only Container Apps environment gains a `Consumption` workload profile, named on every app and job. The roots now say what Azure stores, and the policy allows the stored form with the capacity checked separately. Prod's plan is empty after that, and the `moved` block kept its environment when it became optional.
- **From fully idle, the first database read took about 2 min 13 s**: over 60 s for a replica to start from zero and answer, then 73 s while the paused database resumed. Awake, the same call took 0.14 s. M26's client must wait that long without calling it a failure, or keep the service warm while someone is in the online menus. A warm 0.25 vCPU replica would use about 650,000 vCPU-seconds a month, more than the 180,000 free.
- **The database paused about 25 minutes after the last call** (21:11 UTC; the last read was about 20:47), with its auto-pause delay reading 60 minutes. The by-hand item "SQL pausing when idle" is done.
- **A new subscription is slow the first time:** registering eleven resource providers took 14 minutes, and the first Container Apps environment 14 min 40 s.
- **The Azure CLI from PyPI cannot run from its venv's launcher here**: the launcher's shebang is the venv's path, and the space in "Quickscope Jousting" breaks a shebang. `tools/az.sh` runs `python -m azure.cli`, and a shim `.tools/bin/az` serves Terraform's providers, which sign in by running `az`.
- **SQL Server's .NET client refuses invariant globalization**, so the service runs with ICU, on the chiseled `-extra` image.
- **The .NET 10 SDK's `dotnet test` wants Microsoft.Testing.Platform named in `global.json`** with xunit.v3.
- **The admin page's first pictures showed every tab at once**: author CSS (`section { display: flex }`) beats the `hidden` attribute. A card's flex basis also stretched it tall when alone, and the queue rows touched. No check could have seen any of it (`tools/admin_shots.py`).
- **The first `dotnet build` wrote outside the project**, into `~/.dotnet` (a revocation cache) and `~/.local/share/NuGet`. Neither honours `DOTNET_CLI_HOME`, so `tools/dotnet.sh` gives .NET a home of its own in `.tools/`.

**Settled at Start M26 (2026-11-19).** Nine questions in three rounds. Four answers differ from the recommended option, marked *:
- **Divisions: III, II, I in Page to Banneret** (15 steps). **Champion has none and shows its place** on the top 100: "Champion · 7th".
- **The tier follows the cautious estimate**, OpenSkill's ordinal (skill minus three times its uncertainty). After placements a player lands a little low and climbs as the rating firms up.
- **Win or loss only.** A 3-0 and a 3-2 move ratings the same.
- **\* No cooldown at all.** A decline or a timed-out prompt takes the player out of the queue, in ranked as in casual, and nothing more.
- **No cooldown for a no-show either.** The match is void and both go back to The Lists.
- **Wake the service early, in two steps.** Opening Multiplayer pings the service (a replica starts; the database stays paused). Opening CASUAL or RANKED signs in, which wakes the database. A first visitor of the day waits about 75 s at most, on the free tiers.
- **\* Both queues at once.** A player may sit in casual and ranked together. The first match found takes them out of the other. The banner reads "Casual + Ranked · 1:24".
- **\* Ranked is first to 5, casual first to 3** (a Duel's length).
- **\* Discord shows the player's own tier** in ranked: "In the ranked queue · Knight II", "Ranked Joust · Knight II · Rain, dusk". Casual lines stay plain. An opponent who is a person is never named.
- **At the end: push, tag v0.26.0, run Deploy prod, and check prod** (`tools/azure_check.sh`). No new resources.
- Taken as defaults, and said so:
  - **The ranked window** is a gap in mu of 3, then 6, 10 and 16, widening every 15 s, then anyone; a pair needs the gap within the wider of its two windows. 3 is about 0.7 of OpenSkill's beta, a 60-40 match.
  - **OpenSkill's parameters are openskill.py's defaults** (Plackett-Luce; mu 25, sigma 25/3, beta 25/6, tau 25/300). **The ladder's steps** are 2.5 points of the cautious estimate from -5, Champion from 32.5: chosen by simulating a pool of 200 with openskill.py (`tools/openskill_ref.py --pool`), where the middle player places in Squire after five and sits in Hedge Knight after sixty. **The idle** gain sigma 0.2 a day in quadrature, never past a newcomer's: about a point of the estimate a month away.
  - **A queued player whose connection drops** keeps the place for 20 s. One queue page's CANCEL leaves its own queue; the banner's leaves both.
  - **REMATCH lives in the server's 30 s linger.** Each rematch is a match of its own to the service, "m-...-2", asked for by the server with a signed note.
  - **Ping** is to the service, over the WebSocket: the servers are in the same region.
  - **An Open Field room asks first**: "Leave the queue?"
  - **Leaving a ranked match costs the forfeit and nothing more**, consistent with no cooldown.
  - **No admin "reset rating"**, and no paid alert rules (OPERATIONS.md §4 says which to add first).

**What the build found:**
- **A Reckoning with three ways out looped its layout until "Message queue out of memory" and a segfault**, on both clients of the first casual ride. M20 met the same loop in the tourney's pages: `MenuPage._fit` sized the footer's margins from the scroll's width, an action bar wider than the column widened the scroll, which widened the margins. Found by `tools/queue_check.sh`, not by a picture, since the 1280x800 shots never had three buttons that wide. `MenuPage._fit` now sizes them from the page's own width, the same number whenever the content fits.
- **The service's last word was dropped**: a ban's "Banned. queue check" arrived in the same poll as the close after it, and the client read messages only while the socket was open, so it reconnected and heard a plain "Banned." from the sign-in. It reads every message first now, and a sign-in refusal carries the ban's reason too. Found by `queue_check` section 5.
- **Discord forgot a matchmade ride that began in a local match**: the menus, passing the ride through, reset the riding mode. Found by `queue_check` section 4.
- **A rotated token-signing key would have stranded every client**, presenting the dead token for ever. A refused call (401) or a socket that never opens now signs in again. Found writing OPERATIONS.md §6.
- **A queue page without Steam read "Waking the lists…" for ever**: it built its rows before asking Online to sign in, which failed at once and said so before the page listened. Found by `menu_check`'s new walk of CASUAL and RANKED by pad.
- **A player back on the queue page could have been sent to the server they had just left**: the service repeats "ready" to a client that reconnects in the handover, and kept it 120 s, about a quick casual match. Found reading the code: the client never rides a match twice now, and the service keeps the word 45 s.
- **A rematch needs the service's word**, because the service names matches: the server asks for the next leg with a signed note, and a casual match from the queue keeps its report key until its server is gone, the one exception to M24's "the keys go with the match".
- **Only the ranked queue's matches rate**, in the same save as their result. An admin's ranked test server never moves a rating.
- **A client's room counts no matches** (only the server concludes them), so the check tells a rematch's results apart by their digest.
- **Five things only the pictures showed** (`tools/queue_shots.sh`, 21): the pixel face has no ▲ or ▼, so the rating's direction is ↑ and ↓, which it has; "BACK TO THE LISTS" pushed the Reckoning's buttons past the column, so it reads THE LISTS; the banner crowded a page's crumbs at the top middle, so it sits top right over the menus and bottom left over a match, where the HUD has the round at the top middle and the herald at the top right; it also showed over the queue page itself, which says the same; and a one-off line hung under it over a page's tabs, so it shows in the strip.
- **Deployed to prod on 2026-11-20** by the Deploy workflow (4 min 52 s, the `Ranked` migration included), and `tools/azure_check.sh prod` passed: build 0.26.0, a game server ridden over the internet after a 31 s cold start, the janitor, the free database. The queues were left **closed** on prod: opening them opens matchmaking to anyone with the build, the user's call (BUILD.md step 11). The queue's WebSocket through the ingress is proven only with a real Steam login (`STEAM=1`) or the hand test.
- **Measured on Compose** (`tools/queue_check.sh`, five sections, 80 ms / 5%): a decline puts the other back at the front and voids the server started for the prompt; a casual match and its rematch ride one server as two matches; a ranked first to 5 rates both players exactly as openskill.py does, to three decimals; a prompt opens over the pause menu of a practice match, which is left for the server; a ban takes a waiting player out with its reason.

**Settled at Start M27 (2026-11-20).** Eight questions in two rounds, every answer the recommended option:
- **The server starts at ready-up, and the draw is shown while it does.** The service makes the draw's seed the moment a lobby starts; every client draws the same bracket from it (a `Tourney` is plain data) and plays the reveal over the menus while Azure starts the server, which draws it again from its orders. No server time is spent on a lobby that never fills.
- **Between matches: the Reckoning (about 10 s), the bracket, then the next match's riders press READY**, and whoever is still unready rides 30 s later, as on any dedicated server. Spectators cannot hold anyone up.
- **The lobby page is one column, as the Pavilion:** the eight places, then the rules, then the status line and READY.
- **A public lobby's grade is the middle person's tier** (the lower median), an unranked person counting as Knight: Page and Squire are a Village Fair, Hedge Knight and Knight a County Tourney, Banneret a Royal Tourney, Champion a King's Joust.
- **The titles:** **Grand Champion** (win one), **So Close** (runner-up once) and **Bracket Tourist** (enter ten).
- **The camo for a first win: Laurel and Laurelled**, a horse and rifle pair in muted olive green and old gold.
- **The trophy: the Grand Crown**, a crown rather than a cup, on a shelf row of its own.
- **At the end: push, tag v0.27.0, run Deploy prod, and ride a Grand Tourney on prod** from the check's headless players, on an admin test server so the queues stay closed.
- Taken as defaults, and said so:
  - **The service holds the lobbies**, in memory beside the queues, over the queue's WebSocket.
  - **A private lobby's code is the service's**, eight characters in the Open Field code's look; a Steam lobby carries only the invites, its data naming the code.
  - **One person per machine**, on their own Steam account. Couch pairs are M28's, and casual 2v2 only.
  - **Joining a lobby leaves the joust queues**, asked first ("Leave the queue?"), as an Open Field room does. Leaving the lobby page leaves the lobby.
  - **The private leader's rows are the single-player setup's** that fit eight 1v1 entrants: grade, final, third place, season, weather, hour, landscape, terrain, ammo and rounds a pass. A leader who leaves hands the lobby to the next person in.
  - **A no-show is a dropout**: a knight rides the place of a person who never arrives, and only a tourney nobody arrives at is void.
  - **A replaced person's entrant becomes a knight's**, rolled against other knights like any knight. Their placing is the round they had reached.
  - **One report, at the end**, with every person's placing. A server that dies voids the tourney online; each client's own record keeps what it saw.
  - **The tourney's lifetime is 3 hours.**
- **Changed during the build, said so:** a private lobby's invite is **Steam's game invite carrying
  the code** (`inviteUserToGame`, "+qsj_grand CODE"), not a Steam lobby as a door: one call instead of a
  lobby to keep, and the stand-in Steam can model neither, so it is a hand test either way. A code taken
  during a match waits for the menus.

**What the build found:**
- **A match that a dropout's knight left to two knights rode on for minutes**, low-tier knights
  jousting while everyone watched. Knights' own matches are rolled everywhere else, so such a match is
  now rolled the moment it becomes one, with its round, and the bracket comes up three seconds later.
- **The client's mirror stopped on its first word** - "Trying to assign an array of type Array to a
  variable of type Array[int]" - from `lineup = [me] if me >= 0 else []`: a conditional array literal
  is untyped. The second time this project has paid for it. Built typed now.
- **Re-seating a rider builds it new hands.** Between matches the server seats each match's riders
  afresh; the view then makes a new `LocalPlayer`, connected to netfox's tick after any bot already on
  the rider, so a check's bot hands were overwritten by an idle keyboard from the second match on: the
  rider never fired, and lost. A person has only their own hands, so only the checks were wrong; the
  driver gives each ride fresh bot hands.
- **The checks' players wrote into the player's own save.** The command-line ticket plan skips Boot,
  which is where `--stats-path` is read, so early smoke runs recorded their matches into the real
  `progression.json`. Found because the record would not count a win (every run reused one match id,
  and the first run's "Top 4" stood). Reconstructed from the server logs and taken back out by hand;
  the driver now never falls back to the real save (SYSTEM_CHANGES.md, v0.27.0).
- **A new camo would have moved the locked roster.** The knights draw their camos from the library,
  so adding Laurel and Laurelled changed `roster.json`; `roster_test` caught it. The Grand Tourney's
  pair is kept off knights, as the Long Road's is.
- **A game server's log goes with its container**, which the sweep removes, so `tools/grand_check.sh`
  follows each server's log while it lives.
- **A press could fall into the gap before the service's hello.** The online pages counted the link as
  up the moment the socket opened, before the hello had said whether this build may queue, so for that
  moment they read "Update the game." and ignored FIND. The check's fastest player pressed in it and
  its press was lost. The pages read "Waking the lists…" until the hello (`Online.greeted`), the joust
  queue pages included.
- **Measured on Compose** (`tools/grand_check.sh`, stand-in Steam, servers through the Docker socket):
  1,000 draws for each count of people from 2 to 8 never put two people closer than the bracket allows
  (in 0.1 s); four people find one public lobby, the one who never readies is removed 60 s after the
  rest with "Removed: not ready in time.", and the other three ride; one vanishes in his first match
  and a knight takes his place 60 s later, his match rolled once it was two knights; every bracket each
  client printed is one the server published, the draw shown over the menus is the server's, and the
  service holds every placing ("left", 8, for the dropout). A private lobby joined by its code rides
  under its leader's Village Fair with a third-place match. The M20 tourney check still passes.
- **Deployed to prod on 2026-11-20** by the Deploy workflow (4 min 33 s, the `Grand` migration
  included), and `tools/azure_check.sh prod` passed with its new section 8: **a Grand Tourney ridden to
  its ceremony on Container Instances** from this machine over the internet, on an admin test server
  (34 s from asking to ready), both players printing the same final bracket as Azure SQL holds
  (`cc807b5e7fdc`), with their placings (champion and runner-up). The server shut itself down after its
  linger. The Grand Tourney's switch was left **closed** on prod, as the queues are: opening it is the
  user's call (BUILD.md step 11).

- **Seven things only the pictures showed** (`tools/grand_shots.sh`, 20): the lobby's "Ready in 0:42
  or be removed" and its rules sat under the fold behind eight full-size rows (the countdown is in the
  header now, and empty places are lines); a tourney code on every page, which means nothing online
  (gone); the final bracket's empty status line (it names the champion); the Grand Crown a speck on
  the shelf (larger); the ceremony sweeping the empty lists in a staging where the champion had not
  ridden the final; the spoils counting a record not yet written in that staging; and, older than M27,
  the Armory leaving "Not earned yet" on screen after stepping from a locked camo onto an owned one.

**Settled at Start M28 (2026-11-20).** Twelve questions in three rounds, every answer the recommended option:
- **A duo is a party under a code, invited by Steam.** The service holds the party, in memory beside
  the queues, under an eight-character code in the Open Field code's look. INVITE A PARTNER sends
  Steam's game invite carrying it ("+qsj_party CODE"), as M27's private lobbies do, and a code field
  joins by hand.
- **Either member queues or cancels for both, and either may press SWAP.** The inviter starts as
  primary. Each still answers their own accept prompt.
- **A solo may sit in the 1v1 and 2v2 queues at once**, in casual and ranked, and the first match found
  takes them out of the rest, as M26's both-at-once. A duo queues 2v2 only.
- **A couch pair joins on the page:** on CASUAL JOUST with 2v2 picked, a second pad's START joins as
  the partner, as the in-match local join does, under that player's profile name.
- **Roles are firm for 30 s, then anyone.** For a solo's first 30 s only compatible solos are teamed
  (PRIMARY with SECOND, or anyone with EITHER). After that the longer waiter has their pick and the
  other takes the free seat.
- **A duo meets a duo if one turns up within 30 s**, then takes a team of paired solos.
- **Two lone solos in casual face each other**, each with a knight second, once both have waited 60 s.
  A match beats a wait. A lone person or a lone duo never faces a team of two knights.
- **Ranked 2v2's leaver** (M24's default, confirmed): the side rides a rider short, and forfeits once
  nobody is left on it. The leaver takes a loss. **Their partner is spared**: their rating moves on a
  win but not on a loss.
- **A 2v2 is as long as a 1v1:** casual first to 3, ranked first to 5.
- **The Grand Tourney's 2v2 brackets:** an odd solo gets a knight second (the plan's default,
  confirmed), and **a couch pair may enter as one team**, since the Grand Tourney is casual.
- **The 2v2 killcam is fixed for the dead only.** A mid-round death's killcam plays only for the
  player who died, who has nothing to ride; the living ride on. The round's last kill plays for
  everyone, as before. (Seen at v0.18.3 and left until now.)
- **At the end: push, tag v0.28.0, run Deploy prod, and ride a 2v2 on prod** from the check's headless
  players on an admin test server. The queues and the Grand Tourney stay closed on prod.
- Taken as defaults, and said so:
  - **The 2v2 queues ride their mode's switch:** casual 2v2 opens and closes with casual, ranked 2v2
    with ranked.
  - **A party lasts until a member leaves it**, across matches and REQUEUE. A party in a Grand
    Tourney lobby is one team, and either member's FIND or JOIN takes both.
  - **A decline takes the decliner's partner out with them** ("Partner didn't accept."); everyone
    else goes back to the front.
  - **Ranked 2v2 weighs teams by their mean mu**, inside the same widening window as 1v1. A duo may
    queue ranked whatever the gap between its two ratings.
  - **The 2v2 ladder is its own:** five placements, the same tiers and divisions, a top 100 of its
    own. A 2v2 match's stand-in knight rides at the leaver's 2v2 tier, Knight for the unranked; a
    casual knight second at the solo's.
  - **A spared loss is not counted** towards the partner's games or record.
  - **A couch pair is one account in two chairs** (slots 0 and 1), recorded once on the account with
    the seat "pair". Ranked refuses it: "Ranked needs a Steam account each."
  - **A knight second takes whatever seat the solo did not pick**; for EITHER, the solo rides primary.
  - **The Grand Tourney's 2v2:** FIND A TOURNEY gains 1v1 and 2v2, each its own public lobbies, and a
    private leader's rules gain TEAMS. Eight teams, up to sixteen people. Solos are paired at the
    draw by the queue's role rule, then in the order they came in. The grade is the middle person's
    2v2 tier. A person who drops is replaced by a knight in their own chair; a team with nobody left
    becomes knights, rolled like any.
  - **Discord:** "In the 2v2 queue", "Casual 2v2 · Rain, dusk", "Ranked 2v2 · Knight II · Rain, dusk".

**What the build found:**
- **A couch pair did not fit the schema "that stores teams from the start".** A match player is keyed by
  match and account, and a couch pair is one account in two chairs. Rather than change the key, the
  pair is one row, its seat "pair", its second player named only in the server's orders (they have no
  account to record). So 2v2 needed no migration after all - the plan's claim held, with a footnote.
- **A couch pair's match was voided as a no-show 90 s in, naming nobody.** The server counted who had
  arrived by account (two) against the orders' seats (three: the pair holds two), so it waited for an
  arrival that had already happened. It counts accounts now. Found by `tools/team_queue_check.sh`
  section 3, mid-round, the riders still riding.
- **The lobbies and the queue could have locked each other.** The queue asks the lobbies whether a
  player is in one while holding its own lock (M27); 2v2's lobbies asked the queue for a player's
  party while holding theirs. Found reading the code, before it ever hung: the lobbies now read the
  parties from a snapshot the queue replaces whole after each change, taking no lock.
- **A solo was drawn as a couch pair, with a partner called "<null>"**, on every client and not on the
  server. The service's draw names every field for everyone, null where there is nothing, and the
  client's `str(null)` is "<null>"; the server reads its orders, which leave the field out. So the
  bracket shown while the server started was not the one it rode. Found by `team_queue_check` section
  4 ("Jo & <null>"); a unit test now draws from the service's nulls and its silence alike. **And the
  server had the mirror of it:** its orders ran an empty guest through `Room.clean_name`, which names
  the nameless "Rider", so the server drew Jo as a couch pair with a partner called Rider. A unit test
  draws the same bracket down both paths now.
- **A party has to outlive a match.** The client closes its queue socket 20 s after the online pages
  close, and the service drops a member whose connection is gone past the queue's grace. A party now
  keeps the socket open while it exists; a member who quits the game is let go after the grace, and
  their partner is told "Your partner left."
- **A replay hides the live riders from every window at a machine**, since the ghosts are drawn where
  the riders are. So the dead player's mid-round killcam can only play where nobody else there still
  rides: a couch pair whose partner rides on sees no killcam until the round ends.
- **A 2v2 Grand draw gave each knight entrant one knight**, the 1v1 draw's habit, until the unit test
  that every knight entrant is a pair caught it. Single player's draw always took two.
- **What only the pictures showed** (`tools/team_shots.sh`, 21): a "Your partner" heading with nothing
  under it while a solo waited; a blank line where the knight's countdown sits when it has nothing to
  say; "Ranked + Ranked 2v2 · In queue 0:33 · 7 searching" wrapping (the page names the mode, so the
  line says "1v1 + 2v2"); 2v2 history lines cut short ("Squi…", "2v2 · " in front and "Partner left. No
  loss." behind), now "vs Ysolde & Odo · 5 — 3 · Win · Squire I ↑" and "· Spared", the partner in the
  help line; the banner's "Waiting for your opponent…" over a 2v2; and a seated couch pair still
  offered INVITE A PARTNER and a party code. Also a staging fault, not the game's: the roster frees a
  seated pad that is not plugged in, so the check only kept its couch partner by pressing FIND in the
  same frame. `DeviceRoster.keep_unplugged`, set only by the checks and the pictures, keeps it.
- **Measured on Compose** (`tools/team_queue_check.sh`, 80 ms / 5%): the duo queued at 14:49:35 and
  was found at 14:50:05, the 30 s it waits for a duo; Gil queued alone at 14:52:29 and was found with
  a knight second at 14:53:29, 60 s. A ranked 2v2 between champion bots ran 107 s, 5 - 0. All four
  ratings matched openskill.py replaying the match with teams, to three decimals. The final run passed
  all four sections in one go, and M24's, M26's and M27's checks, the menu walk and 943 gdUnit cases
  passed beside it: nothing older moved.
- **Deployed to prod on 2026-11-20** by the Deploy workflow (4 min 36 s; no migration), and
  `tools/azure_check.sh prod` passed with its new section 9: **a 2v2 on Container Instances**, four
  headless riders from this machine over the internet, each in the chair its ticket named (0 to 3),
  one digest in Azure SQL (`b5a64fc185b3`), the server ready 37 s after asking. The Grand Tourney's
  and ranked's switches were left closed. Casual's was already open: an admin opened it on prod at
  02:18 UTC that day, before M27's deploy, and it was left as found.

**How it is meant to be built.** This comes from a read of v0.22.1; the build sessions settle the rest.

- **The server's composition (M24).**
  - `TournamentGrounds._ready` takes `local_players = maxi(1, …)` (line 119). The dedicated branch builds only Arena, MatchSim, Room and the two directors, **at the same node paths**, since RPCs are addressed by path.
  - It skips the splitscreen manager, the shot view, the mixer and arena audio, the heralds, the recorder and killcam, the pause menu, the camo dresser, the debug overlay, and `StatsTracker`. The tracker's `_save` would otherwise flush `user://progression.json` every round on a server.
  - `Engine.max_fps` is set explicitly, since `SettingsApply` normally sets it.
- **Seating (M24).**
  - `seat_locals`, `seat_waiting` and `_seat_local_players` assume the host has players. A `seat_people({token: target})` generalises `seat_locals`.
  - `_on_peer_joined` deals a chair before identity is known, so a matchmade session seats only after the ticket checks out.
  - The Room's START becomes the server's own: everyone seated and ready, or a timeout.
- **The absent rider (M24).**
  - `_on_peer_left` vacates the chair today, which makes the rider unhittable (`lag_compensation.gd`) and the lane abandoned after `ABANDON_GRACE_TICKS`.
  - An `ABSENT_PEER_ID`, like `BOT_PEER_ID`, keeps the chair occupied. The input is cleared to neutral, and a per-chair deadline runs 3,600 ticks.
  - `_reclaim_seats` takes ABSENT as well as NOBODY.
  - The client reuses `HostMigration`'s dialling (`NetClock.rejoin`), and `_on_server_disconnected` gains a "reconnect armed" branch.
- **Ready means ready (M24).** `CONNECT_TIMEOUT` is 10 s, so the service gives out a server's address only once the server reports its session started, not when Azure says the container runs.
- **`SteamTransport` (M23).**
  - `address_of` answers a steam64, and `watch` shortens Steam's timeout to about 2 s, as `_tighten` does for ENet.
  - `NetClock` names ENet in its `host`/`join` defaults, `_rebuild_link` and `is_closed()`. `_remember_link` has to record the carrier, or a migrated Steam session comes back up on ENet.
  - `HostMigration._apply_order` drops a port of 0, so Steam peers carry a nominal port.
  - Steam picks its own new lobby owner, so whoever M9 elects calls `setLobbyOwner`.
- **The client (M26).**
  - An `Online` autoload after `NetClock` holds the Steam identity (with `--fake-steam=` for the checks), the HTTP and WebSocket client, and the queue: idle, queued, found, server ready, joining.
  - The banner is a CanvasLayer above the pause menu and Connecting, processing always.
  - The accept prompt is pushed onto whichever stack is on screen, never a second one. During a local match it opens the pause menu first, which takes the riders' hands off.
  - The join is a `Boot.launch({"mode": "matchmade", …})`. Leaving a local match for it reuses `TourneyDirector.withdraw` and `RoadDirector.save_and_quit`, with `MenuMemory` carrying the launch across.
- **Results.** A server-only report listens to `Room.results_ready`, adds the match id, the account ids from the tickets and a reason (complete, forfeit or void), and POSTs it. Tourney placings come from `Tourney.placing` as the director records each ride.
- **The tourney (M27).**
  - Clients get a mirror of the director (`_rpc_tourney`) to build the bracket pages from.
  - `Tourney._draw`, `person_entrants`, `lineup_for` and `targets_for` assume at most two local people. They generalise to entrant → token.
- **The checks.** Each milestone has its harness in its row. Automated checks use a stand-in Steam identity over ENet; real Steam-to-Steam play, PC against the Deck on its second account, is tested by hand. Docker counts as load for the timing-sensitive net checks.

### First person (M29)

**Why.** The brief (TODO.md): "Instead of being in third person while unscoped, I want the riders to be in first person. This should also change the aiming from the current way, to a standard first person crosshair aiming style like in Counterstrike or Call of Duty."

What the code did at v0.28.0, read before any question was asked:
- **The riding view is an orbit.** `CameraRig` sits 7.8 m behind and outboard of the rider, damped, and blends onto the sight as the scope comes up.
- **So the hip cue is off-centre.** The cue is a small cross with the cone ring round it (`scope_overlay.gdshader`). It hangs where the shot line crosses the screen (`CameraRig.aim_uv`), about 26° away from where the camera points.
- **The view lags and steps.** It reads the simulated aim, which `LocalPlayer` wrote two ticks earlier (`rollback/input_delay = 2`), so it moves in 60 Hz steps about 33 ms behind the mouse. The orbit's damping hid both.
- **Magnetism is everyone's.** It applies at the hip and to mouse players, not only pads (`AimAssist`, from `LocalPlayer._advance_aim`).
- **Shots leave from the sight**, at chest height: 2.12 m, or 2.70 m for a 2v2 primary over its second. The head is 0.74 m higher.

**Decided at planning (v0.28.1, 2026-11-20), before any of it was built.** Asked as 27 questions over 7 rounds. Where an answer was typed rather than picked, it is quoted:
1. **The plate's window:** "Slit for the second. A translucent panel in the plate that very slightly obscures vision so that the primary can still see through it, but it is still protecting the primary and has a very small impact on visibility. At night the translucent panel should be more see through to compesate for the darkness."

| Area | Decision |
|---|---|
| Third person | **Gone from riding.** Every rider's own view is first person, scoped or not. Third person survives only in cinematics: the attract joust, the tourney ceremony, the Long Road's ride and capital, the lobby's cinematic spectator, the spectator's chase toggle and the bullet cam |
| What you hold | **The rifle in gauntleted hands**, at the hip and wearing the camo, raised to the eye over the scope-in; then the overlay takes over |
| Crosshair | **A dynamic CoD-style cross at screen centre.** Its gap shows max(cone, sway), the quantity the ring shows today. It **dims** while the rifle cannot fire (the bolt cycling, the chamber empty). The hit marker sits on it. A second, with no rifle, gets a centre dot |
| Hip cone | **Unchanged at 6°**, and so are the scope's 260 ms, the 180-280 ms window, 75°/14° and the bolt worked unscoped |
| Where the eye is | **In the helm, and it is the shot's origin.** Hip and scoped shots both leave from the eye. Asked first as "hip shots from the eye, scoped shots from the sight"; asked again when that meant a 0.74 m drop on every scope-in, and settled as "raise the sight to the eye" |
| The turnaround | **The view turns with the horse.** Aim stays relative to the heading. The wheel is **eased in and out** over the same ticks |
| How far you look | **Pitch ±85°** (was −30° to +25°). Yaw stays ±170° |
| Motion | **A steady eye; the rifle and hands bob** with the gait. Leaning adds **a cosmetic roll of about 8°**. **No visor or shades frame** |
| Aim assist | **Magnetism for pads only, hip and scoped.** The mouse gets none. The numbers are unchanged |
| The killcam | **The killer's eyes up to the trigger, then a bullet cam** behind the round to the hit, slowing into slow motion at the end |
| Dying | **The view falls with your body**, then the killcam |
| Spectating | **The ridden-along rider's eyes, with a button for a chase camera** |
| Your own body | **Torso and legs drawn; the helm and the body's own arms left out**, because the hands in the view replace them |
| Other riders | **The rifle at the hip, shouldered as they scope**, with arms that follow it and a torso that twists with the aim. **Arm hitboxes follow the drawn arms** |
| The second's plate | **Steered on the second's riding keys**, so its eyes are free. **New art, seen by everyone:** a vision slit for the second and a lightly tinted window for the primary, clearer at night (the quote above) |
| Splitscreen | **A setting, top and bottom by default**, with side by side still offered |
| Settings | **A crosshair editor, CS-matched mouse sensitivity, scoped sensitivity, and viewmodel bob and field of view**, plus the couch split |
| Bots | **Unchanged: they never fire from the hip** |

**Settled at Start M29 (v0.29.0, 2026-11-20).** Seven questions in two rounds, on what the plan left to Start M29 or did not show the cost of, and an eighth during the build when the arms turned out to cover the body:

| Area | Decision |
|---|---|
| The crosshair's colour | **CS green** by default (offered: white, today's cream, CS green, yellow), with a dark outline so it reads on sky and on sand |
| Viewmodel field of view | **50-90°, default 68** (vertical degrees, as the hip's are: about 95° across a 16:10 screen) |
| The chase toggle | **V on a keyboard, Y on a pad**: a new action, `view_toggle`, on the Reins as "Chase camera" |
| A new install's mouse aim | **0.55, today's feel** - about 94 cm a full turn at 800 DPI. Asked with the number beside CS2's default of 1.25 (about 42 cm), because the plan's "12 becomes 0.55" is slow on Counter-Strike's scale; a saved file still divides by 22 |
| Other riders' torsos | **Half the aim, up to 60°** ([constant Hitboxes.TWIST_SHARE], `TWIST_MAX`) |
| The crosshair presets | **Medieval names:** Herald (the dynamic cross, the default), Pinprick (a dot), Lancer (a static cross and dot), Banner (a large, thick cross) |
| Reduced flashing and shake | **Also takes the lean's roll off**, as well as turning the fall into a fade |
| How arm hits work (asked during the build, with the numbers) | **An arm only catches a round that would otherwise miss the body.** Once the arms followed the rifle they hung in front of the chest, and shouldered the support hand stood in front of the face: from straight ahead they covered 51% of the reachable chest at the hip, and 40% of the head and 50% of the chest scoped, against 0% and 9% for v0.28's arms out to the sides - and the bot check's duel landed 20 hits of 20 for 12 grazes and one kill. Lowering the hip carry did not help (48-49%), because the upper arms hang in front of the chest. Offered beside it: solid as drawn, solid at half the radius (24% at the hip; 17% of the head and 25% of the chest scoped), and v0.28's volumes with only the drawing following. So a ray through a rider's head or torso is resolved against them and never its arms ([method Hitboxes.consider_seat]); the arms take what passes beside the body, where they are drawn |

**Fitted by render at Start M29**, where the plan said the pictures would decide:
- **The eye** is (0.04, 2.85, −0.02) seat-local: behind the helm's band of shades (2.85-2.88 m), 1.3 cm off the head's centre, 4 cm to the rifle side. The plan's "about 2.84" became 2.85 to sit on the band. A second's is 2.35 m.
- **The world rifle's hip**: its scope's centre at (0.12, 2.15, −0.15), carried round the body by the aim's yaw so a rider aiming behind holds it there and not through its chest; shouldered on an eased curve to the eye by a blend of 0.625 ([method Hitboxes.carry], `shoulder_for`).
- **The arms**: shoulders at (±0.26, 2.42, 0.06) turned with the torso, 0.36 m to the elbow and 0.38 m to the hand, the hands on the pistol grip and the fore-end, the elbows bent down and out. In the rewind each arm is **two capsules**, upper arm and forearm, radius 0.12, in the old order; a rider without the rifle keeps the old rest pose, each arm cut at its middle, which is the same volume.
- **The slit is cut through the window**, not beside it: the window spans the plate's top band, 0.96 × 0.21 m, tinted (0.32 opaque by day, 0.10 at night, on the sun's energy), and the slit is a 0.60 × 0.07 m opening in its middle - so the second looks through the slit wherever the plate stands on its arc, and the primary through either.
- **The viewmodel is not a second camera.** It is drawn through the view's own camera, shrunk toward the eye by 0.15 (a perspective projection cannot see that) and squashed across the view by tan(fov/2) / tan(viewmodel/2), which is exactly what drawing it at its own field of view would do. So it sits inside the nearest quarter-metre, in front of anything but the helm the eye is inside, and costs a view its meshes and nothing more. At the hip the scope's centre is at (0.21, −0.22, −0.30) in the eye's frame, toed out 0.03 rad and canted 0.10; the arms are drawn at 0.55 of the volumes' girth, from shoulders closer in than the body's. It is hidden once co-axial (a blend of 0.625), because the receiver below the open scope tube would otherwise cross the glass.
- **The bullet cam**: the whole range in 0.24 s, then the last 5 m over 0.36 s, the replay held at the fire tick through the flight and run at 0.3× through the hit, back to full over 0.5 s. To fit M3's 3 s hold the lead-in is cut to what is left (0.6-2.0 s) and the trail is 0.6 s, which covers the victim's slump, topple and landing at a 0.5 s reseat. For a player who died here the replay waits 0.5 s while the view rides the falling helm.
- **The glass in a stacked half** is 0.62 of the half's height, against 0.42 alone.
- **The mouse** is read as `screen_relative`. The project has no stretch mode, so it equals `relative`, and the ÷22 migration keeps a player's turn per inch exactly. Whether the OS accelerates captured motion was not measured: that needs a hand on a mouse, and it stays a risk below.

**One thing was not asked, because the brief decides it: the view leads the tick.** CS and CoD turn the view the frame the mouse moves and fire where the crosshair is drawn. So M29 does both (below). Asking would have been asking whether the brief meant it.

**The view (`CameraRig`).**
- **An eye, not an orbit.** The camera stands at the mount's transform times `Rider.sight_offset_at(tick)`, which is now the eye. It looks along the aim with sway, at `RifleTuning.fov_for(blend, hip_fov)`. Scoping in is a zoom and nothing else moves the camera.
- **Retired:** `position_lead`, `basis_lead`, `_third_position` and the orbit damping, and with them `aim_uv` and `_track_shot_line`. The shot line is the screen's centre at every blend. The reticle was moved onto the shot line at M11, because the orbit's centre never agreed with it; the orbit was the only reason it was not the centre.
- **Kept as a chase mode.** `orbit_at`, damped as today, is the spectator's toggle and the place `tools/world_check.sh` stands its chase poses.
- **The lean's roll is the view's alone.** About 8°, a share of the mount's. The aim has no roll and a roll turns the frame about the very ray the crosshair marks, so the crosshair stays the shot line.
- **The eye does not bob.** The gait's nod and bob are `MountArt`'s and never the mount's transform, which the camera rides. The viewmodel takes the bob.
- **No visor frame.**

**The eye is the sight (sim).**
- **`RifleTuning.sight_offset` moves to the eye:** from (0.22, 2.12, −0.42) to (0.04, 2.85, −0.02) seat-local, inside the head sphere, fitted by render at Start M29 (above), the way M11 fitted the banner.
- **What that moves:** 1v1 shots leave 0.72 m higher, 0.18 m further in and 0.40 m further back. A 2v2 primary's leave 0.14 m higher.
- **`sight_offset_raised` and `Mount.sight_is_raised_at` retire.** The eye clears the crouched second's 2.53 m top by 0.31 m, so the formation no longer moves the origin. The M5 note that the raised sight is a function of the formation becomes history.
- **A second looks from its own eye**, about 2.34 m: the same point through its seat offset. Its glass looks from there; `Spyglass` already ranges from the head.
- **The neck rule holds, by arithmetic.** M3 found a level shot at the chest centre is the horse's (`CHEST_POINT`). From 2.84 m at a chest 140 m off, the round descends about 0.8 m over the range, so it crosses the target's neck, a metre short of the chest, only about 6 mm higher than it reaches the chest. The horse still takes it. The build A/Bs every net check against v0.28.0 before believing this.
- **Shooting through your own team is unchanged.** `LagCompensation` skips the shooter's lane entirely, so a round from the eye passes through its own plate and second. Bots aim from their sight, which is now the eye, through the same `sight_offset_at`.

**The view leads the tick.**
- **The rig reads `LocalPlayer`'s live aim for a rider this view drives**, every frame:
  - the aim last sampled into a tick;
  - plus the mouse motion `InputDevice` has accumulated since, read without taking it;
  - plus the stick integrated over the frame;
  - clamped as the sim clamps.
  Magnetism stays a tick-time adjustment.
- **A click fires along the aim drawn on its frame.** `LocalPlayer` latches the view aim with the pull, and `MatchSim.fire` builds the line, the local prediction and `_rpc_fire` from it rather than from `rider.aim_yaw`. The host already takes a shooter's aim and only clamps it (`_resolve_authoritatively`). The fire tick's scope time, origin and speed are unchanged, so the bounds on them are unchanged.
- **What lags is what other people see:** the sim's aim, two ticks behind as ever. That drives the drawn arms and rifle, the Buckler and the arm hitboxes.
- **Remote and replayed aim is interpolated** between ticks for the spectator's eyes and the killcam, which would otherwise step at 60 Hz on a faster screen.
- **Aim is reset to forward when a rider is placed.** `LocalPlayer` kept its own copy across `Rider.place`, so a new round began looking wherever the last one ended.
- **Magnetism is a pad's.** It is gated on `device.is_keyboard()` in `_advance_aim`, at the hip and scoped, with today's numbers. It has applied to the mouse since M2. [Notable Risks](#notable-risks) has carried "Magnetism tuning makes mouse or controller strictly better" since M2, and this removes the mouse's half of it.

**The crosshair (`ScopeController`, `scope_overlay.gdshader`).**
- **Four lines at the centre** replace the hip mark and the hip ring. The gap is `_ring_radius(max(cone, sway))`, today's ring arithmetic, so it closes over the first 180 ms of a scope-in. It fades as the overlay fades in, as the hip mark does today. The scoped ring is unchanged.
- **It dims while the rifle cannot fire:** the bolt cycling or the chamber empty. The HUD's UNSCOPE / BOLT / EMPTY stays.
- **The hit marker** stays on the host's answer, centred.
- **A second gets a centre dot**: no cone, because there is no next shot.
- **The editor** feeds the shader's uniforms (colour, length, thickness, gap, dot, outline, dynamic or static).

**The viewmodel (new: `scripts/client/viewmodel.gd`).**
- **Gauntleted hands and the M200**, generated like every model (`KitArt`, `tools/gen_art.gd`) and dressed with the profile's camo by the `CamoDresser` rule.
- **One per view.** It is drawn on that view's own render bit (14 or 15, by slot) at its own field of view (the setting), and never clipped by the world. The build picks how (a vertex trick or a second camera) by what it costs a Deck.
- **The hip pose rises to the shoulder over the scope-in**, with the scope tube co-axial with the eye by a blend of about 0.625 (160 ms), before the window opens. That is what `position_lead` did for the camera. Inside the open-ended tube, back-face culling makes it vanish, the trick M11 settled.
- **It bobs** with the gait (`MountArt`'s phase), unless the setting turns it off. **The bolt is worked** on the cycle. **A second holds a spyglass** (new, generated), raised to its eye on `scope`.
- **Tracers start from the drawn muzzle**: the viewmodel's for your own shot, the world rifle's for anyone else's. The round itself leaves the eye. A tracer is drawing, as it always was.

**Your own body, and the cull layers.**
- **The layers in use at v0.28.0:** 0-1 shared; 2-5 each seat's body (all of `KnightArt` and `RifleArt`); 6-7 each lane's banner; 8-9 each lane's plate; 10-13 each view's weather. A camera cleared its own rider's body, banner and plate bits past `hide_own_parts_blend` (0.25).
- **`KnightArt` splits into helm, arms, and torso with legs** (the Long Road's great helm with the helm, its breastplate with the torso).
- **The body bit keeps what the eye is inside or the viewmodel replaces:** the helm, the arms and the world rifle. An eye clears it at every blend.
- **The torso, legs and the Buckler move to the shared layer**, so looking down you see your chest, your legs in the stirrups and your horse.
- **Your banner** is drawn unscoped and cleared scoped, as today.
- **Your own team's plate** is drawn at the hip, where its slit and window make it see-through. It is cleared under any glass (v0.18.3 kept): a plate in front of a 14° view is a wall whatever is cut in it.
- **Viewmodels take bits 14-15.** Each camera clears the other view's, and every camera that is not a view's eye clears both. That makes 16 of Godot's 20 layers.

**Other riders.**
- **At v0.28.0** the torso is one rigid mesh, with arms laid along the fixed `Hitboxes.ARMS`. Only the helm turns, and the rifle is drawn at the sight turning through ±170° while the arms stay put.
- **From M29 the world rifle sits at the hip and is shouldered with the scope blend**, its scope at the eye. The arms (upper arm and forearm each) follow its grips, and the torso twists with the aim yaw, by half up to 60° (settled at Start M29).
- **Arm hitboxes follow.** A function of aim yaw, aim pitch and scope blend replaces the constant `ARMS`; the radius stays 0.12 and the ray order is unchanged. **Amended during the build:** an arm only catches a round that would otherwise miss the body (the eighth question above), because the arms held on a rifle cover half the chest and, shouldered, 40% of the head. `HitboxHistory.SeatSample` already keeps `aim_yaw`, `aim_pitch` and `scope_time`, so the rewind needs no new field. The drawn arms are built from the same function, as the plate's extent is `SHIELD_HALF`. An arm is a graze, so a graze is what is at stake.

**The turnaround.**
- **At v0.28.0** `Mount._advance_wheel` turns the heading at a constant π per `spin_ticks` (1.2 s, 150° a second), starting and stopping dead. In first person that is the whole view.
- **Eased from M29.** The rate becomes a function of the angle still to turn, floored so it starts, and scaled so the wheel still takes `spin_ticks`. That keeps it a pure function of state, which rollback replays. By symmetry the crossing still falls at the half-turn.
- **Aim stays relative to the heading**, so the view turns with the horse and leaves the wheel facing down the new pass. `BotRider._inside_the_arc` is unaffected.

**How far you look.** `RiderTuning.aim_pitch_min_deg` and `aim_pitch_max_deg` go to −85 and +85, from −30 and +25. Yaw stays ±170°. `second_test`'s pin of the 25° rifle clamp moves with it.

**The second in first person.**
- **The plate leaves the aim.** `throttle` raises and lowers it and `strafe` swings it across: rates at `shield_swing_rate_deg` (slowed by wounds as today), through the same ±60°, held where they are let go.
  - **It still freezes while the glass is up**: the trade the role turns on.
  - The mount already ignores a second's riding inputs (`driver_seat_at`), so nothing new goes on the wire. `RiderInput.PROPERTIES` is unchanged; two fields mean something new for a second.
  - `BotRider._plate_aim` writes them instead of the aim.
- **Its aim is its eyes and its glass**: ±85° pitch, ±170° yaw. `Rider.clamped_aim_at`'s widening to the plate's arc retires.
- **The plate's art (new):** a steel frame, a vision slit and a lightly tinted window.
  - **Held level**, the plate spans 1.45 to 2.45 m about 0.9 m in front of the second, whose eye (2.34 m) is 0.11 m below its top edge.
  - **Raised fully**, it spans 1.93 to 2.93 m about 1.3 m in front of the primary, whose eye (2.84 m) is 0.09 m below its top edge.
  - **So both look through the same top band.** The slit is cut through the window (fitted by render at Start M29, above).
  - **The window's opacity follows the light**, clearer at dusk and dawn and clearest at night.
  - **Seen by everyone, and drawing only.** The plate's volume is still `SHIELD_HALF`, so a round through the slit or the window spends the plate.

**The killcam, the fall and spectating.**
- **The killcam.** The lead-in is the killer's eyes: the eye at the replay's tick, with the killer's viewmodel and crosshair and the aim interpolated. At the fire tick a **bullet cam** (new: `scripts/client/bullet_cam.gd`) rides the host's line from the origin to the impact, just behind the round. It slows into slow motion on the replay's own clock (never `Engine.time_scale`, which would reach the netcode) over the last few metres and the hit, inside the 0.8 s trail, and ends on the victim falling. 2v2 keeps M28's rule: the dead only.
- **The attract joust's trick shot** keeps its orbit round the shooter, and clears the eye's cull mask first.
- **The fall.** A dead player's view rides its helm through `RiderFall` until the killcam starts. The Reduced flashing and shake setting tames it to a short fade.
- **Spectating.** Ride-along (the room's late joiners, a dead 2v2 rider, the Grand Tourney's watchers and the knocked out) is that rider's eyes, crosshair and viewmodel, with the aim interpolated. A button toggles the chase mode.
- **No chair, no head.** A view with no chair takes the cinematic rig (`AttractRig`), not lane A's rider, whose head an eye would otherwise stand in. The audio listener (`ArenaAudio.ears`) follows whichever: the eye, or the chase camera.

**Splitscreen.**
- **A setting, Couch split: top and bottom (default) or side by side**, which amends M6's decision.
- **M6 refused to stack the halves for arithmetic**: `keep_height` at the same vertical field of view halves a 500 m silhouette's pixels in a 1280x400 half. Stacked with `keep_width` at the full screen's horizontal field of view (about 102° on 1280x800 at the default hip 75°), degrees per pixel are the full screen's. So a rider's height in pixels is too, at the hip and through the 6.25x glass.
- **What stacking costs is height:** about 42° tall at the hip, and a glass circle half the full screen's, because the overlay's ring is a fraction of the view's height. The pictures decide whether the glass grows in a stacked half, and the HUD is refitted to it.

**Settings (`settings.json` version 4, with a migration from 3).**
- **Controls:**
  - Mouse aim on Counter-Strike's scale: 0.022° a count times the number, so a CS player types in theirs. Version 3's value is divided by 22, so the default 12 becomes 0.55, and the range is 0.05 to 10.
  - DPI, default 800, used only for a cm/360 readout.
  - Scoped sensitivity: a multiplier on the zoom-scaled aim, 0.2 to 2.0, default 1.0. It is `scoped_aim_multiplier`, hidden until now.
  - The crosshair: a sub-page ([UI_FLOW.md](UI_FLOW.md) §4.6).
- **Display:** viewmodel bob on/off (on) and viewmodel field of view, 50-90° and 68 by default (settled at Start M29); and the couch split.
- **`fov_scoped` stays locked**, because the zoom is the mechanic.

**What stays:** the 6° hip cone and the accuracy curve; the scope's timings and the bolt worked unscoped; ammunition; aim relative to the heading; ±170° of yaw; magnetism's numbers; the bots, who never fire from the hip; the cinematics; the herald's NO-SCOPE.

**What the checks meet** (they lean on the orbit today):
- `tests/world/world_check.gd`'s 48 `rider_*` poses come from `orbit_at`. They become eye poses with ±85° of pitch, and the chase poses stay.
- `tools/world_shots.gd` and `weather_shots.gd` hand-copy the orbit eye, and `weather_check`'s hip view stands at 2.6 m. All move to the eye.
- `tools/screenshot.gd`'s frames, and `tests/client/own_plate_test.gd`, which is rewritten for the new layers.
- `rifle_test`'s sight and lean cases, `second_test`'s plate by aim, and `aim_assist_test`, which gains the device gate.
- Every `tests/net` harness aims through `AimAssist.aim_from` from the sight, which is now the eye.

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
native/                         # v0.13.6: qsj_native, the one C++ GDExtension
  qsj_native.gdextension        #   ships Discord's library beside the game
  src/discord/                  #   ported from nOSS: Discord's C ABI declared by
                                #   hand and loaded at runtime, so the build needs
                                #   no SDK and a missing library is just "off"
  thirdparty/godot-cpp/         #   submodule, 10.0.0-stable (nOSS's pin)
                                #   Linux: built with Godot's SDK (.tools/linux-sdk/,
                                #   GCC 13.2 for glibc 2.28) - v0.18.4
  bin/                          #   build output and Discord's library; gitignored
scripts/
  net/
    net_transport.gd            # interface
    enet_transport.gd
    steam_transport.gd          # M23 (built): Open Field over Steam (invites, lobby
                                #   codes, the relay); never matchmade play. A
                                #   stand-in (--fake-steam) carries the checks over
                                #   ENet on loopback with SteamIDs for addresses
    debug_latency_transport.gd  # delay/jitter/loss injection
    net_clock.gd                # tick loop + clock sync (netfox or custom)
    snapshot.gd                 # delta-compressed state serialization — not written:
                                #   netfox's own encoders do the wire format, and
                                #   match_state.gd covers the serializable snapshot
                                #   that host migration needs
    hitbox_history.gd           # per-rider ring buffer — of the rails scalars the
                                #   hitboxes are rebuilt from, not of transforms: six
                                #   floats a tick, and it cannot disagree with where
                                #   the rider was drawn
    lag_compensation.gd         # rewind + analytic ray tests
    host_migration.gd           # M9: the snapshot heartbeat, the succession
                                #   order, the election and the handover. Built
                                #   on match_state.gd, which was written for it
                                #   in the first commit
    room.gd                     # M15: the lobby room - people, names, chat,
                                #   kick and bar, START's countdown, the
                                #   results. Host-authoritative and sent whole,
                                #   like the seat mapping. In every arena at the
                                #   same path, dormant until there is a room.
                                #   Holds migration off while its doors are open
    lan_beacon.gd, lan_scout.gd # M15: a room announcing itself on the LAN, and
                                #   Join listening. Four ports, because Godot
                                #   cannot share one between sockets
  online/                       # M23: steam_link.gd (autoload SteamLink - identity,
                                #   the room's lobby, invites, friends, the Web API
                                #   ticket, Steam's keyboard on a Deck) and
                                #   lobby_code.gd (the eight-character code).
                                #   M24: the dedicated server's - dedicated_host.gd
                                #   (the director: tickets, the join window, the
                                #   ready cap, the absent rider's 60 s, forfeit,
                                #   the stand-in knight, void, the lifetime cap),
                                #   join_ticket.gd (HS256 tickets and the seat
                                #   token), server_orders.gd (QSJ_ORDERS) and
                                #   match_report.gd (the signed result POST)
                                #   M26 (built): online.gd (autoload Online - the
                                #   service's client: sign-in, the queue's
                                #   WebSocket, the accept prompt, the ladder's
                                #   reads, Discord's lines) and queue_banner.gd
                                #   (the strip on every page and over a match)
                                #   M27 (built): grand_host.gd (the Grand Tourney's
                                #   server: the draw from its orders, the cycle,
                                #   dropouts and their knights, one report);
                                #   Online gains the lobbies' ops and the draw
  sim/                          # AUTHORITATIVE — no rendering, no input polling
    match_sim.gd                # root of authority
    match_state.gd              # serializable snapshot (host migration + ranked)
    round_flow.gd               # CHARGE/CROSS/TURN/RE-ARM, as a timeline of
                                #   phases keyed to ticks rather than a current
                                #   phase - see the M3 note on rollback
    round_tuning.gd             # RoundTuning resource (phase lengths, the
                                #   turnaround) - added in M3
    match_rules.gd              # MatchRules resource: the choices a match is
                                #   played under, as opposed to its tuning.
                                #   Added in M3 for the ammunition supply; M4's
                                #   lobby is what picks them
    mount.gd                    # the horse: rails movement, throttle, lateral, lean,
                                #   the turnaround. One per team; from M5 this is
                                #   where M1's rails scalars live
    rider.gd                    # a seat on a mount: aim, scope, condition, and
                                #   either the rifle or the plate. Two per mount
                                #   in 2v2 (M5), one in 1v1
    rider_input.gd              # input properties, on their own node — see the M1
                                #   note under "Authority model" for why they cannot
                                #   share a node with state
    rails_path.gd               # lane path sampling
    arena_layout.gd             # ArenaLayout resource (lane, tilt, separations)
    rider_tuning.gd             # RiderTuning resource (every riding number)
    rifle.gd                    # accuracy curve, bolt cycle, the shot line
    rifle_tuning.gd             # RifleTuning resource (every rifle number) — added
                                #   in M2, matching rider_tuning.gd
    ray_math.gd                 # ray vs sphere / capsule / box / ground — added in
                                #   M2, split out of lag_compensation.gd so the maths
                                #   can be tested against hand-computed answers
    practice_range.gd           # the standing dummies, at each separation on the
                                #   ladder (M7). Never move, so both halves of the
                                #   shot path test them unrewound; a rider's volumes
                                #   and zones, and nobody's condition, so a hit on
                                #   one is a zone and a range and no consequence
    static_world.gd             # the arena as solid boxes, from ArenaLayout — added
                                #   in M2; arena_builder.gd raises its meshes from
                                #   this list, so what you see, what you ride into
                                #   and what stops a bullet are one set of numbers
    ammo_economy.gd             # distance-gated chambering
                                # shield.gd was never written. The plate is
                                #   Hitboxes.shield_plate, its pose follows the
                                #   second's aim through +/-60 degrees off
                                #   rider.gd's shield_yaw/shield_pitch, and it
                                #   is destroyed as a tick in damage.gd like
                                #   every other consequence (M5)
    seat_table.gd               # who sits in which of the four chairs: peers,
                                #   slots, and the tokens that outlive a peer
                                #   id (M5, rebuilt for M9)
    spyglass.gd                 # the second's range and lead readout. Added in M5
    damage.gd                   # wound model; from M22 the gear's outcomes (helm,
                                #   breastplate, heavy plate, iron will)
    gear.gd                     # M22: the Long Road's gear, perks, curses and trinkets
                                #   as Gear.Mods - arguments to the rifle, rider, horse
                                #   and damage maths, never writes to the tuning
    hitboxes.gd                 # zone definitions
  ai/
    bot_rider.gd                # what fills a chair nobody is in: rides, and in M7
                                #   also tracks, scopes, times the window and pulls
                                #   the trigger. Writes the same RiderInput a player
                                #   does and fires through MatchSim.fire, so the
                                #   simulation cannot tell. Host-side. Replaced M2's
                                #   target_rider.gd, which rode and never fired —
                                #   exactly where that file said M7 would plug in
    bot_difficulty.gd           # the three kinds and the firing bot's three tiers,
                                #   as a table of human limits: reaction, swing rate,
                                #   aim error, window timing, cover, range. Never a
                                #   hit roll (M7). Six tiers from M19, the three
                                #   old ones keeping their numbers and enum values
    bot_style.gd                # M19: the four riding styles, a layer over a tier
                                #   that changes how a bot rides and when it
                                #   shoots, never how well it aims
  knights/                      # M19: the field. Knight (one of the 128), Roster
                                #   (read from resources/knights/roster.json at
                                #   boot; an id is a shape check that reads
                                #   nothing), Heraldry (a device as one packed
                                #   integer) and RosterMaker (tools/gen_roster.gd's
                                #   generator, also run by the unit test)
  audio/                        # M11. Nothing here is authoritative and nothing
                                #   crosses the wire: every cue is derived from
                                #   signals the sim already broadcasts
    sound_field.gd              # pure: distance -> delay, level, pan bucket and
                                #   which of the two rifle recordings. A machine
                                #   with no ears can be asked what it would
                                #   have played, which is how the audio is
                                #   checked at all
    sound_bank.gd               # every sound by id, loaded lazily and never on
                                #   the match-startup path
    audio_mixer.gd              # the bus graph, the voice pool, and the held
                                #   starts that are the speed of sound
    arena_audio.gd              # sim events -> cues: shots, strikes, hooves
  client/
    local_player.gd             # input + prediction + reconciliation
    discord.gd                  # v0.13.6: autoload "Discord" - reads the current
                                #   scene every 2 s and hands Discord a status
    art_library.gd              # M11: every model, the numbers that fit it to
                                #   the hit volumes, and the rule that a machine
                                #   with no window loads none of it
                                # bone_pose.gd was M11's and went with the
                                #   skeletons at M12: a generated figure is
                                #   built already in its pose, so there is no
                                #   rig left to aim a joint on
    mount_art.gd                # M11: the drawn horse, galloping at the speed
                                #   the simulation says it is going, head held
                                #   down its own neck capsule
    rider_art.gd                # M11: the drawn knight, limbs solved against
                                #   Hitboxes
    kit_art.gd                  # M11: the rifle and the plate, built from
                                #   numbers because the shot path reads both
    herald.gd                   # M11: what gets said, what gets blown, and
                                #   which of two things is worth saying
    rider_view.gd               # one seat's visuals: the body, the rifle it
                                #   holds and the plate it swings. Called
                                #   remote_rider_view.gd in the plan;
                                #   interpolation turned out to be netfox's
                                #   TickInterpolator, on the mount
    mount_view.gd               # the horse's materials, the lane colours, and
                                #   the cull bits the scope and the killcam need
    aim_assist.gd               # client-side magnetism
    scope_controller.gd         # overlay, reticle, spread ring, hit marker
    shot_view.gd                # tracers and impacts — added in M2, and split from
                                #   the above because the tracer hangs off the
                                #   shooter's own prediction and the impact off the
                                #   host's answer
    camera_rig.gd               # 3rd person ↔ 1st person scope transition;
                                #   from M29 the eye, scoped or not, with the
                                #   old orbit kept as the spectator's chase mode
    viewmodel.gd                # M29: the hands and rifle (a second's spyglass)
                                #   in a view, on that view's own render bit
    bullet_cam.gd               # M29: the killcam's ride behind the round
    splitscreen_manager.gd
    camo_paint.gd               # builds the ShaderMaterial for a camo, cached
                                #   per camo and base colour (M8)
    camo_dresser.gd             # puts the published paint on the meshes: the
                                #   only node that can see both a chair and the
                                #   horse under it. Kept out of the arena scene
                                #   so tools/armory_check.sh exercises the same
                                #   rule the game does (M8)
  ui/
    kit/                        # M14: nOSS's page framework, ported and
                                #   restyled - UiKit (the palette, the one
                                #   theme refitted to whole pixel scales, the
                                #   rows), MenuStack, MenuPage, TabRow,
                                #   TabbedPage, ConfirmPage, PromptBar, Glyphs,
                                #   UiFx (the hitmarkers), Lines (every word,
                                #   from resources/ui/lines.json) and the
                                #   on-screen KeyboardPage
    room/                       # M15: what the lobby room puts over the arena -
                                #   RoomScreen (the page stack, the results held
                                #   for the killcam, the spectator camera, the
                                #   menu music), RoomPage, ResultsPage, ChatPage,
                                #   ChatLog and the ChatFeed shown mid-match
    menu/                       # M14: the main menu and every page behind it,
                                #   built by key (MenuPages) so a route can be
                                #   rebuilt after a match (MenuMemory, an
                                #   autoload); the AttractJoust and its
                                #   cinematic rig; the intro sting. The old
                                #   lobby.gd and armory.gd were deleted - the
                                #   lobby is the main menu, the Armory a page.
                                #   M16: ArmoryShowcase (the turning rider) and
                                #   BindingsPage (The Reins). M19: BotPickPage,
                                #   RevealPage, KnightBrowserPage, KnightCard, and
                                #   the Armory's THE ROLL
    tourney/                    # M20: TourneySetupPage (three tabs), the draw,
                                #   BracketView and its page, your road, the
                                #   spoils, TourneyCeremony and its CeremonyRig
    road/                       # M21: setup, the map and its parchment view, a stop,
                                #   a town, the choice, fallen, the capital and its
                                #   ceremony, the end, the spoils, the ride. M22: the
                                #   shop, the inn, an event's card, the den's game and
                                #   its animated table, a boss's spoils, the pack
    online/                     # M26: QueuePage (CASUAL and RANKED: the queue, the
                                #   top 100, history) and FoundPage (the accept
                                #   prompt, on whichever stack is showing)
    pause_menu.gd               # v0.13.1: the menu over a pass. Decides
                                #   nothing - it collects a choice and emits
                                #   it. PROCESS_MODE_ALWAYS, because offline the
                                #   tree under it is genuinely stopped. On the
                                #   page kit from M14, its settings the Tinkerer
  progression/
    progression_store.gd        # interface
    local_progression_store.gd  # user:// JSON, written through a temporary and
                                #   kept as a backup - see the M8 note above
    stats_tracker.gd            # watches a match and writes down what this
                                #   machine's players did in it. Counts only its
                                #   own chairs, off the host's authoritative
                                #   answer, so no stat crosses the wire (M8)
    stat_sheet.gd               # the nine counters, two buckets and two stored
                                #   splits, as arithmetic. Added in M8 so the
                                #   store, the tracker and the armory agree
                                #   about the shape without one owning it
    profile.gd                  # M16: one knight - id, name, honorific,
                                #   title, paint, record, what it keeps and
                                #   what it has seen
    title_book.gd               # M16: the titles' criteria, in the order the
                                #   Armory lists them; the words are lines.json's.
                                #   M20: the tourney's, off the tourney record
    tourney_record.gd           # M20: entered, won and best by size and grade,
                                #   the feats, the cups - kept on the StatSheet
    tourney_store.gd            # M20: the tourney in progress, one a profile,
                                #   in progression.tourney.json
    bindings.gd                 # M16: remapped controls as overrides on
                                #   project.godot's, applied to the one action
                                #   map; a clash swaps
    camo_definition.gd
    camo_library.gd             # every camo in the build, by id. An explicit
                                #   list rather than a directory scan: the
                                #   promise that two peers have the same set is
                                #   what lets a loadout be an id (M8)
    loadout.gd                  # one chair's paint: a horse id and a rifle id,
                                #   and the whole of what the cosmetic layer
                                #   sends (M8)
    unlock_rules.gd
    game_settings.gd            # v0.13.1: the numbers a player dials in,
                                #   clamped on assignment so the file, the
                                #   sliders and a hand edit are one case. Every
                                #   Tinkerer tab from M14, grouped for reset
    menu_prefs.gd               # M14: Join's recent and starred hosts, the last
                                #   Custom rules and tiers - beside the settings
                                #   in the same file, not a setting
    local_settings_store.gd     # v0.13.1: user://settings.json, written the
                                #   way the record is - temporary, parsed back,
                                #   backup kept, corrupt file set aside
  arena/
    arena_builder.gd            # the grounds, from the layout
    arena_dressing.gd           # M11: the lists, the rails, the towers and the
                                #   trees, as MultiMeshes chunked by distance
    vista.gd                    # planned (M17): the world around the lists -
                                #   terrain, mountains, landmarks, the road
    daylight.gd                 # M18: an Atmosphere in, the sun or moon, sky,
                                #   fog and ambient out, and the lightning's flash
    weather.gd                  # M18: rain and snow per view, lightning, the
                                #   torches and their shadow pool, puddles, fires,
                                #   the shader globals, transitions
    world_swap.gd               # M17: a new world behind the veil; from M20 a
                                #   new sky on the same ground is eased, not built
    tourney_director.gd         # M20: rides a tourney in one arena - records,
                                #   rolls, saves, sets the next match up; lineups
    grand_director.gd           # M27: the Grand Tourney at a fixed path in every
                                #   arena - the server's mouthpiece, a client's
                                #   mirror and its pages; the local record
    arena_stands.gd             # M20: the stands and their crowd, as full as
                                #   the rules' crowd says, outside the dressing
  world/                        # planned (M17): data only, no rendering, so the
                                #   endless mode can use it without a match -
                                #   WorldPick, LandscapeParams, and from M18
                                #   Atmosphere (the clock) and Lightning
  road/                         # M21: data only, no nodes - RoadConfig, RoadCode, Road,
                                #   RoadRun, RoadStore. M22: RoadGoods (the table and
                                #   prices), RoadPurse (the economy), RoadPack (what a
                                #   run carries), RoadEvents, RoadGames, RoadUnlocks.
                                #   The director is scripts/arena/road_director.gd
  tourney/                      # M20: data only, no nodes - TourneyConfig,
                                #   TourneyCode, TourneyOdds, DayPlan, Venue and
                                #   Tourney (the draw, the bracket, the rolls,
                                #   rules_for). The director is a node, so it is
                                #   scripts/arena/tourney_director.gd
scenes/
  arena/tournament_grounds.tscn
  rider/{mount.tscn,seat.tscn}  # one horse, and a seat instanced twice into it
                                #   (M5). rider.tscn was M1's single scene with
                                #   both in it, and was deleted at v0.13.2 once
                                #   nothing loaded it
  ui/{hud,killcam,pause_menu}.tscn
  menu/attract.tscn             # M14: the arena and a MatchSim, for the joust
                                #   behind the menus
resources/
  tuning/{rider,rifle,arena_layout}.tres
  camos/*.tres
  art/generated/                # 19 .tres written by tools/gen_art.gd from
                                #   numbers in this repository - figures/ at
                                #   M12, dressing/ at M13. M11's three CC0 packs
                                #   stood here and were deleted; nothing in the
                                #   build is downloaded. See ATTRIBUTION.md
  branding/logo.png             # v0.13.6: the Discord picture, the window icon and
                                #   the .exe icon, drawn by tools/gen_logo.gd
  audio/*.wav                   # M11: generated by tools/gen_audio.py, which is
                                #   committed beside them; the menu music's two
                                #   layers and its five sounds from M14
  ui/                           # M14: fonts/ (two pixel faces, PNG + BMFont,
                                #   from tools/gen_font.gd and the glyph tables
                                #   in tools/fonts/), art/ (frames, surfaces,
                                #   MLG overlays, the glyph atlas and the
                                #   wordmark, from tools/gen_ui_art.gd), and
                                #   lines.json - every word the menus say
  knights/roster.json           # M19: the 128 knights, written by
                                #   tools/gen_roster.gd and regenerated byte for
                                #   byte, so every install has the same field
shaders/
  camo.gdshader
  crowd.gdshader                # M20: the spectators sit, stand, bounce and
                                #   throw their arms up, one MultiMesh a side
  scope_overlay.gdshader
  ui_backdrop.gdshader          # M14: the joust behind a page, blurred and dimmed
  device.gdshaderinc            # M19: a knight's device, on the banner
                                #   (cloth.gdshader) and in the menus alike
                                #   (device_icon.gdshader)
tests/
  sim/                          # gdUnit4, no window: lane geometry, riding, match state;
                                #   later ammo economy, damage, ray math, unlock rules
  client/                       # gdUnit4, the client logic that is still pure:
                                #   M4's replay ring, the input edge, and from
                                #   v0.13.1 the pause menu - whose process mode
                                #   is a thing only a paused game would show you
  net/                          # two real processes over an impaired link (ride_check),
                                #   and from M5 four of them (team_check). From
                                #   M11 also pageant_check, which rides a
                                #   scripted quickscope and reads back the cues
                                #   the mixer raised and the lines the herald
                                #   said; from v0.13.1 pause_check, which stops
                                #   one and deliberately does not stop the
                                #   other; from M15 room_check, four copies of
                                #   the real arena meeting in a lobby room
  spike/                        # the M0 netfox spike, kept as an engine-bump check
service/                        # M25: the C# service (.NET 10, ASP.NET Core, EF
                                #   Core) - Steam sign-in, matches and servers,
                                #   results, admin API and page - with unit and
                                #   integration tests (Testcontainers). M26:
                                #   Queue/ (the matchmaker, the WebSocket) and
                                #   Ratings/ (OpenSkill, the ladder, the top 100).
                                #   M27: Grand/ (the lobbies, their rules, the
                                #   private code) and the Grand migration
deploy/                         # M24: game-server/Dockerfile, the dedicated
                                #   server's export on distroless (built by
                                #   tools/server_image.sh). M25: service/Dockerfile
                                #   (chiseled), compose/ (SQL Server, migrate,
                                #   service; servers through the Docker socket),
                                #   terraform/shared and terraform/env (dev and
                                #   prod from one root); files holding a
                                #   subscription or an address are gitignored
.github/workflows/              # M25: ci.yml (tests, images, gdUnit, plan on
                                #   main) and deploy.yml (run by hand: the
                                #   approval). Releases: tools/release.sh
docs/azure/                     # M25-M27: BUILD, ARCHITECTURE, OPERATIONS and
                                #   STUDY_GUIDE, written to teach as they go
```

**Also in the tree, and deliberately not above.** This block names the files a
decision was taken about; the rest carry none this document has to record, and
are listed here so that the two can be told apart rather than one looking like
an omission: `scripts/boot.gd` (the process entry point and the command line),
`scripts/arena/tournament_grounds.gd` (the client composition root), and under
`scripts/client/` - `hud.gd`, `killcam.gd`, `input_device.gd`, `player_view.gd`,
`replay_buffer.gd`, `replay_recorder.gd`, `frame_profiler.gd`, `debug_overlay.gd`,
`figure_spec.gd` and `dressing_spec.gd`.

The `sim/` boundary is strict: nothing in it touches input, cameras, or rendering. That's what makes it runnable headless for a future dedicated server and testable without a window.

---

## Milestones

| # | Milestone | Done when |
|---|---|---|
| **M0** | ✅ **Done** (v0.1.0) — Setup: `git init`, Godot 4.7.2 pinned in `.tools/`, renderer locked to **Mobile**, **netfox spike passed**, Linux + Windows export templates | An empty scene exports and runs on both platforms — verified: Linux export on GPU, Windows export under Wine |
| **M1** | ✅ **Done** (v0.2.0) — Authoritative rails riding over LAN — grey capsules, throttle + lateral + lean, tilt barrier, CSP + interpolation, `DebugLatencyTransport` | Two clients ride convincingly at a simulated 80 ms / 5% loss — verified from 0 to 250 ms and through two independent impairment instruments |
| **M2** | ✅ **Done** (v0.3.1) — Rifle, scope, snap window, magnetism, lag-compensated hitscan | Hit registration verified honest at 0/40/80/150/250 ms — verified: zero unexplained divergences across the sweep, plus the rewind cap exercised at 600 ms. Played on mouse and controller, which found the window's trailing edge too soft; retuned. Deck-class hardware is still untried |
| **M3** | ✅ **Done** (v0.4.0) — Round/pass flow, progressive separation, ammo economy, wounds, horse blocking | A full 1v1 round plays to a kill — verified: `tools/round_check.sh` rides two passes and a turnaround to a headshot kill at 80 ms / 5%, with host and client agreeing on phase, pass, round and both riders' sides at every one of 320 sample ticks |
| **M4** | ✅ **Done** (v0.5.0) — Complete 1v1 match loop, HUD, killcam, lobby | A first-to-3 match plays start to finish — verified: `tools/match_check.sh` plays one to its end as two processes and then a rematch, at 80 ms and at 250 ms, with both peers stopping on the same tick at the same score. Deck profiling still owed |
| **M5** | ✅ **Done** (v0.6.0) — 2v2 + second role: two riders to a horse, ranging, shield, rifle inheritance | 2v2 playable, handoff collapses cleanly into 1v1 rules — verified: `tools/team_check.sh` plays a 2v2 round as **four** real processes, one to a chair, at 80 ms and at 250 ms; all four agree at every sample tick about phase, pass, round, both sides and the score, the handoff is dated identically everywhere, and a round ends only on a wipe. Deck profiling still owed |
| **M6** | ✅ **Done** (v0.7.0) — 2P splitscreen side by side, devices claimed rather than assigned, a local pair joins an online match | Two local players fill one online 2v2 team — verified: `tools/split_check.sh` plays a 2v2 as **three** processes, lane B being one machine with two players, at 80 ms and at 250 ms. All three peers agree lane B's two chairs are one peer's, the pair's chairs carry 40° of separate aim, every trigger resolves for the chair that pulled it, the round waits for all four chairs, and all three agree at every sample tick. Deck profiling is now measurable from the shipped build (`--profile`); the numbers are still owed |
| **M7** | ✅ **Done** (v0.8.0) — Bots + practice mode: dummies, mobile targets, a firing duel bot in three tiers, a bot second that screens, and standing dummies at every pass range | All three practice tiers usable; bots fill offline match slots — verified: `tools/bot_check.sh`, eleven runs, each kind played as a real match. Dummies and mobile targets fill every empty chair, fire nothing and are killed by the harness three times each; the three tiers fire through the whole shot path and get harder down the table (hit rate 10% / 16% / 47%, kills 1 / 3 / 9 over one seeded run); **under the shipped rules, with nothing turned off, a knight kills the rider**; a champion with the harness shooting back landed 26 of 30 and took the match 9:2; a lone host rides a 2v2 against three bots with its own second's plate where it meant to be on 176 of 186 chances; the standing dummies resolve as bodies at 465–492 m with no score and no divergence; and a 2v2 over an 80 ms / 5% link gives each player a bot second, 360 of 367 chances screened, with both peers agreeing at every sample tick about the match **and** about the chair nobody is sitting in |
| **M8** | ✅ **Done** (v0.9.0) — Progression, stats, camo shader + definitions, armory UI | Camos applied to horse and rifle, stats persisting — verified: `tools/armory_check.sh`, six runs. Every mesh in a 2v2 is read back against the published table, so the hide and the barrel wear the camo's own pattern, palette and scale **and the banner, body and plate carry no paint at all**; two peers wearing different camos over an 80 ms / 5% link end up painting all four chairs identically, each seeing the other's choice, because only an id crosses the wire; a match against a knight and then a second one leave the save file holding two matches, nothing in the people bucket and nothing in the 2v2 split; and two real players with no bots fill the other bucket instead, between them recording exactly one match win, one kill and one death. Deck profiling still owed |
| **M9** | ✅ **Done** (v0.10.0) — Host migration: a snapshot heartbeat, a published succession order, chairs keyed to a token that outlives a peer id, and a pass re-ridden from its line | Host quits mid-round and the match continues — verified: `tools/migration_check.sh`, six runs, the host **SIGKILLed** in every one of them. A **1v1** whose host dies leaves the survivor alone in the lists, so the match is awarded to it and recorded — the survivor took over in 3 ms and its account matched the last snapshot it had received from the dead host **field for field**, down to the round it had just fired and the hit its horse had taken. A **2v2 as four processes** at 80 ms / 5% has exactly one of three survivors take over (3 ms) while the other two dial in and are put back in their own chairs (653 and 654 ms); the re-ridden pass closes 201 m to its crossing with **five shots resolved by the new host** against a rewind history it built from nothing, and the two rejoined peers agree with it at **154 of 154 sample ticks each** about phase, pass, round and both riders' sides, disagreeing at none. A **splitscreen pair** elected as the new host comes back to **both** its chairs, told apart by slot. **Two migrations in one match** carry it as faithfully the second time as the first. The whole 2v2 again at **250 ms** round trip, where dialling and the clock sync take appreciably longer: one takeover, two rejoins in 819 and 820 ms, 154 of 154 ticks compared each, nothing in disagreement, the account unchanged. And a **control arm** with `--no-migrate` where the match is required *not* to survive the kill — without it, none of the above distinguishes a handover from a client that failed to notice. Deck profiling still owed |
| **M10** | **Folded into M23** (at v0.22.2) — Steam transport: `SteamTransport`, lobbies, friend invites | Internet match between two machines with no port forwarding - now M23's |
| **M11** | ✅ **Done** (v0.11.0) — Art pass (CC0, fitted to the hit volumes), audio generated from numbers, the herald, and the Deck perf instrument | The arena is dressed, heard and announced — verified: `tools/pageant_check.sh`, five sections. Every drawn vertex of both figures is **skinned on the CPU into the pose the game puts it in** and measured against the capsules the rewind resolves shots against: the skull lands on the head volume **exactly**, the hands 3.1 cm off the arm capsules, the drawn plate is the slab that stops a round to the millimetre, the barrel ends where a tracer leaves, and nothing on either figure stands more than **8.4 cm** outside something solid — against 25.7 cm before the horse's neck was tucked down its own capsule. A scripted quickscope against a **champion** has both rifles go off: this machine's at its own muzzle with **0 ms** of delay, the bot's at 491 m and 496 m arriving **1432 ms and 1447 ms** later, each within 2 ms of distance over the speed of sound and each in the far recording; the herald calls them `QUICKSCOPE · 483 m · FIRST BLOOD`. Against a **squire**, which cannot reach past 185 m, a report at **70 m** arrives in 205 ms in the near recording. A pass with **nobody shooting** is ridden through the crossing, which is the only place in a round anything is beside you rather than in front, and is the only run where the stereo field moves off centre. All 23 sounds are on disk and **regenerate byte for byte** from `tools/gen_audio.py`. **The Deck number is still owed**: the frame budget is measurable from the shipped build and is now an A/B against `--greybox`, but 60 fps at 1280×800 on Deck-class hardware has not been measured on Deck-class hardware |
| **M12** | ✅ **Done** (v0.12.0) — Generated combatants: `tools/gen_art.gd`, a faceted horse and rider built from the hit volumes, a gait driven by speed, no skeletons, and the rifle's rail and bipod | No downloaded figure in the build — verified: `tools/forge_check.sh`, five sections. All **7** committed models **regenerate byte for byte**; nothing on either figure stands more than **8.4 cm** outside something solid, against M11's 8.4 cm under the same instrument and the same 10 cm threshold; the skull lands on `HEAD_CENTRE` at **0.0 cm** and both hands on their arm capsules at **0.0 cm**, against 3.1 cm at M11, because the arm is built along `Hitboxes.ARMS` rather than solved onto it; `scale_horse=1.0000` and `scale_knight=1.0000`, which is the proof that no fitting happens any more; every part the build names loads; surface 0 takes the camo and nothing above it does, read back off a real mount through `MountView.paint`; and a dressed mount draws **2,678** triangles against about 10,400 at M11 — of which **6,912** turned out to be a greybox capsule M11 was drawing inside every occupied chair. The second is now a different figure rather than the same one lower down, and is measured as one. **The Deck number is still owed** |
| **M13** | ✅ **Done** (v0.13.0) — Generated ground: trees, rocks, fence, lists, towers, banners and pennants, pavilions behind the start lines, the armory preview instancing real models, and the last of the downloaded art removed | `ATTRIBUTION.md` says nothing in this build is downloaded — verified: `tools/ground_check.sh`, six sections. All **12** props load, each inside the box its placement expects and filling at least 80% of it, with its colours on the mesh; the dressing draws **1,400** fence panels, **502** lists panels, **20** tower courses, **16** pennants, **4** pavilions and **324** trees and rocks, every count recomputed from the layout rather than remembered, and **every one of them instanced at 1.0** — the ground's equivalent of M12's `scale_horse=1.0000`, and the proof that the authored sizes and the placement numbers are now one set of numbers. The barrier still withdraws to **0** panels and re-lays at **140** and **500**; a rider flies the generated cloth at the foot M11 fitted, in its lane's colour, with the greybox plate not drawn and no LOD on the one silhouette this document names by range. Every colour in the build is measured: the ground, the stone, the rails, the posts and all 20 prop colours sit under **0.35** of saturation and the sky under 0.45, while both lane colours clear **0.60** — a stated margin, not two limits that happen to pass. `resources/art/` holds **19 generated models, 208 KB and nothing else**, no script or scene names a pack, and the dressing is **85,632** triangles in **49** draw calls over the whole 700 m arena. **The Deck number is still owed** |
| **M14** | ✅ **Done** (v0.14.0) — Main menu: the look and every page ([UI_FLOW.md](UI_FLOW.md) §1-§4.7, §4.10, §5-§7) - generated pixel fonts, surface textures, glyphs, menu music and SFX; nOSS's page framework ported; intro sting; the attract-mode joust; Ride Alone (Duel live), The Lists (Same Couch, Open Field host/join with recent, favourites and port; Comp locked), Training Yard presets + Custom, the Armory moved onto a page, The Tinkerer with Controls, Audio, Display and Accessibility tabs shared with a restyled pause menu, Rage Quit; offline sessions closed | The game is as playable as at v0.13.6 from the new menus alone, on a pad - `tools/menu_check.sh` walks every page with pad input only and lands Duel, every Practice preset, Same Couch, Host and Join in the arena with the rules each page promised; a Duel opens no port on the LAN; a failed join returns to Join with the reason; every setting survives a restart and reaches its bus or viewport; every generated UI asset regenerates byte for byte; `tools/menu_shots.sh` shoots every page at 1280×800 **and the shots are looked at**. Deck numbers for the attract mode are handed over, not claimed — verified: `tools/menu_check.sh`, three sections. **33** generated files (two pixel faces, the frames, overlays, glyphs and wordmark, the menu music and its sounds) regenerate byte for byte. A walk driven by **pad input alone** — 108 checks, the driver steering the d-pad towards what it wants and never grabbing the focus — rides out of a running attract joust **nine** times: Duel, The Pell, Moving Targets, Sparring, a Custom with one rule stepped, Same Couch, Host, Join, and a join to a dead port typed on the on-screen keyboard; each lands with exactly the rules its page promised, the closed ones holding a single loopback socket and Host listening on `*:48420`, and the dead join comes back to Join saying `connection refused`. Two windowed runs change **21** settings by pad and find all **22** after a restart, on their buses, the frame cap, vsync, the window's and the view's render scale and multisampling, the menus' text scale, the lane colours, and the player's aim, invert and scope mode. 29 pages were photographed and looked at, which found four layout faults no check could. **The Deck number is still owed**, now with a menu arm (`--profile-menu`) |
| **M15** | ✅ **Done** (v0.15.0) — The lobby room and results ([UI_FLOW.md](UI_FLOW.md) §4.8-§4.9) - roster, seats, ready, live rules, quick-chat, text chat, kick, per-chair bots, LAN discovery, late joiners spectate, results then back to the room. **The room is a page over the arena** (decided at Start M15) rather than a session that starts in the menu and crosses scenes, so there is no scene change between room and match | Three processes at 80 ms / 5% meet in a room found by LAN discovery, seat, chat, ready, ride a match, read the same results and land back in the room for a rematch; a late joiner spectates; a kicked peer is gone; every `tests/net` check still passes, A/B against the commit before M15 — verified: `tools/room_check.sh`, **65** checks across four real arenas at 80 ms / 5% loss. Ann and Bo find Hal's room by LAN discovery with no address given, sit down, chat (a quick line and a typed one, and a latecomer is sent the history), are un-readied by a rule Hal changes live, and ride a 2v2 with a dummy bot in the fourth chair; all four peers print the **same results digest**, go back in on their own, and ride the rematch to its end with the same digest again. Cy dials in while the first match rides, finds it on the LAN as "riding", spectates through the cinematic camera and rides along with a chosen rider, reads the same results, is seated from the bench in the bot's chair - and is shown the door: gone from the peers, the roster and the chairs, landed on Join with "Kicked by the host.", then barred on coming back through Join's own LAN list. Hal closes the room and the others land on Join with "The host fled." The A/B: `tools/run_tests.sh` on v0.14.0 in a worktree and on the M15 tree gives the same result in every section - including one shared failure, the 250 ms shot check falling under its own hit floor (8 of 12) inside the suite, which then passes on **both** trees, twice each, interleaved, when run alone. 585 gdUnit4 cases (30 new), the menu check with Host, Join and Same Couch landing in the room, 35 pages shot at 1280×800 and looked at (which found four layout faults no check could), and both builds export, the Linux one hosting and joining a room |
| **M16** | ✅ **Done** (v0.16.0) — The Armory rework and rebinding ([UI_FLOW.md](UI_FLOW.md) §4.5-§4.6) - rider showcase, unlocks on with progress, knighthood honorifics and titles, profiles beyond two; key and pad rebinding. **Settled at Start M16:** every shipped camo counts against people at its M8 threshold, with a practice column for later camos; what was worn at the update is grandfathered; titles are picked from the earned ones and each names its column; no honorific until chosen; eight profiles, picked per seat on Squire Up; riding and match actions only, one key and one pad input each, a clash swaps; the showcase's camera follows the picker | A rebound action drives the rider and survives a restart; a camo locks and unlocks on its stat; a profile is created, renamed and deleted with the save migrated; the showcase is shot and looked at — verified: `tools/knight_check.sh`, **98** checks across eight runs of the real game, by pad. A version 1 save is migrated on boot, written back as version 2 and kept beside it byte for byte; the Armory shows both profiles and the Woodland worn at the update, grandfathered; a profile is renamed on the on-screen keyboard, another is made, named, made a Ser and seat 1's, a third is struck out after a confirm with the safe answer focused, and a fresh process finds every one of those on disk and on the badge. Speed up is rebound to the Up arrow and the pad's Y, Ready to K, and Fire to LB, which swaps with Slow down and says so; Esc cancels a capture; after a restart the Up arrow rides a keyboard player's horse at full throttle while W does nothing, the pad's Y rides a pad player's while RB does nothing, and the ready prompt names K. Two real players, each a kill short of Walnut, ride M8's people match over 80 ms / 5% loss: the killer's Armory has Walnut earned, new and wearable, on disk once worn, and the other's says "Walnut · 49/50 kills" and refuses it. A Duel by pad tips a save over a practice title and the Reckoning announces it with the airhorn. `tools/menu_shots.sh` shoots **44** pages, the showcase whole, in close-up on the rifle and with a locked camo tried on, **and the shots were looked at**: they found the horse clipped out of its own showcase, a close-up too close to show the rifle, a tried-on camo left on another tab, and pickers and columns cut short - none of which any check could see. The pad walks found two bugs no unit test could (a spinner rebuilding the page under the d-pad press, and an unplugged pad leaving nothing focused). `tools/run_tests.sh` passes in every section: 190 scripts, 641 gdUnit4 cases (56 new). Both builds export; the Linux one hosts a room and migrates a joiner's version 1 save. **The Deck number is still owed** |
| **M17** | ✅ **Done** (v0.17.0) — The wider world ([The wider world, weather and time](#the-wider-world-weather-and-time-m17-m18)) - four landscapes and three terrains rolled per match from a seed, faceted mountains from the Forge, landmarks that suit the landscape, a shader sky, the road, and a solid flat field one size in every world. The four picks are rules, Random by default, in the lobby room and Custom rules, and the roll is published beside the rules. Also the endless seam's data: `WorldPick`, `LandscapeParams`, `blend`. **Settled at Start M17:** the field reaches 100 m past the rails; the road runs through the ends of the lists and only the endless mode builds it; a pine joins the trees; Landscape and Terrain rows only until M18; one hero landmark in view and two to four far off; hill height rolled per match; the Low preset thins the world | **No edge on screen, measured** by `tools/world_check.sh`. Rays from every rider pose, the scope, the attract cameras and the lobby spectator camera land on ground, hill or mountain below the horizon in all 12 worlds. The same seed builds the same placement hash on two peers, and twice in one process. The raise fits a stated time budget, so a rematch does not hitch. The Forge's new models regenerate byte for byte, and the palette test covers every landscape. Every `tests/net` check passes with the larger field, A/B against v0.16.3. `tools/world_shots.sh` shoots the 12 worlds from several views, **and the shots are looked at**. `perf_check` measures the vista against `--greybox`; the Deck number is still owed — verified: `tools/world_check.sh`, four sections. **73 camera poses in each of the 12 worlds** - a rider's third person at the start, the crossing and the rail's end looking ahead, aside and behind, level and raised; the scope at the opening pass ahead and aside; the attract joust's four set-ups at three moments of a pass (the lobby's spectator rides the same rig); and the menu's still - are rendered against a magenta sky with the fog off, and **0 of 876 frames shows a pixel of sky below the horizon**. The instrument was broken on purpose to prove it can fail: with no rim and land stopping at 2 km it counts 7,629 escaped pixels. Every world plans identically twice from one seed and differently from the next; two real processes, the host pinning the Moor's Bowl, print **the same placement hash** (558 placements). The field is 224 m by 900 m, flat in every world and exactly the box a shot stops on. A world computes in at most **129 ms on a worker** behind the veil and stops the frame for at most **16 ms** to go up, against budgets of 400 and 40; the Low preset draws fewer instances in every world. The road runs 24 km through the ends of the lists, 26 m clear of the lane beside them, never steeper than 14%, and no match's world has one. 24 generated props regenerate byte for byte (12 new), and so does every figure, regenerated because **the Forge's normals were inside out from M12** (found by a render; fixed). The palette test reads every landscape's ground, farmland, rock, snow and winter colours and the noon sky. `tools/run_tests.sh` passes in every section on v0.17.0 as it does on v0.16.3 in a worktree: 196 scripts, 673 gdUnit4 cases (32 new), every multi-process check at every latency. `tools/world_shots.sh` shot the 12 worlds from eight views as contact sheets, **and they were looked at**: they found the land drawn half again too bright (vertex colours read as linear), the Valley's hills standing off the field like a wall, the hero landmarks too small to read from the saddle, and blocky clouds through the scope - none of which any check could see. `perf_check` on an RTX 3080 at 1280x800: one view 0.38 ms of GPU against 0.33 for `--greybox`, two views 0.59 against 0.45, the menu 0.22 against 0.14; draw calls 177 / 335 / 341 against 66 / 113 / 89. **The Deck number is still owed** |
| **M18** | ✅ **Done** (v0.18.0) — Time and weather - Dawn, Noon, Dusk and Night on a continuous clock, the sun across the lane; Clear, Rain, Storm and Snow. A moonlit night with glowing banners and torches that throw flickering shadows, and a winter scene. Lightning on a shared schedule; scope drops, sway, wet ground and weather-aware impacts; the new beds and thunder. Weather effects and Torch shadows settings, with reduced flashing reaching the lightning. The conditions shown in the room, Discord, pause and results. Smooth transitions for the endless seam. **Settled at Start M18:** fog thickened a little and capped; how hard it falls rolled per match; torches every 50 m down both rails; fixed hours; lightning every 20-40 s at any time; a struck tree burns, then smoulders; snow on every top; horse breath, hoof spray and torch embers | **A rider reads at 500 m in all 16 combinations, measured** by `tools/weather_check.sh`. Every weather and time builds. A rider at 500 m is rendered in each, and its lane colour clears a stated contrast floor against what is behind it. The lightning schedule is the same on two peers and in a killcam replay. The cue log carries the new beds, and the settings survive a restart (`menu_check`). The palette test passes for every preset. `tools/weather_shots.sh` shoots all 16, **and the shots are looked at**. `perf_check` gains a storm-at-night arm; the Deck number is still owed — verified: `tools/weather_check.sh`, five sections. **Every hour in every weather at every intensity builds** (48), none fogging past the cap; 28 torches, lit at dawn, dusk, night and in storms; 61 near strikes in 400 slots, none in the lane; a struck tree burns, smoulders and goes out; thunder plays once a landed strike and never in a replay; the endless seam's transition arrives. **Two real processes print the same lightning schedule.** Five real matches' cue logs carry their beds (birdsong at a clear dawn, crickets at night, rain, the storm, the snow's hush in place of the wind, the torches' crackle). **The far rider at 500 m keeps at least 70% of its clear-noon contrast in all 16 combinations at the heaviest fall** - worst 74% (a dawn storm, through the scope) and 82% (noon rain, at the hip); at night the glowing banner reads 1.7 to 5.7 times better than at noon. A storm at night ridden to a kill: **402 killcam frames, every one reading the replay's tick and drawing that tick's flash**, and no thunder replayed. `menu_check` walks the two new settings by pad and reads them back after a restart; the palette test reads every hour, weather and intensity. `tools/weather_shots.sh` shot all 16 from seven views, **and they were looked at**: they found white clouds on a black night, puddles like paper, white flames and torch views that framed no torch, none of which a check could see. `perf_check`: a storm at night costs 0.10 ms of GPU at one view and 0.18 at two on an RTX 3080. **The Deck number is still owed** - paid at v0.18.1 (Rendering & Deck budget) |
| **M19** | ✅ **Done** (v0.19.0) — The field ([The field and the tourney](#the-field-and-the-tourney-m19-m20)) - six tiers (Page, Squire, Hedge Knight, Knight, Banneret, Champion) and four riding styles layered over them (Rusher, Marksman, Ambusher, Weaver); 128 built-in named knights with heraldic devices and camos, generated and committed. Named knights in every mode a bot rides; tier and style pickers and CHOOSE KNIGHT; a record against each knight per profile (`progression.json` version 3); the Armory's THE ROLL; Discord names a knight | **Every style rides like itself, measured** by `tools/field_check.sh`. The roster regenerates byte for byte, with unique names and devices. `bot_check`'s plain arms are unchanged from v0.18.4, and the six tiers never fall down the order. One real match per style: the Rusher rides fastest, at least half the Marksman's shots are past 400 m, at least 40% of the Ambusher's come in the turnaround, the Weaver spreads widest, and no style touches an accuracy column. Three processes at 80 ms / 5% print the same knights, and a SIGKILLed host's successor keeps them. A pad walk lands a Duel by tier and style and by CHOOSE KNIGHT, and a version 2 save migrates to 3. A rider with the boldest device still reads at 500 m (70% of clear noon). `tools/menu_shots.sh` shoots the pickers, THE ROLL and the banners, **and the shots are looked at** |
| **M20** | ✅ **Done** (v0.20.0) — The tourney ([The field and the tourney](#the-field-and-the-tourney-m19-m20)) - Ride Alone's TOURNEY goes live: a setup page in three tabs; a single-elimination draw of 4 to 32 against the field on four grades; best of 3, with an optional best-of-5 final and third-place match; the bots' own matches rolled; one venue with a season and Through the day, the weather changed without a rebuild; the herald calling each match; the animated bracket page, your road and the ceremony; save and resume, YIELD and WITHDRAW; couch entrants; the tourney code; record, titles, camos and the trophy shelf. The crowd, heard and seen, everywhere but Duel and practice | **A tourney rides to its end in one arena, measured** by `tools/tourney_check.sh`. A code gives the same draw twice and in two processes; the ramp never falls over 1,000 draws per grade; the odds land within 3 points over 10,000 rolls. A 4-entrant tourney is ridden end to end: the ground never changes and no second world is computed, the weather and hour follow the plan, two storms do not share a bolt, and the save is written after every match. RESUME after a SIGKILL carries on at the same digest; WITHDRAW restarts 0-0, and YIELD gives a placing. A couch pair meet in a split duel, and a benched player earns nothing. **A rider reads at 500 m at every new hour in every weather.** No crowd in Duel or the Yard, louder in the final, the same on both peers. New models and sounds regenerate byte for byte; every `tests/net` check passes A/B against M19; the setup, the brackets at 4 to 32, scouting, your road, the ceremony and the shelf are shot **and looked at**. `perf_check` gains a tourney crowd arm; the Deck number is still owed |
| **M21** | ✅ **Done** (v0.21.0) — The Long Road, part one: the road ([The Long Road](#the-long-road-m21-m22)) - Ride Alone's THE LONG ROAD goes live, "Ride till you die'd", beside a locked STORY tile. A setup page (team, grade, road code, rules); about seven stretches of stops with forks, gate bosses and towns, to the capital and the King's Champion, then a ride-on with no checkpoints; blockers and offers; the blended ramp over four grades, styles phasing in; the 128, a rival and the road folk; lives, carried wounds, fall-backs and YIELD; days, four seasons (new autumn and spring palettes), weather fronts and drifting lands, with the road drawn; the ride and the parchment map; the crowd by place and renown; save after every stop; a bot partner at the road's tier or a couch second; the epitaph and your road. Starts from v0.20.2's five rounds a pass | **A stretch rides to its town, measured** by `tools/road_check.sh`. A road code gives the same road twice and in two processes; the ramp stays in its grade's spread over 1,000 roads, and styles arrive in order. A pilot rides a stretch to its town: wounds carry from round to round and joust to joust, every death costs one life and leaves rider and horse fresh, and an opponent's wounds end with their joust. Out of lives falls back to the town at its snapshot's digest, and the road ahead is the same; with no fall-back left the run ends. RESUME after a SIGKILL carries on at the same stop. Lands blend between stops, the road clears the stands, and **a rider reads at 500 m at every joust hour in every season and weather**; autumn and spring pass the palette test. A couch partner swaps seats at a town. Every `tests/net` check passes A/B against v0.20.2. `tools/road_shots.sh` shoots the setup, the map, the ride, the four seasons, a gate, a town, the capital and the epitaph, **and the shots are looked at**. `perf_check` gains a road arm — verified: `tools/road_check.sh`, ten sections. **The road folk regenerate byte for byte** (30). **One code rolls the same 72 stops, lands, towns and fronts in two processes.** Over 1,000 roads a grade, 88-89% of stops sit inside their stretch's band, none further than a tier out, no Champion comes before the grades table says, the styles arrive in order, and the mean tier climbs every stretch (Drover's Road 0.82 to 4.39). The road clears the stands' backs by 5.6 m in 200 worlds, and each stop stands further toward the next land. A Knight pilot sets off wounded on a twice-lame horse and rides a stretch to its town: all 6 jousts' first rounds ride in with it, every round keeps it, and every opponent starts fresh; 24 saves for 8 stops. From that town's save, out of lives falls back once to the town at its checkpoint's digest, meets the same joust and knight again, and with no fall-back left ends "FELLED BY SER FL1CK · DAY 2 · THE MOOR". A death leaves rider and horse fresh the next round. Each death costs one life. **A run SIGKILLed mid-joust resumes at the saved digest and rides that joust again from 0-0.** A couch pair swap seats at a town and the next lineup seats them the other way round. A second player takes a knight's seat at a town, and the arena rides again with both devices. **Windowed, a rider reads at 500 m in all 88 combinations of season, joust hour and weather**: worst 73% through the scope and 81% at the hip, against a floor of 70%, after heavy noon rain and snow were lifted (see Settled at Start M21). The palette test holds autumn and spring under the ceiling (worst 0.333). **Every `tests/net` check passes A/B against v0.20.2**: 23 checks on each tree, including the full latency sweep, the clamp and the proxy, with the shot counts within one hit. `tools/road_shots.sh` rode a real road and shot 33 pictures, **and they were looked at**. They found what no check could: a map that zigzagged like lightning with names off its edge, a horse riding the ride backwards, a town at 450 m that was a speck, the season shots never leaving the first arena, and the debug report and the crosshair over the ride and the ceremony. `menu_check` walks the tile, the setup, the map and SAVE & QUIT. `perf_check` and `deck_check` gain a road arm at the capital: on an RTX 3080 it rides the King's Champion with the walled city in view at 0.84 ms a frame and 233 draw calls (the plain one-view arm: 0.64 ms, 186). **The Deck number is still owed** |
| **M22** | ✅ **Done** (v0.22.0) — The Long Road, part two: the purse ([The Long Road](#the-long-road-m21-m22)) - crowns and how they are earned; the smith, the stable, the inn and the tavern, road merchants and boss spoils; ten pieces of gear and nine one-use items that fire on their own; curses; perks on bosses, rivals, the back half and the ride-on; ten events, played as cards or ridden for real, among them A knight seeks to join and the couch player who may take that seat; five games of chance; renown's rewards; roguelite unlocks and starting kits; Long Road camos, titles and a Shelf trophy | **Every item does what it says, measured** by `tools/purse_check.sh`. Each piece of gear and each item is ridden in the sim and read off the result: a Breastplate's first torso hit is a graze, a Great helm turns one headshot into a wound and breaks, Remount reseats a second mid-round and the killcam shows it, Bigger chamber chambers one more. Shops, events and games roll the same from a road code, the house edge holds over 10,000 plays, and Heads or Headshots refuses a last life. A pilot rides a stretch with a den, an event joust and a knight who joins, and a couch player takes that seat at the next town. Unlocks and kits outlive the run, and `progression.json` migrates to version 5. `tools/purse_shots.sh` shoots a shop, the cards, every game and the spoils, **and the shots are looked at** — verified: `tools/purse_check.sh`, seven sections. **The house keeps its edge over 10,000 plays**: Crown & Scope 3.7%, Rota Fortunae 5.4% on a stake of the whole purse, Thimblerig 5.9% against an eye right six times in ten, the Reliquary 3.6-6.9% at stretches 1, 4 and 7. The coin lands heads 50.5% of the time, and the dealer refuses a last life ("No. You need that one."). **One code's 86 shops, events, dens, perks and spoils are the same in two processes.** 35 unit cases hold the gear and the purse as arithmetic. Among them is the killcam's marking of a remounted rider (fall, back on, fall again), unit-tested because a killcam only plays in a window; one has not yet been watched replaying a Remount. **In the live sim** (`tests/net/purse_check.tscn`, a 2v2 against two dummies carrying a boss's perks), every goal lands in turn. The second is shot dead while the primary rides on and climbs back on exactly 180 ticks later. The Buckler stops a chest shot, the Great helm turns a headshot to a wound, Iron will holds the next, the Breastplate grazes, and the remounted second and then the primary die for good. The harness's own chair carries six rounds at the first charge. Its bolt measures 52 ticks against 49 geared and 65 plain, its sway is exactly ¾ with a wound adding half, its snap window reaches 310 ms, and its Destrier tops out at 18.9 m/s against 18.0. A carried wound is mended by a Field dressing at round 2. **A Knight pilot rides a stretch with the purse** and earns 298 crowns in five jousts. A knight seeks to join and the next four jousts are ridden as a pair; the den deals Crown & Scope; a wager is ridden and won (24 crowns). The gate's boss carries a Twin chamber and its spoils are taken, and at the town a second player takes the knight's seat, bringing 30 crowns. **A fresh process reads back what it unlocked** (the Marksman kit, the Great helm, Glass cannon), and `progression.json` is still version 5. The Marksman sets off with Steady hands and the Pilgrim with four lives. `tools/purse_shots.sh` rode a real arena and shot 37 pictures, **and they were looked at**: they found PLAY below the fold, the wheel's words cut, the headshot's ring off the felt, a horseshoe that read as a C, and the Buckler and the Breastplate invisible in the body's colour. `tools/forge_shots.sh` with `GEAR=` drew the gear on the figure. **The whole of `tools/run_tests.sh` passes on v0.22.0**: 863 unit cases and every check from the netfox spike to the purse. The shot and ride sweeps at 0 to 600 ms and through the proxy, the migration and the 2v2s all pass with nothing to compare against, because nothing failed. Its one failure was M21's road check, which read the joust and result lines M22 had added to; they were put back as they were, and the road check passes standalone. |
| **M23** | ✅ **Done** (v0.23.0) — Steam, M10 finished ([Online play](#online-play-m23-m28)) - GodotSteam prebuilt, fetched and checksummed; App ID 480 as one setting; a verified identity (a ticket the service checks), proven on 480 first; `SteamTransport` for Open Field with friend invites and a lobby code; host migration over Steam; Steam names with the profile's title. Planned at v0.22.2 | **An Open Field match between the PC and the Deck over the internet, with no port forwarding**, measured by `tools/steam_check.sh`: a stand-in Steam transport carries `migration_check`'s runs with SteamIDs for addresses, and with the extension missing or Steam not running, Open Field still hosts and joins on ENet. By hand: the Deck on its second account, an invite and a lobby code, the host SIGKILLed and the match carried on — verified: `tools/steam_check.sh`, six sections. **GodotSteam 4.24 is as pinned, loads headless, and binds all 25 methods, 8 signals and 9 constants** the game calls by name; its libraries ask for glibc 2.25 at most. **17 unit cases**: every single-character typo in a code is caught and over 95% of swapped neighbours. **A room over the stand-in at 80 ms / 5%, through the real menus**: Hal hosts over Steam from the Host page after the attract joust, the code is on the room page, in its status line and in the LAN beacon; Ann joins from the LAN list by its code and is named by her Steam name; Mal types the code presenting Ann's token, comes in as himself while Ann keeps her chair, is shown the door and, with a fresh token, is barred by his account. **`--no-steam`, and a worktree with no GodotSteam at all**: the Host page offers LAN & IP and says why, the code is greyed, and the room hosts and joins on ENet. **`migration_check` over the stand-in, all six runs, passes**, the succession order in SteamIDs. A/B: the full ENet `migration_check`, `room_check`, `menu_check`, `pause_check` and all 880 gdUnit cases pass. `tools/menu_shots.sh` shoots 60 pictures, 16 of them new, **and they were looked at**: they found two bugs no check could (below). Both exports carry GodotSteam and load it, Windows under Wine. **Real Steam on this machine** (`tools/steam_live_check.sh`, 2026-11-19): GodotSteam's peer hosts a real Steam session, Steam makes a real lobby, its top half is `0x01860000` - `LobbyCode.LOBBY_HIGH`, confirmed - and its eight-character code decodes back to it; a Web API ticket for app 480 is issued, **and it verifies** at Steam's Web API with the user's own key, naming the right account. The build is on the Deck (v0.23.0, its library entry unchanged), loading GodotSteam. **Owed:** the hand test, PC against the Deck on a second account |
| **M24** | ✅ **Done** (v0.24.0) — The dedicated server ([Online play](#online-play-m23-m28)) - `--dedicated` and a `dedicated_server` export with nobody in a chair; a container image; join tickets; no migration and no succession order; an absent rider who can still be hit and 60 s to come back; a forfeit, a knight in the chair, a void; the result POSTed; a lifetime cap. Planned at v0.22.2 | **Two clients ride a match on a containerised server**, measured by `tools/dedicated_check.sh` at 80 ms / 5%: the server takes no chair, both clients and the server's report give the same results digest, a SIGKILLed client comes back to its chair on its ticket, no return is a forfeit (ranked) or a knight (casual), a killed server voids, a forged ticket gets no chair, no succession order is sent, idle CPU stays under a cap, and a `DOCKER=1` arm runs the image. **The cold start is measured.** Every `tests/net` check passes A/B against v0.23.0 — verified: `tools/dedicated_check.sh`, nine sections, **all passing with the server in the image** (`DOCKER=1`) and from the project. **One results digest** on both clients and in the report, whose signature the sink checks. **Four bad tickets** - the wrong key, unsigned (`alg: none`), another match, expired and never used - turned away with their lines and no chair. **A blip** dialled back into the same chair. **A client SIGKILLed** came back on its ticket after it had expired, to the same chair; its rider was hit four times while it was away. **The ready cap** started a match for a player who never pressed READY. **Ranked:** gone 60 s, "Ann forfeits.", reported as left and a win. **Casual:** a knight (k041 in the final run) took the chair after 60 s and made way when Ann came back. **A killed server:** both clients gave up dialling, "Server lost. Match void.", and no report. **A no-show** voided and named; **the lifetime cap** voided and the server was gone 28 s after a 25 s cap; **a second sign-in** took the chair and sent the first home with "Signed in elsewhere." No succession order in any log; the server never took a chair. **Measured:** 9% of a core and 178 MB during a match in the container (250 MB from the editor binary), 5% idle (cap 10%); the image 41 MB to pull and 146 MB unpacked; the game's layers unpacked from nothing in 0.39 s, then 0.76 s from `docker run` to listening. **20 unit cases** (`tests/online/dedicated_test.gd`), the ticket and the report signature checked against vectors from `tools/mint_ticket.py`. A/B against v0.23.1: compile, all 900 gdUnit cases, and the pause, menu (headless arms), room, migration, armory, bot, split, match, team, round, ride and shot (80 ms), steam and purse checks pass on both. **`tools/dedicated_shots.sh` shoots 12 pictures** of what a player meets - the Pavilion, its quick-only chat, ready and the countdown, the feed when the other player drops and a knight rides for them, RECONNECTING…, the forfeit Reckoning, and The Lists after a lost server, a no-show, a refused ticket and a second sign-in - **and they were looked at**: they found three things no check could (below) |
| **M25** | ✅ **Done** (v0.25.0) — The service and Azure ([Online play](#online-play-m23-m28)) - the C# service (Steam ticket to token, players, matches and game servers, signed results, Entra-guarded admin API, CLI and page), the SQL schema, the Container Instances provisioner and its Docker stand-in, Terraform for all of it with remote state and dev and prod, budgets, Azure Policy and a cost workbook, a private GitHub repo with Actions over OIDC, Docker Compose. **Docs:** `BUILD.md` and `ARCHITECTURE.md`. Planned at v0.22.2 | **The live service verifies a Steam login**, and the whole flow runs on Compose: unit and integration tests with Testcontainers; `terraform plan` in CI; a denied SKU refused by policy. By hand: a server's UDP port reachable, SQL pausing when idle, dev torn down and stood up again — verified: **a real Steam login** (a Web API ticket from the Steam client here) **verified by the live service** against Steam and read back from Azure SQL (`STEAM=1 tools/azure_check.sh prod`, 18 checks). **On Compose** (`tools/compose_check.sh`, 31 checks): sign-in, the admin token, bans, a test server started through the Docker socket, two clients riding it on the service's tickets at 80 ms / 5%, one results digest on both and in SQL, the janitor, an admin stop. **55 service tests** (45 unit, 10 integration against SQL Server in Testcontainers, the service's database user unable to change the schema). **CI on GitHub:** the service's tests, the gdUnit suite and `terraform plan` against dev over OIDC passed on the first push; the images job failed on an M24 `export.sh` listing that only a fresh checkout trips, fixed. **Policy:** a Standard registry, a West US 2 group and a Premium storage account refused. **A server's UDP port reachable:** two headless clients here rode a match on a Container Instances server in East US 2, its result in Azure SQL; 44 s from request to ready. **SQL paused** while idle (21:11 UTC). **dev torn down and stood up again**, inside prod's environment: up (3 min 8 s, finishing what the failed Central US attempt left), down (59 s), up from nothing (4 min 38 s), down, up again (4 min 18 s) with `tools/azure_check.sh dev` passing all 17 checks (a 36 s cold start), and down (56 s), its group left empty. Kept passing: all 901 gdUnit cases, `tools/dedicated_check.sh` (62 checks) with the new ready note and longer report retries. `tools/admin_shots.py` shoots the admin page, and looking at it found three layout faults no check could |
| **M26** | Casual and Ranked Joust ([Online play](#online-play-m23-m28)) - the `Online` autoload, queues, the accept prompt, a server started on match found, OpenSkill, tiers and placements, the top 100 and match history, the banner and the interrupt, ping, quick-chat, bans; CASUAL JOUST and RANKED JOUST go live. **Docs:** `OPERATIONS.md`. Planned at v0.22.2; **built at v0.26.0** | **A ranked match is matchmade and ridden on Azure**, measured by `tools/queue_check.sh` on Compose with a local stand-in for Container Instances: queue, accept and decline, ride, the result posted, ratings matching a reference implementation, a rematch, a local match interrupted; the pages shot **and looked at**. By hand: PC against the Deck on Azure dev |
| **M27** | The GRAND TOURNEY ([Online play](#online-play-m23-m28)) - public and private lobbies, ready-up, people seeded apart, the director run on the server with a mirror on every client, spectating, dropouts replaced by knights, the online record and rewards. **Docs:** `STUDY_GUIDE.md`. Planned at v0.22.2; **built at v0.27.0** | **An 8-entrant tourney rides to its ceremony on Azure**, measured by `tools/grand_check.sh`: the unready kicked, a private code joined, people seeded apart over 1,000 draws, a dropout's place taken by a knight, every spectator printing the same bracket digest, the placings posted; the lobby and brackets shot **and looked at** |
| **M28** | 2v2 ([Online play](#online-play-m23-m28)) - duo parties and paired solos, roles by choice and by preference, a separate 2v2 ladder, couch pairs in casual, a knight second for a partnerless solo, and 2v2 brackets in the Grand Tourney; the 2v2 killcam fixed for the dead only. Planned at v0.22.2; **built at v0.28.0** | **A duo and two solos ride a ranked 2v2**, measured by `tools/team_queue_check.sh` (Compose, 80 ms / 5%): the duo (by a party code) waits its 30 s for a duo and rides the solos, each in the seat they asked for; first to 5; all four read one Reckoning; the 2v2 ladder holds what openskill.py gets replaying the match with teams, to three decimals, and the 1v1 ladder is untouched. A couch pair (one account, two chairs, slots 0 and 1) rides casual against a solo who read "No partner yet. A knight rides second in 1:00." and was found with a knight second 60 s after queueing; the service holds the pair once, its seat "pair". A 2v2 Grand Tourney - a duo and a solo with a knight second - rides to its ceremony, every client printing the server's draw and the same final bracket, and the service holding every placing. `tools/team_shots.sh` takes 21 pictures **and they were looked at** |
| **M29** | First person ([First person](#first-person-m29)) - first person scoped or not, with a centred dynamic CoD-style crosshair that dims while the rifle cannot fire; the sight moved to the eye, so every shot leaves from it; the view turned every frame and a shot fired along the aim drawn; magnetism for pads only; the rifle in gauntleted hands, shouldered over the scope-in; your own body without helm or arms; other riders shouldering the rifle, with arm hitboxes that follow; the wheel eased; ±85° of pitch; the second's plate on its riding keys, with a slit and a window clearer at night; the killer's eyes then a bullet cam; the view falling with you; spectators in a rider's eyes with a chase toggle; a couch split setting, top and bottom by default; a crosshair editor, CS-matched and scoped sensitivity, viewmodel bob and field of view. Planned at v0.28.1; **built at v0.29.0** (2026-11-20) | **The crosshair is the shot line, measured** by `tools/fp_check.sh`, in sections: (1) at every scope blend from 0 to 1 the camera's centre ray is `Rifle.line_for` with no cone, in 1v1, in both 2v2 seats, leaning, and through the eased wheel; (2) mouse motion injected between ticks turns the camera that frame, and a click between ticks fires along the aim drawn on its frame, which the host resolves with zero divergence; (3) a pad rider is pulled at the hip and scoped and a keyboard rider is not; (4) the drawn arms sit on their capsules at the hip and shouldered, and a rewound shot at a raised arm grazes; (5) the second's plate rides its keys through ±60°, freezes under the glass, and a bot second still covers; (6) the eased wheel takes the same ticks and crosses at the half-turn, host and client agreeing (`round_check`); (7) a version 3 `settings.json` migrates (mouse aim ÷ 22) and the crosshair editor's choices survive a restart. **Every `tests/net` check passes A/B against v0.28.0** - the `shot_check` sweep and clamp, `team_check`, the `bot_check` ladder, `migration_check`, `split_check` - with the eye as the origin and the aim drawn as the aim fired. `world_check` shows no sky below the horizon from the eye (±85° of pitch) or the chase camera. `tools/fp_shots.sh` shoots the hip view at each pass range by day and night, a scope-in at 180 ms, looking down at your own body, the 2v2 primary's and second's views through the slit and the window at noon and at night, a shouldered opponent through the scope, the wheel, the lean, both couch splits, the killer's eyes and the bullet cam, the fall, a spectator's eyes and chase, and the new Tinkerer pages, **and they are looked at**. `menu_check` walks the new rows; `perf_check` measures the viewmodel at one view and two; the mix, with the listener now at the eye, is judged by ear |

M12 and M13 replace M11's CC0 packs rather than revising them, and deliberately inherit its instruments: the fit discipline, the four thresholds in `tools/pageant_report.gd` and the `--greybox` A/B all carry over unchanged, which is what makes the swap measurable rather than a matter of taste.

M17 and M18 split the world from its weather (settled at v0.16.3) for the same reason M12 and M13 split. M17 carries the risk: a world that hides its edge from every camera and is rebuilt live without a hitch. M18 lights it. **M17 is built (v0.17.0), and so is M18 (v0.18.0).**

**M20 is built (v0.20.0)**: its done-when is `tools/tourney_check.sh`, and the pages are shot by `tools/tourney_shots.sh`. Two things it measures differently from the row above: the ride runs a pilot (plain Champion bots in the person's chairs, `--tourney-pilot`), since nobody is at the keys; and the couch is ridden by bots in the people's own chairs (`--tourney-autoride`), which keeps them seated and credited - an idle rider against a knight once lasted fifteen passes at 140 m unshot, so waiting on a kill made the check a matter of luck. A whole couch tourney rides to its end that way, the pair's final a split duel, and each profile's record holds exactly the matches its lineups seated it in. What was settled at Start M20 is in [The field and the tourney](#the-field-and-the-tourney-m19-m20).

M19 and M20 split the field from the tourney (settled at v0.18.5). The knights reach every mode, so they stand on their own and are checked on their own before a bracket is drawn from them. M19 carries the risk to the netcode: knight ids on the wire and styles under rollback. M20 carries most of the new pages, and the crowd. **M19 is built (v0.19.0)**: its done-when is `tools/field_check.sh`, with two changes to how it measures. The ladder is measured against a rider that keeps its line, since bots aim where a rider is and bot_check's square-wave strafe made one tier's cadence miss every head. "In the turnaround" became "at a back", once the horses have crossed. What was settled at Start M19 is in [The field and the tourney](#the-field-and-the-tourney-m19-m20).

**M23 is built (v0.23.0)**: its done-when is `tools/steam_check.sh`, and `tools/steam_live_check.sh` is real Steam on this machine, run only when asked. What was settled at Start M23 and what the build found are in [Online play](#online-play-m23-m28).

**M26 is built (v0.26.0)**: its done-when is `tools/queue_check.sh` on Compose, and the pictures are `tools/queue_shots.sh`'s. The service's own tests (`cd service && ../tools/dotnet.sh test`) check OpenSkill against openskill.py's numbers. By hand: PC against the Deck on prod, once each account is on its own Steam login. What was settled at Start M26 and what the build found are in [Online play](#online-play-m23-m28).

**v0.26.1, found by the M26 hand test:** the Pavilion's on-screen Leave was the page kit's plain Back button, which closes the page and nothing else; B went through `RoomPage.back()`, which asks and leaves. On a dedicated server the player stayed seated and unready under an uncovered arena where no pass forms (endless ammo, shots that never land), the Pavilion came back at the room's next change, and the ready cap started the match. Every check pressed B or emitted the room page's signal, never the button. `MenuPage.back_button_asks` routes a page's button through `back()`; `tools/queue_check.sh` section 6 presses the real button.

**M27 is built (v0.27.0)**: its done-when is `tools/grand_check.sh` on Compose (four sections), with `tools/azure_check.sh` section 8 riding a Grand Tourney on Container Instances; the pictures are `tools/grand_shots.sh`'s. By hand: a private lobby's Steam invite, PC to the Deck on its own account. What was settled at Start M27 and what the build found are in [Online play](#online-play-m23-m28).

**M24 is built (v0.24.0)**: its done-when is `tools/dedicated_check.sh` (`DOCKER=1` runs the image built by `tools/server_image.sh`). What was settled at Start M24 and what the build found are in [Online play](#online-play-m23-m28). Nothing in the menus reaches a dedicated server until M26; `--join=ADDRESS --ticket=JWT` does.

**v0.23.1, found by the M23 hand test:** a 1v1 room left with one rider - the Deck, after the PC host was killed - was awarded match after match, a new world each time, with no way out but closing the game. M9's award for an empty side (`MatchSim._award_abandoned`) guarded on the current phase or on the newest entry, one each; a rematch schedules its forming a few ticks ahead, so for those ticks the current phase still read the old match's end and the newest read forming, and neither guard held. Every room a rider is left alone in did it, not only a migrated one, but no check left one there. Two fixes, each enough alone (measured: with the sim's guard put back, the room's held): the award asks both, and a room concludes only a match it is riding. `tools/steam_check.sh` section 3b kills a 1v1 room's host and holds the one left to one result, an open room and a working Leave.

**M22 is built (v0.22.0)**: its done-when is `tools/purse_check.sh`, and the pictures are `tools/purse_shots.sh`'s. What was settled at Start M22 and what the build found are in [The Long Road](#the-long-road-m21-m22).

**M21 is built (v0.21.0)**: its done-when is `tools/road_check.sh`, and the pictures are `tools/road_shots.sh`'s. Three ways it measures beyond the row above. The pilot sets off already wounded (`--road-carry`), because a Knight seldom takes a wound that it survives. The fall is ridden from the stretch's own town save, with lives set low (`--road-set-lives`). The read covers every joust hour in every season's weathers, 88 worlds where M18 measured 16. What was settled at Start M21 and what the build found are in [The Long Road](#the-long-road-m21-m22).

M21 and M22 split the road from the purse (settled at v0.20.1).
- **M21 carries the risk:** carried condition in the sim, the world rebuilt and blended at every stop, and the new seasons, which must still read at 500 m.
- **M22 is mostly pages and tuning** over the seams M21 leaves: per-chair perk ids in the rules, and the director's stops.
- **First, v0.20.2:** a patch of its own takes the base supply from three rounds a pass to five and the cap to seven, as TODO.md asks, so the purse's chamber upgrades have room.

M10's Steam transport was skipped rather than dropped: nothing in M11 depends on it, and the `NetTransport` seam it slots into is unchanged. Matchmaking and ranked sit beyond M11 and are explicitly enabled by the `ServerProgressionStore`, headless-capable `sim/`, and serializable `MatchState` seams built in from the start.

**M29 was planned at v0.28.1** ([First person](#first-person-m29)), as one milestone. Most of it is drawing and pages; what it carries for the netcode is three changes the net checks have to show cost nothing: the shot's origin moves to the eye, a shot fires along the aim drawn rather than the aim simulated two ticks later, and the arm hitboxes move with the aim in the rewind. Start M29 begins by fitting the eye, the hip pose and the plate's slit and window by render.

**M29 was built at v0.29.0** (2026-11-20), in one session after seven questions at its Start and an eighth during the build:
- **The done-when:** `tools/fp_check.sh` passed all seven sections, the second over 80 ms / 5% with the simulated aim held a degree off the chest and every shot along the drawn one: every shot resolved on the host found a rider in both runs (18 of 18, then 19 of 19, the second under the final arm rule), and every one on the client, none diverged.
- **The A/B against v0.28.1**, interleaved: `shot_check` 16-17 riders found of 18-19 on both, every sweep arm (0 to 250 ms, the 600 ms clamp, the proxy) passing on the tree; `team_check` and `split_check` passing on both; `bot_check` passing on both once its pair arm let a score trail by one sample. The tiers ordered as they must (0.296, 0.375 and 0.692 kills a shot) and the duel's champion landed 18 of 20 for 5 kills, against 19 of 19 for 4. `migration_check` passed on v0.28.1 and failed on the tree, twice each: an M9 bug in rebasing, fixed (Notable Risks).
- **The arms**: built following the rifle, they covered half the reachable chest and, shouldered, 40% of the head (the bot check's duel went 20 hits for 12 grazes and one kill); asked, the rule became that an arm only takes a round that would miss the body.
- **What the pictures found**, in `tools/fp_shots.sh`'s 48: an overlay shader that failed to compile and drew the whole view white (a uniform named `fade`, the name of a local in its bead function); the rifle's receiver crossing the glass once shouldered; an unpainted white rifle in the killcam; the killcam's first frame drawn from the middle of the world; a bullet cam that ended on the victim's banner; a dead second told how to move its plate; the shot tool's own hands left on the rider. All fixed. The Grand Crown's points, wound inside out since M27, were found by `forge_check`'s facing section on the way.
- **The rest of the suite passed beside it**, with `menu_check` walking the new rows and the Crosshair page and `world_check` the eye at ±85°: 962 gdUnit cases.

**M23-M28 were planned at v0.22.2** ([Online play](#online-play-m23-m28)). M10 folds into M23. They split by risk, each standing on the one before:
- **M23 carries Steam:** a native library, a second transport under host migration, and a 480 ticket that may not verify.
- **M24 carries the dedicated server:** the first arena with nobody in a chair, and the absent rider.
- **M25 is the cloud, and has no new gameplay.** The Azure account is opened at Start M25, not before, so the 30-day credit covers the first deploys.
- **M26-M28 are the modes** over those seams.

---

## Verification

**Netcode (the part most likely to be subtly wrong):**
- Run two or three local instances against `DebugLatencyTransport` at 0 / 40 / 80 / 150 / 250 ms with 0–5% loss. Hit registration must stay honest from the shooter's view at every setting.
- Assert in-sim that a shot resolved by the host matches the shooter's local prediction; log and surface divergences rather than swallowing them.
- Verify the rewind window clamp: a 400 ms-ping client must not be able to kill someone who reached cover 300 ms ago.
- Host migration: kill the host process mid-round and confirm the match resumes with identical scores, ammo, wounds, and shield state.
- **2v2 (M5):** four real processes, one per seat, at 80 ms / 5% loss. Both seats of both teams must agree about phase, pass, round, sides, score, the plate and every seat's condition — and the handoff must land on the same tick everywhere, since it moves a rider's hitboxes.
- **Generated art (M12-M13):** a generator is checked in two directions and they catch different things. That it *reproduces* is `md5sum` over `resources/art/generated/figures/` against a fresh run into a temp directory - the same section `pageant_check.sh` already runs over the sounds, and the only thing standing between a committed `.res` and an unexplained binary. That it is *correct* is `tools/pageant_report.gd` unchanged, measuring generated vertices against the same capsules it measured downloaded ones against, which is the only reason the swap can be claimed to have cost nothing. Neither answers whether it looks right: that is `tools/screenshot.sh`, and a horse is the one model in this game where the check passing and the picture being wrong are both likely.

- **Art and audio (M11):** an art pass fails invisibly, so none of it is checked by looking. Every drawn vertex of the horse and the rider is skinned on the CPU into the pose the game puts it in and measured against the capsules the rewind resolves against - the skull on the head volume, the hands on the arm capsules, the plate inside the slab that stops a round, the barrel where a tracer leaves. The audio is checked by reading back what *would* have been played: a harness has no ears, but `SoundField` is pure arithmetic and the mixer keeps every cue it raised, so "an enemy rifle at 491 m arrives 1432 ms later in the far recording, from the right direction" is an assertion rather than an impression. Since v0.13.3 the same log is what proves the horse snorts and the menus click: `snorts=` is read back per match, and `pause_menu_test.gd` stands a dry mixer under the menu to assert that walking the ring makes one sound, pressing a button makes a different one, and dragging a slider makes none. Three passes are needed to cover it, because no single pass contains all of it: a champion opens at 490 m and is dead before the horses are near each other, a squire cannot reach past 185 m so its report arrives inside the near recording's range, and the stereo field only moves in a pass nobody dies in - the crossing is the one place in a round that anything is beside you rather than in front of you.
- **Bots (M7):** practice is a match, so it is checked as one. Each kind fills every empty chair through the ordinary seat mapping and the round forms with nobody pressing anything; the two that promise not to shoot are measured for shots fired and for how far they weave; the three firing tiers are measured for hit rate, kills, and where in the scope-in the trigger actually went. A bot second is measured against **the job it took**, not against the shot the enemy happened to take: one plate covers one of two things, so a plate exactly where it meant to be still lets the other round through. And one run is two processes, because a bot writes input the host owns — so a client's account of a chair nobody is sitting in is the claim that nothing downstream can tell a bot from a person.
- **Lobby room (M15):** the room is checked through the real arena, not a harness sim - four processes at 80 ms / 5% loss, each a `TournamentGrounds` with its `Room` and pages, coordinated by nothing but what the room itself publishes. Agreement is one claim: every peer prints a digest of the results it was shown, and the shell compares them, so "everybody read the same results" is a string compare rather than four counts hoped to match. Riders are ridden by bot brains hung off the players' own riders (written after `LocalPlayer`, so they win), because the subject is the room and not the aim. One measurement shaped it: a 2v2 between bots on a fixed supply barely ends - the seconds' plates soak up two rounds a pass for minutes - so the check's live rule change is free ammunition. And the switches the room flips on `MatchSim` are all off by default, which is the claim the A/B against v0.14.0 tests: every `tests/net` check builds its own sim and should not be able to tell M15 happened.
- **Discord presence (v0.13.6):** what reaches a friends list is decided by pure functions, so `tests/client/discord_test.gd` pins the strings - the mode, the score with this player's side first, the party rule that one player is not a party, and that a harness scene describes nothing. The native half is `tools/discord_check.sh`: the extension registers, every symbol the presence path calls is bound out of Discord's library, and a client is made for this game's application id and torn down - **without ever publishing**, so a check run cannot put a status on whoever is logged into Discord. A checkout without the build or the SDK skips rather than fails, because both are optional by design. Since v0.18.4 it also holds the Linux floor: each Linux build asks for no newer glibc than Godot's 2.28 (`tools/glibc_floor.sh`, which `tools/export.sh` also runs before shipping), and the extension is loaded for real under a glibc 2.28 - Godot started by the Linux SDK's own loader, against that SDK's libraries. Whether Discord *takes* a status is the one thing left, and the game answers it in its own log: `Discord status: shown`.
- **The pause (v0.13.1):** three sections, and the first one is a claim about `addons/netfox/` rather than about this game - which makes it the only check here that an engine or addon bump can falsify on its own. A solo match is stopped for longer than netfox's 1.0 s `stall_threshold` and must come back with the tick, the rider's distance, the phase, the pass and the *time elapsed inside the phase* all where they were left, and must then run on at the right rate: a tick counter that moved further than the number of ticks actually emitted is precisely "the clock read wall time and skipped the difference", and is what netfox does by default. Online, two processes where only one opens the menu - the watcher's clock must keep running, the pauser's rider must keep coasting with its hands off, neither may be frozen, and the two must still agree about both riders. Then a synthesised pad on a real `LocalPlayer`: a held throttle and a held trigger under an open menu must produce no throttle, no edge and no shot, and nothing may fire on the way out. Both halves have a **control arm** that has been run and must fail - the freeze without its realignment reports a 181-tick jump, and the input gate removed reports a shot and an edge under the menu.
- **Splitscreen (M6):** three real processes for four seats, the third holding two. Every peer must agree that the pair's two chairs belong to one peer; the two must carry visibly different input; every shot must resolve for the chair that fired it; and the round must wait for both of them. A pair that was quietly driving one rider twice rides, shoots and replicates perfectly, so "it looked fine" is not evidence here.

- **Host migration (M9):** the host is the thing being destroyed, so it cannot be asked at the end what it believed - which is how every other check here works. Its account is written to its **log** instead, one line per heartbeat that changed it, stamped with the tick it went out on and the wall clock. The successor names the heartbeat it took over from and must reproduce that line field for field; anything newer it is missing must have been sent too recently to have left the host's process. **Not the host's last line**: the debug link holds each packet in the *sender's* process for the one-way delay, so a SIGKILL destroys whatever was still waiting, and a dead host's last line is sometimes a snapshot nobody was ever sent (v0.13.5). And the account is in **answers, not ticks**: a migration deliberately changes every tick it carries, so comparing ticks would fail on a correct handover and comparing nothing would pass on a broken one. What must be identical is what those ticks are asked - how many wounds this rider carries, whether that plate is gone, whether this one is dead. The kill is not on a timer either: it waits for the host to report that damage has actually been applied, because a host killed before anything had happened would hand over four unhurt riders and a 0:0 score, and every comparison would pass on a migration that carried nothing. Finally there is a **control arm** (`--no-migrate`), required to fail: a survivor that simply kept running would otherwise produce a log that looks exactly like a successful handover.

- **Progression (M8):** the two halves fail in opposite ways, so neither is checked by looking. Paint fails loudly but only on a screen, so it is read back off the meshes as materials and shader uniforms — and the half worth having is the negative one, that the banner, body and plate carry no paint, which a screenshot of a patterned horse would pass. Stats fail silently, so the record is parsed back off the **disk** by code that did not write it, and the column it landed in is checked as hard as the number: a second match must add to the file rather than replace it, and the bucket this match is not must not move at all. Two processes wearing different camos are the whole of "everyone sees the camos" — a peer showing its own paint correctly proves nothing about the far end.

**Pure logic (GUT unit tests, no window needed):**
- `ammo_economy` — correct chambering at each threshold, cap respected, re-arm on pass reset.
- `damage` — head/torso/limb/horse/shield outcomes, wound stacking, two-torso-hits-kill.
- Ray-vs-sphere/capsule/OBB math — hit/miss/grazing/edge cases against known-good values.
- `profiles` (M16) — a version 1 save migrates keeping every record and name, is kept as `.v1` once, and grandfathers what was worn; taking a grandfathered camo off locks it; profiles are created, renamed and deleted, at most eight and never the last, and a deleted id is never handed out again; two seats are never on one profile; a hand-edited save wearing unearned paint or a title, or holding duplicate ids, is put right; minting and opening load no camo definition.
- `title_book` / `bindings` (M16) — every title has its words, counts in its own column and is earned at its threshold; a binding replaces only its own column, a clash swaps, a stick binds by axis and direction, the wheel and a release are never captured, only overrides are saved, junk in the file loads as the defaults, and a device re-reads the action map once it changes.
- `unlock_rules` — each criterion fires at the right stat threshold. Driven with the flag **off** (M8), because the shipped behaviour is "everything is owned" and that proves nothing about the day it is turned on: a threshold is met at the boundary and not before, the splits add together, a criterion naming a counter that does not exist fails open rather than making a camo unobtainable, and **practice earns nothing**. From M16 the off position is what ships, and the column is the camo's own: practice earns nothing toward a people camo and nothing but practice counts toward a practice one; every shipped camo is pinned to people at its M8 threshold.
- `stat_sheet` (M8) — combined is the sum of the stored splits and is not itself stored; the two buckets do not leak; a hand-edited file cannot inject a counter, a split or a bucket the game does not declare; and a negative count is clamped away.
- `stats_tracker` (M8) — what a shot is worth, as a pure function: a refusal and a standing dummy are both nothing, a graze and a wound earn nothing, a head shot moves two counters, and a no-scope is a kill fired **before the snap window opens** rather than merely outside it. That last one is tested here and nowhere else, because a no-scope kill needs a round from the hip to land and the hip cone is 6° — forty metres of scatter at these ranges — so shooting at a bot until one connected would be a test measuring a seed.
- `camo` / `loadout` (M8) — every shipped camo is well formed and every id unique; a camo is only offered for its own slot; an unknown id, an id from the wrong slot and an id that is not even a string all resolve to the default rather than to a null material; `bare` is the one id that survives resolution; the palette handed to the shader is always four entries whatever the camo declares; and a palette spanning more than 0.35 of luminance is refused.
- `game_settings` (v0.13.1) — clamped on assignment rather than on save, so a hand-edited file and a dragged slider are one case; a field of the wrong type keeps its default rather than taking the load down; the file survives a round trip, keeps a backup, is recovered from that backup and is set aside rather than lost when it will not parse. And the assertion that is about netcode rather than about a file: a field-of-view override never reaches `rifle.tres`, which both ends resolve a shot against - and `fov_scoped` is identical at 60 degrees of hip and at 110, because the hip cancels out of the arithmetic at full blend.
- `pause_menu` (v0.13.1) — the second suite to stand a **scene** up, for the same kind of reason the armory one does: two of its assertions are about things only a running, paused game would have shown you. That the menu is `PROCESS_MODE_ALWAYS`, without which it would freeze with the match it covers and the game would simply look hung; and that the dim layer stops a click, without which a click past the panel reaches the arena's recapture branch and takes the cursor away from the screen being used. The rest is the wiring a picture would show: the focus ring wraps both ways for a pad, the sliders' ranges and `GameSettings`' clamps are the same numbers, and filling the sliders in is not four players' worth of changes.
- `armory` (M8) — the first suite here to stand a **scene** up rather than test pure logic, and it earned the exception: the preview cameras were being aimed with `look_at` before being added to the tree, which is an `ERR_FAIL_COND` on a node outside the tree, so both silently kept pointing down their own −Z at nothing. The headless check never opens this screen and a screenshot would only have shown it to somebody looking. So it asserts the wiring a picture would show: each camera genuinely looks at its subject and from a distance, the preview meshes wear the camo the profile has on, no paint really is no shader, the record table has a cell per counter per bucket and shows what the save holds, and choosing a camo reaches the file. Rewritten at M16 against the showcase: it has the rider on screen whole and the rifle in close-up, focusing the Rifle picker closes in, the rifle sits where `seat.tscn` puts it; a locked camo shows its progress and is tried on but not saved, with the buzz; something earned is new until worn; profiles are made, struck out (asked first, never the last) and made seat 1's; an honorific and an earned title read as the room will.
- `progression_store` (M8) — a first run is not an error and still has paint; what a match earned survives a reopen; an unchanged store writes nothing; the previous save is kept as a backup and recovered from if the main file vanishes mid-replace; a file that will not parse is moved aside rather than lost, and the session still saves afterwards.
- `round_flow` — pass separations descend as specified and clamp at 140m; no draw state is reachable.
- `shield` (M5) — the plate blocks exactly once, is gone for the rest of the round, comes back at round start, and answers "was it there at tick N" the same way every time.
- The vertical stack (M5) — with a second seated in front, a level shot at the primary's chest is screened and the head is still a kill, stated in metres at each separation on the ladder.
- `seat_table` (M6) — a peer may hold two chairs; a move relocates the player who asked and not their team-mate; a disconnect empties both; a joining second player sits beside the first in a 2v2 and in the other lane in a duel; and both halves of the mapping survive the wire.
- `input_device` (M6) — a pad player's actions resolve to the pad events of one pad id and a keyboard player's to keys and mouse buttons, with neither seeing the other's bindings, and the deadzone coming from the action.
- `bot_difficulty` (M7) — every capability moves the same way down the tier table, so a difficulty setting is not a playstyle; nothing is random, so the same tick makes the same mistake; the aim wander is smooth in time and passes through zero; and the angular half of the error costs more metres with range while the lead half does not.
- `bot_rider` (M7) — a dummy holds its line, a mobile target weaves and never scopes, a duel bot waits out its reaction and brings the rifle onto the enemy's carrier rather than its screen, nobody scopes past the range they will fire at, and a bot second puts the plate in the line, keeps the glass down when it matters, and becomes a shooter the moment it inherits the rifle.
- `practice_range` (M7) — a dummy named 380 m stands 380 m from the mark a rider holds at the start of a round, on ground nobody rides and no shot at an enemy crosses; it has a rider's zones and nobody's condition; and a nearer rider clears the dummy index as it takes the hit.
- `ray_math` long range (M7) — a head at 500 m resolves by aim and not by rounding: stepping across it in centimetres changes hit to miss at the radius, and the returned distance survives the range. See the M7 result below for what this was before.
- `aim_assist` (M7) — the point the magnetism pulls toward is a chest hit at every separation on the ladder, which the middle of the torso capsule is not; friction slows the player's own input without reversing it; the pull settles instead of oscillating; and a dead rider is not a target.

> **M4 result: the match loop is closed, and the killcam found two bugs in a
> camera that had been playtested twice.**
>
> **The done-when is `tools/match_check.sh`**, which plays a first-to-3 to its
> end as two real processes and then asks for a rematch. It checks what only
> exists once rounds are strung together: that the match *stops*, that both
> peers stop on the same tick with the same winner, that nothing but the
> rematch starts afterwards, and that the reset lands on both ends. At 80 ms /
> 5% loss and again at 250 ms, both peers ended 3:0, stopped on tick 1604 and
> 1603 respectively, put a fresh round on the line, and agreed at every sample
> tick about phase, pass and round. It found the rematch never starting:
> `restart_match` schedules the return to FORMING a little ahead, like every
> transition, so the start it attempted was refused by the phase still in force
> and nothing asked again.
>
> **The score is the one piece of state in this game that is never
> re-derived.** A rider's position, phase, side and ammunition are all functions
> of the tick; a round win is a decision that happened once and is only
> accumulated. So it is the one thing a sample-tick comparison had to add — and
> the comparison then had to learn that *behind is not wrong*, exactly as M3's
> side comparison did. The result travels as a reliable message, so for the half
> round trip it is in flight the two peers genuinely hold different scores. That
> window is harmless by construction, because **when the match stops is a
> timeline entry, not a function of the score**: both arenas stop on the same
> tick whatever either believed on the way there.
>
> **No draw is reachable, and that is now proved rather than argued.** Every
> round moves exactly one lane's score by exactly one - the pass ladder repeats
> at 140 m until somebody dies, and M3's rail-end backstop guarantees the ladder
> keeps descending - so two scores that only ever rise one at a time cannot both
> reach the target. `tests/sim/match_flow_test.gd` walks all 15 reachable scores
> from 0:0 rather than sampling.
>
> **The killcam is a picture, not a claim, and it is built that way.** Both
> riders are rebuilt from a ring of the same rails scalars the hitbox history
> keeps, and a second `CameraRig` is pointed at the killer - so the replay runs
> through the same pose function, the same rifle mount and the same
> third-person-to-scope blend as the ride, at a tick in the past. Nothing is
> sent: every peer records its own view, because the host already resolved the
> shot and broadcast its answer, so no part of the match depends on what the
> replay shows. The shot itself is not re-derived either; the tracer is drawn
> from the host's own origin and impact point.
>
> **What the replay ring had to learn: a skipped tick costs a slot.** The
> recorder runs once a frame, and a frame at 50 fps runs the tick loop more than
> once, so the ticks it is handed routinely skip. The ring addresses a tick by
> counting back from its write head, so closing those gaps up left every sample
> older than the first gap answering with its neighbour's pose - a replay a
> third of a metre out at a gallop, which at 500 m is most of a head.
>
> **Two camera bugs, both older than M4, both invisible until a frame was
> frozen mid-scope-in.** That is the interesting part: the scope-in lasts 260 ms
> and the snap window opens at 180, so *every quickscope in this game is fired
> part-way through the blend* - and nothing had ever looked at that moment
> except a player moving through it in a tenth of a second.
> [br]1. The third-person orbit was damped from the camera's own position, which
>    is that orbit already lerped toward the sight. Scoping in fed the scoped
>    position back into the orbit and collapsed it onto the rider, so
>    `looking_at` from there pointed nearly straight down and a fraction of that
>    was mixed into the view.
> [br]2. The camera reached the sight only at full zoom, so it spent the whole
>    scope-in a few centimetres inside the rider's own chest. It now leads the
>    zoom and is on the sight by about 160 ms - before the window opens - which
>    is what makes "the scoped view is the shot line, exactly" true of every shot
>    worth taking rather than only of a held scope. A rider also stops drawing
>    the parts the camera is standing in: its torso and its banner, never its
>    horse or the horse's neck, which it must be able to see blocking a low shot.
>
> And in the simulation, the same moment from the other side: **the rifle comes
> down when the horse stops.** Scope time only advanced while riding, so it
> froze wherever the round ended and a player scoped as the kill landed watched
> the killcam and the scoreboard through a stuck scope.
>
> **`tools/screenshot.sh` is new, and it is why those three were found.** It
> rides a scripted pass to a kill on the GPU at the Deck's 1280x800 and writes
> PNGs of the lobby, the line, the charge, the scoped view, the killcam and the
> scoreboard. The manual half this document asks for at every milestone needs
> eyes, and a headless harness has none.
>
> **Still not claimed: Deck-class hardware.** This document schedules profiling
> at M4, M6 and M11. The frames above are at 1280x800 on a desktop GPU, which
> answers the layout question - the HUD reads, the 500 m silhouette is findable -
> and says nothing about frame time on the machine that matters. Two milestones
> now owe it.

> **M5 result: 2v2 plays, and the two faults that cost most were both about
> something that looked already solved.**
>
> **The done-when is `tools/team_check.sh`**, four Godot processes to four
> chairs. At 80 ms / 5% loss and again at 250 ms, all four peers agreed at every
> sample tick about phase, pass, round, both mounts' sides and the score; the
> three deaths of the round were dated identically on all four, which is what the
> handoff is derived from; the plate was spent and the glass read; and no peer
> saw an unexplained shot divergence. The round it plays is the one the role was
> designed for: the plate takes a round, the screen dies, the primary follows.
>
> **netfox's input history holds one owner's input per synchronizer, and nothing
> says so.** M5 began with one synchronizer a mount carrying the horse's state,
> both riders' state and both riders' input — which netfox looks built for, since
> `_submit_input` decodes an arriving packet against
> `get_properties_owned_by(sender)` and `get_owned_properties()` filters per
> node. It is not.
> `_RollbackHistoryRecorder.record_input` extracts the properties the *local*
> peer owns and writes them with `set_snapshot` — a replace, not a merge, though
> the buffer has a `merge` the author wrote for something. So on the host,
> recording its own input for the **empty second chair** overwrote, every tick,
> the snapshot the client's `_submit_input` had just stored for the primary.
>
> It presented exactly as M1's first fault did, and deserves measuring the same
> way: the client's horse rode a flat gallop on the host at **14.000 m/s and lean
> 0.0000**, passing d=117.500, 145.500, 173.500 at 120-tick intervals, while on
> its own screen it was weaving and braking. No warning, no divergence counter,
> nothing in either log. **Two players on one authoritative body is outside what
> one synchronizer does**, so a mount now carries one per rider: the primary's
> holds the rails as well, because the rails are what a driver's input moves.
>
> **A guard that remembered across rollback loops skipped a tick for real.** Both
> synchronizers have the mount in their node list, so both offer it every tick
> and `Mount._rollback_tick` takes the first offer. Keyed to a single last-tick
> it also dropped the *first* tick of the next loop, because netfox resimulates
> overlapping ranges — so that tick was restored from authoritative state and
> never advanced, and everything after it in that loop was computed from a stale
> pose. What it corrupted most visibly was scope time: three quickscopes in
> thirteen missed their window. It is cleared per loop.
>
> **And prediction has to be set for every synchronizer on every assignment, not
> only for the seats that change hands.** On a client the arena is built before
> the session exists, so `multiplayer.get_unique_id()` is still 1 and every
> seat's input authority is 1 — every synchronizer therefore starts out
> predicting. Correcting only the seats whose peer id moved left the ones that
> never move predicting for the life of the match: an unclaimed second's chair is
> *always* peer 0, so in a 1v1 its synchronizer kept predicting the opposing
> mount, which advanced it four ticks past the state the client had been sent.
> One quickscope in thirteen resolved a chest hit against a rider the host had
> half a metre further back. M1's second fault, re-entering through a stale
> initial value rather than through the wiring.
>
> **The timeline was broadcast only when it changed**, so a peer joining a round
> already under way sat in FORMING for the rest of the match while everyone else
> rode. Found by the third process of a four-process check. It now goes out with
> the seat mapping, which is what "a late joiner needs no catch-up path" was
> always supposed to mean.
>
> **The geometry did not survive measurement, and is better for it** — see "The
> second (2v2)" above. Two upright riders in line screen a head as surely as a
> chest, so the second crouches; a plate tilted up presents its edge and stops
> nothing, so it is held flat and only moved; and at 1.2 m the plate is wider
> than its own arc, so what the second chooses is whether it is up rather than
> which teammate it covers.
>
> **Still not claimed:** the feel of any of it, and Deck-class hardware. Nobody
> has ridden a second on a stick. The crouch, the raised sight, the glass's
> wander and the plate's swing rate are all unplayed numbers, and the balance
> pass docs/DESIGN.md gates on M5 playtesting has not happened. Three milestones
> now owe Deck profiling.

> **M6 result: splitscreen works, and everything it broke was something that
> had only ever been true because a peer was a player.**
>
> **The done-when is `tools/split_check.sh`**, three processes for four chairs.
> At 80 ms / 5% loss and again at 250 ms, all three peers agreed that lane B's
> two chairs belonged to one peer, agreed which peer, and agreed at every sample
> tick about phase, pass, round, both sides and the score; every trigger pulled
> was resolved for the chair that pulled it; and the first round formed only
> once all four chairs had declared themselves ready.
>
> **The hardest thing to test was that two players are two players.** A pair
> quietly driving one rider twice rides, shoots, replicates and looks completely
> normal from every other peer - there is no divergence, because there is nothing
> to diverge. So the check measures the angle between the pair's two riders' aim
> and requires it to be large: its second sweeps its plate while its primary
> tracks a rider, and the two swing 40 degrees apart. The first version instead
> gave the two players different *targets*, and the two chairs of an enemy mount
> are 0.7 m apart - a tenth of a degree at 300 m. It reported 1.1 degrees and
> could not have told two players from one.
>
> **Three faults that had been there since M5, all found by looking rather than
> by a harness.** The common cause is worth naming: every one of them lived on a
> path no automated check runs. The harnesses write `Rider.input` directly and
> aim with `AimAssist.aim_from`; the screenshot tool frees the `LocalPlayer`
> before it captures anything. So nothing had executed the real input path, or
> rendered a second's view, since the milestone that created both.
> [br]1. **`AimAssist.aim_at` still called `Rider.pose()`**, which M5 deleted when
>    it split the horse out as a `Mount` - and the flat `sight_offset` it used
>    stopped being the whole answer when a primary gained a raised sight.
>    Magnetism had been throwing on every frame a local player aimed, for a whole
>    milestone.
> [br]2. **A second's own plate filled its own glass.** It holds a 1.2 x 1.0 m
>    plate at arm's length in the direction it is aiming, so a camera at its
>    sight looks into the back of it. The role shipped unplayable from the one
>    seat it is played from, and nothing had drawn that seat's view.
> [br]3. **The cone ring on a second's glass described its primary's rifle**,
>    because the rifle belongs to the mount. A number about somebody else's shot,
>    on your own glass.
>
> **And one the new check found: `seat_assigned` fired mid-mutation.** One
> application of the seat mapping can move several chairs - a pair arriving moves
> two - and a listener told about the first while the rest were still being
> applied saw a half-reseated arena. The harness readied every chair the machine
> held when the arena filled, was told the last chair was claimed before
> `local_riders` had been rebuilt, and so readied one of a pair's two players.
> The round then waited for ever for a key nobody could press. Signals are now
> emitted once the whole table, the authorities and the prediction have settled.
>
> **Every view is a `SubViewport` now, single player included**, and that was a
> deliberate trade. The alternative - the one view on the root viewport and two
> in subviewports - is two rendering paths, where the one most people play is
> the one the splitscreen checks never touch. The cost is a full-screen blit.
> The first attempt rendered nothing at all, because the manager was a `Control`
> parented to a `Node3D`: it is never given a rect to anchor against, sits at
> zero by zero for the life of the scene, and looks exactly like a broken camera.
>
> **Still not claimed: Deck-class hardware, again - but the instrument is built
> and shipped.** `--profile=SECONDS` is a flag on the exported binary rather than
> a harness in `tools/`, because a Deck has no checkout, no pinned engine and no
> shell, and the export filter leaves that directory out. On this desktop (RTX
> 3080, Mobile, 1280x800) one view costs 0.46 ms mean and 1.72 ms at the 99th
> percentile, and two cost 0.62 ms and 1.97 ms, the second viewport costing about
> as much GPU time as the first. That is a measurement of a desktop and the
> target is a Deck. Three milestones owe the number; what is owed is now a run
> rather than a tool.
>
> **Also not claimed: the feel of any of it.** Nobody has played splitscreen.
> Whether 62 degrees of horizontal view is enough to judge the tilt by, whether
> a 0.78-scale HUD reads at 640 px, and whether two people on one sofa can both
> find a 500 m silhouette are all questions for a sitting with two pads.

> **M7 result: the bots play, and three of the faults they found were older
> than they are.**
>
> **The done-when is `tools/bot_check.sh`**, eleven runs that play each practice
> kind as a real match rather than asserting anything about one. Dummies and
> mobile targets fill every empty chair through the ordinary seat mapping, fire
> nothing, and are killed by the harness three times each - which is also the
> proof that a bot is a rider in the simulation and not a decoration. The three
> firing tiers go through the whole shot path, and get harder down the table: over
> the same seeded run, hit rates of 10%, 16% and 47% and kills of 1, 3 and 9. The
> shape of the difference is visible in where the trigger went, measured off the
> scope-in: a squire's shots land between 133 and 350 ms with half of them outside
> the 180-280 ms window, a knight's are all inside it, and a champion's sit between
> 233 and 250 ms and all nine of its hits are heads.
>
> **Those three runs suspend the ammunition economy and shorten the ladder**, so
> that a hit rate has shots behind it rather than the three a pass hands out. The
> claim that matters is made separately with nothing turned off: under the shipped
> rules, on the 500 m ladder, a knight takes 9 shots, lands 5 and kills the rider.
> Practice is a match you can lose.
>
> **And the champion is not a sparring partner.** With the harness shooting back
> it landed 26 of 30 and took the match 9 rounds to 2 - against a rider that puts
> its reticle exactly on the head, leads the input delay, and fires inside the snap
> window every cycle. That number is a measurement, not a balance pass: what it
> says is that the top tier is comfortably stronger than a flawless robot, which
> is almost certainly stronger than it should be for a human practising against
> it. The first thing a playtest should do is turn the champion down.
>
> **A tier is a set of human limits and never a hit roll.** That was the M7
> decision and it is the one that shaped everything: reaction, swing rate, aim
> error, window timing, how much speed it gives up to settle the sway, how far
> out it is willing to try, and whether it believes it can take the head. A bot
> could have been made harder by rolling against a target hit rate and bending
> the round to match, in far less code - and the game would then have contained
> two kinds of bullet, one resolved by `LagCompensation` and one by arithmetic.
> Nothing in the bot's behaviour even reads its own hit count, because a bot that
> knew its hit rate would be a bot correcting toward one.
>
> **A head at 500 m was being resolved by rounding, and had been since M2.**
> `Vector3` holds 32-bit components, so every dot product in `RayMath` carries
> about seven significant figures. The textbook sphere discriminant is
> `b*b - (mm - rr)`, and at 500 m both of those terms are near 250,000 - where
> representable values are 0.031 apart, while the entire answer for a 0.17 m head
> is `rr`, 0.029. Measured against a head at 500 m, the old form returned +0.031
> dead centre, exactly 0.000 at both 0.14 m and 0.169 m off, and -0.031 at 0.25 m
> off: no resolution anywhere inside the head. The capsule form was worse - a ray
> straight down the axis of a 0.12 m arm at 500 m came back a clean miss.
>
> This is the shot the game is named after, and it failed in the quietest
> possible way. The zone that came back was always plausible; the shooter and the
> host always agreed, because both ran the same broken arithmetic, so **M2's
> done-when was satisfied throughout**; and the only symptom was long shots that
> felt like they should have landed. Every case in
> `tests/sim/ray_math_test.gd` was written at a handful of metres with the volume
> dead ahead, which is exactly where the two large numbers are identical and
> cancel exactly. It took range and an angle together to see it, which is what
> the practice dummies at 500 m turned out to be. The sphere now takes the
> perpendicular miss distance and the capsule is written as cross products, so
> nothing large is ever subtracted from anything large; both track the true
> answer smoothly and change sign exactly at the radius.
>
> **The magnetism was pulling controller players onto the horse.** `AimAssist`
> aimed at the torso capsule's centre, 2.05 m. The horse's neck tops out at
> 2.135 m and a rifle's sight sits at 2.12 m, so a level shot at that point
> resolves as `ZONE_HORSE` at 500, 380, 280, 200 and 140 m - every separation on
> the ladder. The one feature that exists so a thumbstick and a Deck stay
> competitive with a mouse was dragging the reticle onto cover. The reachable
> chest is the band above the neck, which M5 already knew (`second_test.gd` has
> `test_a_lone_rider_can_be_shot_in_the_upper_chest`) and the assist was never
> told. It is now one named constant, `Hitboxes.CHEST_POINT`, that both the assist
> and the bots aim at - the bots found it by landing every single early hit on
> the animal.
>
> **The plate could not reach what M5 says it covers.** The M5 decision is that
> it covers the primary's head *or* the second's chest, and `second_test.gd` pins
> both - by writing `shield_pitch` directly. Through input neither a player nor a
> bot could get there: the swing follows the *clamped* aim, a rifle's pitch stops
> at 25 degrees, and the plate's own arc is 60. From a pivot at 1.95 m on a 0.55 m
> arm that is a plate topping out at 2.68 m against a head at 2.86 - short by
> 0.18 m, every time, for the whole of M5 and M6, with the test passing
> throughout. The clamp now follows the instrument: an arm holding a plate
> overhead is not holding a rifle. The cost is paid honestly, because aim is also
> where a rider is looking - a second screening high is looking high, and cannot
> read the field while it does.
>
> **And one the bots found about themselves: a second that re-reads the threat
> never arrives anywhere.** The first build chose what to cover on its reaction
> cadence, every 320 ms. The two candidate positions are a hundred degrees apart,
> the plate swings at 150 deg/s, and an enemy's aim wanders across the midpoint
> constantly - so it spent entire passes in transit and arrived at neither,
> measured as a plate in the line on 14 of 552 chances. The fix was already
> written down: docs/DESIGN.md says the second chooses *every pass*. It now takes
> a job when the threat first comes inside the range a plate matters at, and keeps
> it until the pass changes - 361 of 368 chances with the plate where it meant to
> be. The yaw had a second fault hiding under the first: covering a head behind
> and above the pivot asks for a nearly vertical plate, and a vertical vector has
> no horizontal part worth taking an angle of, so the yaw was float noise that
> clamped to the edge of the arc and parked the plate 0.48 m off to one side. It
> is taken from the bearing to the muzzle now, which is the right number anyway.
>
> **Measuring a screen means measuring the job it took, not the shot that
> came.** One plate covers one of two things, so a plate exactly where it meant
> to be still lets every round aimed at the other one through. The check therefore
> asks whether the plate stands between the muzzle and the point *the bot chose*,
> and counts separately how often it also happened to be in the way of the shot
> actually being lined up (14 of 552, which is the luck). It also excludes the
> ticks where the second has the glass up - it is reading a range and the plate is
> frozen, which is the trade the role is built on - and the ticks where the rifle
> is behind the pair after the crossing, which no position in a 60-degree arc can
> answer.
>
> **Still not claimed: the feel of any of it.** Nobody has played against a
> champion, and the one thing the numbers do suggest is that it beats a machine
> that never misses. Whether a squire is a useful first opponent or a joke,
> whether the gap between the tiers is in the right places, and whether the
> standing dummies are where a person would want them are all questions for a
> sitting. The numbers above say the tiers are different from each other; they say
> nothing about whether any of them is fun.
>
> **The manual half found two things a harness cannot see.** The in-arena debug
> overlay had been announcing M6 since M6 - harmless, and the kind of thing only
> a screenshot catches. The other was not harmless: the range boards were
> `fixed_size` Label3Ds, which hold their size in pixels at any distance. Ten of
> them smeared into an unreadable line along the horizon, and scoping at 14
> degrees of field of view blew each one up until it filled the scope and hid the
> target behind it. Every automated check passed throughout, because none of them
> renders anything. A practice range that makes it harder to see what you are
> shooting at is worse than no range; they are sized in metres now, and stop
> drawing past the longest pass.
>
> **Both exports run it.** The Linux build hosted solo practice on the GPU
> (Mobile, RTX 3080) with the range out, and a knight wounded the player at tick
> 491 and killed at 580. The Windows build under Wine did the same against a
> champion, which needed 149 ticks.
>
> **Still not claimed: Deck-class hardware.** Four milestones now owe it. The
> instrument has shipped since M6 (`--profile=SECONDS` on the exported binary),
> and M7 adds up to three bots and ten standing dummies to the arena - which is
> more to simulate and more to draw than anything measured so far, and therefore
> the first version of this game where the number might actually move.

> **M3 result: both are settled, and the draw needed a second guard.**
> The ladder and the clamp are arithmetic
> (`tests/sim/round_flow_test.gd`). The draw is not: a pair that drifted off
> centre can reach a state where the gap *cannot* reopen to the next pass's
> separation, because a rider is pinned against the end of its rail - so the
> ride-out would never end and the round would never resolve. `turn_lane_margin`
> (40 m) forces the turn anyway. Riding out of lane was M1's "the horse simply
> runs out of lane"; it is now the thing that guarantees a round finishes.
>
> **M3 added `tools/round_check.sh`**, which plays a round to a kill as two real
> processes and compares what each peer believed at every sample tick. It is the
> milestone's done-when, and it is the only test in the suite that plays more
> than one round - which is what caught the round start being undone by
> rollback. It runs the economy and the damage model switched **on**, where
> `tools/shot_check.sh` switches both off to isolate hit registration; the
> headline from M2 is re-asserted under M3's conditions and still holds.

> **M2 result: the two bullets M1 deferred are done, and one of them needed a
> harder case than the design's own sweep.**
>
> - *"Assert in-sim that a shot resolved by the host matches the shooter's local
>   prediction."* Done, as the central assertion of `tools/shot_check.sh`, and
>   as a hard equality rather than a tolerance — see the result note under
>   "Lag-compensated hitscan". Divergences are counted, printed with both
>   answers, and surfaced on the in-game overlay while riding, never swallowed.
> - *"Verify the rewind window clamp."* Done twice, because one test could not
>   carry it. The geometry claim — a 400 ms view time is cut to 250 ms, and a
>   target who has since weaved away cannot be hit where it was — is a unit test
>   in `tests/sim/lag_compensation_test.gd`, where the arithmetic is exact. That
>   the clamp fires on a real link is a `CLAMP=1` run at 600 ms round trip,
>   because a shooter's view time trails the host by about its *one-way* delay
>   and nothing in the design's own sweep reaches the cap.
>
> **97 gdUnit4 unit tests** now, up from 29: the analytic ray maths against
> hand-computed answers (tangents, end caps, parallel rays, an origin already
> inside a volume), the accuracy curve, spread and sway determinism, the bolt,
> the hit zones, the rewind and its cap, and the history ring buffer under
> resimulation.
>
> **Exports, as every milestone requires.** Both targets built; the Linux
> export runs solo practice on the GPU reporting `Vulkan 1.4.351 - Forward
> Mobile` — the only place the scope overlay shader is actually compiled, since
> headless never builds one — and the Windows export under Wine joined the Linux
> export host over an 80 ms / 5% link, with both peers agreeing on the lane
> mapping and the charge tick. No trigger has been pulled in an exported build,
> though: the exports show the match forms and the resources load from the
> `.pck`, and the shot path is verified by the harness instead.
>
> **M2 playtest result (v0.3.1): three of four held, and the fourth was a
> number nobody specified.**
>
> The manual half docs/DESIGN.md asks for at every milestone has now been
> played, on mouse and controller in one sitting. What held: the two inputs felt
> **close enough to call even**, so no magnetism value moved; a held scope was
> usable close and useless long, which is the three-way the sway numbers are
> meant to produce; and a rider at 500 m was **readable scoped and findable
> unscoped**, so the heraldic banner is earning its place.
>
> What did not: **the snap window felt generous — shots landed whatever the
> timing.** Measuring it showed the fault was an asymmetry rather than a width.
> Firing early ate the full 6° cone and missed by metres at range; firing late
> met a sway that ramped in over 400 ms, so a shot 50 ms late still landed
> inside a chest at 490 m and one 68 ms late was still a hit. The perfect band
> was really **188 ms wide, not the 120 ms the window claims**, and all of the
> slack sat where a player naturally lands — waiting until the scope feels
> settled. The window had one edge.
>
> Two changes, and the bigger one is not the window. `sway_ramp_ms` was a number
> this plan never specified, invented with the comment "slow enough that a shot
> a hair late is punished a little rather than completely"; that comment was the
> bug, and it is now 130 ms, which puts the band at 122 ms with a real trailing
> edge. `snap_end_ms` came in from 300 to 280, so the window closes as the scope
> finishes seating — which is what firing "as it settles" should mean. Both
> edges are now pinned by a unit test stated in metres at 490 m, so the
> asymmetry cannot come back quietly.
>
> **Half of "it feels generous" was the window being invisible.** The overlay
> ring showed only the spread cone, so it vanished when the window *opened* and
> never returned: firing on time and firing 200 ms late looked identical.
> Cone and sway now share the ring, so the ring disappearing *is* the window,
> and sway bringing it back is the window closing.
>
> **Still not claimed:** Deck-class hardware. The snap window being hittable on
> a Deck, and the 500 m read on a 1280×800 screen, are both about that machine
> and neither has been tried on one. docs/DESIGN.md schedules Deck profiling at
> M4, M6 and M11, and the retuned window makes it a sharper question than before
> — a tighter window is harder on a thumbstick. The controller layout moved in
> M2 to make that session possible: triggers are fire and scope, the shoulders
> took throttle and brake, and lean went to the left stick's Y axis, which a
> horse on rails leaves free.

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
- Deck-class profiling at each of M4, M6, M11: 1v1 and 2P splitscreen, frame time and GPU budget. **M4 did not do this** - its frames were captured at 1280x800 on a desktop GPU, which is the layout question and not the performance one. **M6 built the instrument but has not run it on the hardware**: `--profile=SECONDS` is a flag on the shipped binary, so a Deck needs no checkout and no harness, and `tools/perf_check.sh` documents the two commands. **M11 sharpened the instrument and still has not run it on the hardware**: the profiler now prints draw calls, primitives and video memory, and every configuration is measured twice - once with the models and once with `--greybox` - so the art pass's cost is a difference rather than a recollection. On an RTX 3080 that difference is 0.17 ms at one viewport and 0.22 ms at two, inside a frame that never reaches a millisecond, which is another way of saying this machine cannot answer the question. **M12 found that the art arm was also drawing a hidden greybox capsule in every chair**, so while 0.17 ms is an honest difference between two configurations the game really shipped, it overstates the models' own cost; the A/B is worth re-running now that both arms draw what they claim to. **What is owed is a measurement, on a Deck, and it is now owed three times over.** **Paid at v0.18.1** on a Steam Deck (LCD, SteamOS 3.9.5, Game Mode): every arm holds 60 fps at 1280x800, the dearest frame using 4.0 ms of GPU; see Rendering & Deck budget.
- Run the game from a Windows export, not just the editor, before closing any milestone. **M5 did**: the Linux export hosted a 2v2 on the GPU (`Vulkan 1.4.351 - Forward Mobile`) and the Windows export under Wine joined it over an 80 ms / 5% link, both agreeing on the charge tick and riding three passes with no script errors on either side.

---

## Notable Risks

| Risk | Mitigation |
|---|---|
| ~~netfox incompatible with Godot 4.7.x~~ | **Resolved in M0:** spike passed on 4.7.2, netfox adopted. `tools/netfox_spike.sh` is kept as a regression check for future engine bumps |
| netfox wired in a way that looks right and is not | **Partly realised in M1:** four such faults found, all silent, all listed under "Authority model". Mitigation is the instrument, not care: `tools/ride_check.sh` compares two real processes at fixed points, which is what turned each of them from invisible into obvious |
| Magnetism tuning makes mouse or controller strictly better | **First evidence is good.** Played on both in one sitting at M2: close enough to call even, so the magnetism values held unchanged. One session on one machine is not a balance pass, and it says nothing yet about a thumbstick on Deck hardware — but the risk is no longer unmeasured |
| Host migration complexity | **Settled (M9).** The bet paid off: `MatchState` was serializable from commit 1, so there was no archaeology. What the plan did not anticipate is that the hard part is *identity*, not state - a peer id and a tick both name things that stop existing when the host does, so chairs needed a token and the snapshot needed rebasing |
| 500m readability on a 1280×800 Deck screen | Heraldic banner spotting aid + silhouette-preserving LODs; tested explicitly at M4. At M2, readable scoped and findable unscoped at 500 m **on a desktop** — the banner is doing its job. The Deck screen is the actual risk and is still untested |
| Mobile renderer limits discovered late | **Locked in M0** and verified live (`Vulkan 1.4.351 - Forward Mobile`) in both exports, before any shader was authored. M2 authored the first one — the scope overlay — and it compiles and runs on Mobile in an exported build. It reads no screen texture, so the overlay costs no render-target copy, which is the part of a full-screen pass Mobile minds |
| Shield + wound + horse-degrade interactions create a degenerate meta | All values in `.tres` tuning resources; balance pass gated on M5 playtesting |
| Steam's ticket for app 480 cannot be verified (planned at v0.22.2) | **Retired at M23: it can** (2026-11-19, with a user key at `api.steampowered.com`). Had it not, identity would have stayed unverified until an own App ID, and the ranked pages would have said so |
| A Container Instances cold start (planned at v0.22.2) | Reportedly 45 s or more, mostly image pull. The server is created the moment a match is found, during the accept prompt; the image is kept small; M24 measures it. A warm server costs more than the whole monthly ceiling. **Measured at M24:** the image is 41 MB to pull, its game layers unpack in 0.39 s, and it is listening 0.76 s after `docker run`, so what is left is Azure's pull and scheduling - M25 measures that in the portal |
| A Container Instances cold start, on Azure (M25) | **Measured at M25: 44 s from the service's request to the server's signed ready note**, the 41 MB image pulled from ACR in East US 2. The accept prompt (M26) is 15 s, so a player waits about half a minute more after accepting |
| The free account's 30-day credit (planned at v0.22.2) | The account was opened the night before Start M25, so the credit covers the first deploys, and moved to pay-as-you-go before day 30 to keep the free grants. Budgets alert at 50/80/100% of $10 a month, and Azure Policy refuses costly SKUs |
| Azure SQL never pausing (planned at v0.22.2) | The service holds a WebSocket while anyone queues, so Container Apps stays up; the database must still pause. Nothing polls it, and leaderboards are cached |
| The queue lives in one process (planned at v0.22.2) | At most one replica. A restart drops the queue and clients queue again; matches already riding are on their own servers and finish |
| Open access to paid servers (planned at v0.22.2) | Hard caps on servers at once and on a server's lifetime, rate limits, an admin ban list, and budget alerts |
| ENet carries no encryption (planned at v0.22.2) | Join tickets are single-use, short-lived and bound to one match and one account; no secret travels in game traffic |
| Docker beside the timing-sensitive net checks (planned at v0.22.2) | Containers are load like any other; run the multi-process checks with nothing else busy, as they already need |
| A rebased "happened" tick read as "never" (found at M29) | A successor's clock starts at zero, so a plate ripped away or a death landed before the last snapshot was moved to a negative tick, and negative is "never": `migration_check` saw both seconds' plates whole after a handover once M29's shots broke them early. Since M9, hidden because v0.28's harness plates broke after its snapshots. Fixed at v0.29.0 (`MatchState.shift_event` clamps a lasting state to the epoch's start); a wound list and a graze keep their true age |
| Mouse input that is not raw (planned at v0.28.1; open at M29) | CS-matched sensitivity means one count is 0.022° times the number and nothing else. M29 reads `screen_relative` (the project has no stretch mode, so it equals `relative` and the ÷22 migration is exact). **Whether the OS accelerates captured motion on X11, Wayland and Windows was not measured at Start M29**: it needs a hand on a mouse and a ruler, and a session has neither. The developer machine runs Wayland. Until somebody measures a fixed swipe at two speeds, CS-matched is a claim about the arithmetic only |
| A view that leads a 60 Hz rollback (planned at v0.28.1; measured at M29) | The view and the shot use the aim drawn; everything other people see uses the sim's, two ticks later. The fire RPC already carries aim and the host only clamps it, so the shot is unchanged in kind. `shot_check DRAWN=1` holds the simulated aim a degree off the chest and fires along the drawn one: every shot found a rider (18 and 19 of the host's resolved shots in two runs, 17 and 18 of the client's) with nothing diverged, which a host resolving the simulated aim could not do |
| The HUD and the glass in a 1280x400 half (planned at v0.28.1) | Top and bottom keeps a rider's pixels but halves the glass circle and the HUD's height. From M29 the glass grows to 0.62 of a stacked half's height (0.42 alone); side by side stays a setting |
| Motion in first person (planned at v0.28.1) | The wheel turns the whole view through 180° in 1.2 s. It is eased; the eye never bobs; the lean's roll is a few degrees; the fall is a fade with reduced shake |
| The viewmodel on a Deck (planned at v0.28.1; measured here at M29) | Not another pass: the hands are drawn through the view's own camera, shrunk toward the eye and squashed to their own field of view ([First person](#first-person-m29)). `perf_check` on this machine, against the same arms with `--no-viewmodel`: one view 0.72 ms mean against 0.67 and 182 draw calls against 164; two views 1.03 against 0.97 and 361 against 342. The Deck number waits for `deck_check`, run when asked |
