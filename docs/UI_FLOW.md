# UI flow

The main menu and every screen behind it, planned at v0.13.7 (2026-11-13) and built across
three milestones: **M14** (the look, the framework, the main menu and every page wired to
what the game can already do), **M15** (the lobby room and the results page) and **M16**
(the Armory rework and rebinding). The milestone rows and their done-when checks are in
[DESIGN.md](DESIGN.md#milestones). Section numbers here are what code comments cite.

**M14 is built (v0.14.0).** Its question round settled the drafts it owned; each is recorded
where it was decided, marked **settled at Start M14**. M15 and M16 are not built, and their
drafts still wait for their own rounds. The labels and the joke lines went in as drafted, for
review in `resources/ui/lines.json`.

## 1. Everywhere

- **Every step is a full-screen page**, as in nOSS (`~/Projects/nOSS/docs/UI_FLOW.md` §1).
  Nothing opens as a popup over the main menu, except the Rage Quit confirm (§4.7).
- **The joust never stops.** The attract-mode joust (§3) runs behind every page, dimmed and
  blurred. The main menu shows it least dimmed.
- **Breadcrumb** at the top of each page, using the plain names joined by " › ":
  "Multiplayer › Online casual › Host".
- **Prompt bar** at the bottom of each page: what the buttons do, as glyphs for the
  last-used device (§2.4).
- **Back:** cancel (Esc, pad B) goes back one page from anywhere. Each page also keeps a Back
  button for the mouse. On the main menu, cancel opens Rage Quit (§4.7).
- **One page at a time:** only the top page is shown, and focus returns to where it was when
  the page above it closes (nOSS `MenuStack`).
- **Pad, keyboard and mouse everywhere.** Every page has wrapping focus, and nothing needs a
  mouse. Today only the pause menu can be driven by a pad.
- **Short text** (CLAUDE.md). All joke copy lives in one data file, `resources/ui/lines.json`,
  so it can be pruned without touching code. Claude drafts it and the user reviews it.
- **The reference screen is the Deck's 1280×800.** Pages scale with the window's width, the
  way the HUD's `set_ui_scale` already does (`AUTHORED_WIDTH := 1280`).
- **CLI flags are unchanged.** `--host`, `--solo`, `--join`, `--profile` and the rest still
  skip the menus. `Boot` stays the main scene and keeps printing `Quickscope Jousting v…`
  and `Renderer: …`, which the boot smoke test in `tools/run_tests.sh` greps for.
- The H / S / J / A hotkeys go. The debug report label leaves the main menu: it moves to F3,
  and is still printed to stdout.

## 2. The look

**Tone: an even mashup, everywhere.** This is a deliberate exception to DESIGN.md's tone
row, where the pageant is played straight. In the menus every element mixes the two: a
parchment scroll with a rainbow-outlined blackletter title, a herald's banner with a lens
flare across it, chainmail under neon, a hitmarker on a wax seal.

### 2.1 Generated, not downloaded

Every UI asset is generated from numbers in this repo, extending the M12/M13 decision to
the UI. Each generator commits its output and the done-when check regenerates it and
compares the bytes, as `tools/forge_check.sh` §6 already does for the logo.

| Asset | Generator | Committed as |
|---|---|---|
| **Pixel fonts**: a blackletter face for titles, a chunky "gamer" face for everything else | `tools/gen_font.gd`, from glyph tables in the repo | PNG atlas + BMFont `.fnt` (text) per face |
| **Surface textures**: parchment, wood planks, stone blocks, banner cloth, chainmail | `tools/gen_ui_art.gd`, CPU raster like `gen_logo.gd` | small tiling PNGs (≤256²) and 9-slice frames |
| **MLG overlays**: holo-foil gradient, lens flare, sparkle, hitmarker, neon edge | `tools/gen_ui_art.gd` | PNGs |
| **Glyphs**: keyboard keys, Xbox-style and PlayStation-style face buttons, bumpers, triggers, d-pad, sticks, Start/Back | `tools/gen_ui_art.gd` | PNG atlas |
| **Music**: the menu loop (§2.3) | `tools/gen_audio.py` | WAV, with loop points |
| **New SFX**: airhorn, hitmarker tick, "denied" buzz, intro slam, sparkle | `tools/gen_audio.py` | WAV |

- **The faces** (settled at Start M14): the gamer face is chunky, about 7×9 with 2 px vertical
  strokes and real lowercase; the blackletter is a pixel textura, 10 rows to the cap line, set in
  **title case** on page titles ("Ride Alone"), because blackletter capitals in a row are a puzzle.
  The tables are `tools/fonts/gamer.txt` and `tools/fonts/blackletter.txt`; anything the
  blackletter lacks falls back to the gamer face.
- **Font coverage** must include the punctuation the game already prints: `· — – › ° × …`.
  Characters outside the tables, such as M15's typed chat, fall back to Godot's default
  font.
- **Pixel fonts draw at integer scales only**, so they stay crisp. Menu text size (§4.6)
  steps through those integer scales.
- **Plain font** (§4.6) swaps the gamer face for Godot's default font, for legibility. The
  blackletter stays on titles only.
- Glyphs are generic button shapes and letters, with no platform logos.

### 2.2 Palette and theme

- **Base:** the house palette that is repeated by hand across the four `.tscn` files today:
  - panel `Color(0.07, 0.07, 0.09)`
  - brass border `Color(0.55, 0.47, 0.3)`
  - parchment title `Color(0.95, 0.89, 0.72)`
  - note `Color(0.78, 0.76, 0.7)`
  - lane colours A `Color(0.78, 0.22, 0.24)` and B `Color(0.20, 0.38, 0.76)`
- **MLG accents:** neon green, hitmarker white, and the holo-foil rainbow.
- **One theme, built in code** by a ported `UiKit` from the palette and the generated
  textures, replacing every inline `StyleBoxFlat_panel`.
- Effects (flares, sparkle, shake) follow Reduced flashing (§4.6).

### 2.3 Sound

- **Music:** a generated mashup loop on a new **Music** bus. A fanfare and lute-ish section
  drops into a wobble-bass section on a cue: when the attract-mode joust gets a kill, and
  when you hit Ready (M15).
- **The attract joust** (§3): hooves, rifle cracks and hitmarkers play ducked under the
  music. Herald banners show but their horn does not play.
- **Menu sounds:**
  - `ui_move` on focus, as today.
  - A **hitmarker tick and flash** on select.
  - An **airhorn** on big confirms: Ride, Host, Join, Ready.
  - A **denied buzz** on a locked tile.
- Only a human can judge the mix. The check reads back the cue log, and the user listens.

### 2.4 Pages: the shared parts

These are ported from nOSS `game/ui/page/`, the way `qsj_native` ported Discord, and
restyled:

- `MenuStack`: push and pop
- `MenuPage`: the full-screen page with a breadcrumb, a title, a scrolling body, an action
  bar and a prompt bar
- `TabRow` and `TabbedPage`: tabs, with "Reset to defaults" on each settings tab
- `ConfirmPage`: the safe answer is focused first
- `PromptBar` and `Glyphs`: device-aware button prompts
- `UiKit` rows: spinner, check, slider, text field

Accessible descriptions come along with the port.

## 3. Launch, and the attract mode

1. **Intro sting, about 3 s:** the emblem slams in, the airhorn sounds, sparkles, and the
   wordmark appears in pixel blackletter with a rainbow outline. Any input skips it. It
   does not play when returning from a match, and Settings can turn it off (§4.6).
2. **Main menu,** with the attract joust already riding behind it.

**The attract mode:**
- **What it is:** two bots ride real passes in the real generated arena and shoot each
  other, in a closed, offline session (§5).
- **Camera:** a slow cinematic camera that follows the riders and cuts to the killcam on a
  kill. Herald banners show without the horn.
- **It never writes stats,** and Discord never describes it as a match.
- **Deck fallback:** Settings › Display › "Menu background: live joust / still" (§4.6).
- **A real closed session on netfox** (settled at Start M14), not a recorded reel or a
  puppet loop of its own: the same `MatchSim` the arena runs, nobody seated
  (`local_players = 0`), bots in both chairs, on a loopback session that takes no peers (§5).
  `AttractJoust.shutdown()` closes it before any real session starts, which is the same stop and
  start Leave → Host always did; `tools/menu_check.sh` rides out of a running attract nine times
  in one process.
- **Risk, as built:** `Discord._describe` reads Boot first, and the attract's `MatchSim` sits
  under Boot rather than at the top of the scene, so it never reads as a match. No stats are kept
  (there is no `StatsTracker` in it), and the heralds' horn does not play.

## 4. Pages

All labels are **flavour name + plain subtitle**. The main-menu labels below were chosen
in the planning round. Every other label is a **draft** for the user to review.

### 4.1 Main menu

The emblem and wordmark sit top-left, with the **splash text** under them: a tilted yellow
line that changes each visit, drawn from about 40 in `lines.json` ("Now with 360°
chivalry", "No scope, no hope"). The buttons are a column on the left, with the joust
behind them on the right. A profile badge sits in a corner ("Sir xX_Name_Xx"; titles and
honorifics arrive in M16), and a small version string in another.

| Button | Subtitle | Opens |
|---|---|---|
| **RIDE ALONE** | Single player | §4.2 |
| **THE LISTS** | Multiplayer | §4.3 |
| **TRAINING YARD** | Practice | §4.4 |
| **THE ARMORY** | Camos and record | §4.5 |
| **THE TINKERER** | Settings | §4.6 |
| **RAGE QUIT** | Exit to desktop | §4.7 |

- **Focus** starts on the button last used this session, else RIDE ALONE. Down walks the
  column and wraps.
- **Easter eggs** (settled at Start M14): four, kept out of this document on purpose. They
  live in the code and in `lines.json`.

### 4.2 Ride Alone (Single player)

| Tile | Subtitle | State |
|---|---|---|
| **DUEL** (draft) | 1v1 a bot | **Live**: opens the tier pick |
| **THE LONG RIDE** (draft) | Story mode | Locked: roguelike, endless, upgrades at checkpoints (TODO.md) |
| **THE TOURNEY** (draft) | Tourney mode | Locked |

- **Locked tiles** stay focusable so they can be read, and are dimmed. Pressing one plays
  the denied buzz and shows a joke line from `lines.json`.
- **Duel** offers a tier pick only:
  - SQUIRE: "shoots back, loosely" (today's lobby label)
  - KNIGHT
  - CHAMPION: "takes the head"
- **Duel rules** are always the standard set: 1v1, first to 3, fixed ammo (3 rounds a
  pass), no range dummies, no free ammo.
- **Duel session:** closed (§5). Its stats go to the **practice** bucket, as anything with a
  bot in a chair does today.
- **Leaving any match** (settled at Start M14) lands back on the page it was launched from,
  with the stack rebuilt and the last pick focused (`MenuMemory`), so "one more" is one press.
- **After the match:** today's "R — RIDE AGAIN" until M15. From M15 it is the results page
  (§4.8), then Ride again / Change tier / Main menu.

### 4.3 The Lists (Multiplayer)

| Tile | Subtitle | State |
|---|---|---|
| **SAME COUCH** (draft) | Local · two players, one screen | Live |
| **OPEN FIELD** (draft) | Online casual · host or join | Live |
| **RANKED JOUST** (draft) | Online comp | Locked: needs matchmaking, Steam (M10) and server-validated stats (`ServerProgressionStore`) |

**Same Couch:**
- **M14:** a *Squire up* page claims devices: whoever is driving the menus holds slot 0 (the
  old lobby always seated the keyboard, which left a pad-only player beside an empty keyboard
  chair), a pad press joins, P frees the keyboard. Then a rules page: 1v1 couch duel, or 2v2
  with the pair on one horse, first-to-N, ammo, and a bot tier for empty chairs. Then the
  arena, as a closed session (§5).
- **M15:** this becomes a *local* lobby room (§4.9) with the same claims, seats and ready,
  and still closed.

**Open Field:** two tiles.
- **HOST A JOUST:** the rules (everything today's lobby offers), the port (default 47910;
  `--port` still wins) and an *On this machine* roster, so a local pair can still go online
  (M6).
  - **The host's own address:** the page shows this machine's LAN address(es). There is
    no external IP lookup, since that would contact an outside service.
  - **M14** goes straight to the arena, forming up there as today. **M15** goes to the
    lobby room.
- **JOIN A JOUST:**
  - an address field, a port field, **recent** addresses (newest first) and **favourites**
    (named, starred)
  - the same *On this machine* roster
  - **M15** adds **LAN discovery** (§4.9)
  - **Connecting:** a "Connecting…" page. A failed join returns to Join with the reason.
    Until M14 a join that failed inside the arena stranded the player there.
  - **Typing on a pad** (settled at Start M14): a full on-screen keyboard (`KeyboardPage`), one
    generated page of keys walked by the d-pad, opened by A on any text field - the address,
    the port, a favourite's name, a profile's name. X deletes, Y shifts, Done or Start hands the
    text back. A real keyboard types into it too.

### 4.4 Training Yard (Practice)

Presets (draft, the list settled at Start M14), each one press to ride:

| Preset | Subtitle | Rules |
|---|---|---|
| **THE PELL** | Standing targets, free ammo | dummy in the chair, range dummies on, free ammo |
| **MOVING TARGETS** | A rider that never shoots | `mobile` bot, free ammo |
| **SPARRING** | A bot that shoots back | tier pick (squire / knight / champion), free ammo, first to 99 - drill under fire (settled at Start M14: as drafted it was the Duel again) |
| **CUSTOM** | Every rule | today's full rule set on a page; the last custom set is remembered |

- Every preset is a closed session (§5), and the stats go to the practice bucket, as today.
- `--solo` still starts practice from the command line.

### 4.5 The Armory

- **M14:** today's Armory, moved onto a page and restyled. It keeps the camo pick per slot
  with previews, the profile pick and name, and the Record tab, and it can now be driven
  by a pad.
- **M16:**
  - **Rider showcase:** one big 3D preview of the rider on the horse with the rifle, on a
    stand that turns, through `MountArt`, `KitArt` and `MountView.paint`. It replaces the
    two small spinning previews.
  - **Unlocks on:** `UnlockRules.all_unlocked` goes false. A locked camo shows its
    condition and progress ("Woodland · 12/25 headshots"). What happens to a camo that is
    equipped but locked is settled at Start M16.
  - **Knighthood:**
    - Each profile chooses an honorific: Sir, Dame, Ser or none.
    - The gamertag is shown as "Sir xX_Name_Xx", with a joke title earned from the record
      ("Prestige Squire", "Noscope Paladin"; the table is in `lines.json`).
    - It appears in the Armory, the lobby room, the results page and the main-menu badge.
  - **Profiles:**
    - create, rename and delete beyond today's fixed two (`ProgressionStore.SLOTS`)
    - splitscreen P2 picks one
    - `progression.json` gets a new version with a migration

### 4.6 The Tinkerer (Settings)

One page, shared by the main menu and the pause menu (§4.10). It replaces the pause menu's
four-slider panel. Changes apply and save at once. CLI flags (`--volume`, `--mute`,
`--render-scale`) still win for the run and are not saved.

| Tab | Rows |
|---|---|
| **Controls** | Mouse aim, stick aim (today's), invert Y, scope: hold / toggle. **M16:** *Bindings*, a sub-page that remaps every action for keyboard+mouse and for pad, with reset |
| **Audio** | Master, Music, Effects (`Sfx`), Herald, Ambience, Menu sounds |
| **Display** | Window mode, render scale (today it is the `--render-scale` flag only), vsync, FPS cap, quality preset, hip field of view (today's), menu background: live joust / still |
| **Gameplay & accessibility** | Menu text size, plain font, colour-blind lane colours, reduced flashing and shake (tames the MLG effects and the intro), intro sting on/off |

- **Storage:**
  - `GameSettings` grows. `user://settings.json` moves to version 2, with a migration from 1.
  - `LocalSettingsStore` keeps its atomic writes.
  - Bindings live in the same file (M16).
- **Still shared:** both splitscreen players share one set of settings. There is no
  per-player split yet (DESIGN.md).
- **Colour-blind lane colours** must still clear `ground_check`'s 0.60 saturation floor.
- **Fixed by design:** `fov_scoped` stays locked, because the zoom is the mechanic.
  Discord still has no in-game switch, by choice.

### 4.7 Rage Quit

A confirm page titled "RAGE QUIT?". It offers **Stay and fight** (focused first) and
**Flee the realm**. Cancel on the main menu opens it, so a stray Back press never quits the
game.

### 4.8 Results (M15)

The final score and each rider's kills, headshots, no-scopes and horse hits, plus joke
callouts ("Most no-scopes", "Horse's least favourite"). Online and Same Couch then return to
the lobby room. Duel and Practice offer Ride again / Change setup / Main menu. It replaces
the HUD's "THE MATCH IS YOURS … R — RIDE AGAIN" banner.

### 4.9 The lobby room (M15)

Online (Open Field) and local (Same Couch). Duel and Practice skip it.

- **The baseline:**
  - a roster of gamertags
  - seats: lane A / B × shooter / second in 2v2, which moves seat claiming out of the arena
  - ready toggles
  - the host starts the match once everyone is ready, with a short countdown
- **The host edits rules live.** Every player sees the change, and any change un-readies
  everyone.
- **Chat:**
  - **Quick-chat** canned lines in the mashup voice, pad-friendly ("Huzzah!", "GG", "1v1 me
    at the lists"), from `lines.json`.
  - **Free text chat:** keyboard-first. On a Deck it uses Steam's on-screen keyboard.
- **Host powers:** kick a player, and put a bot of any tier in any empty chair, one chair at
  a time (today one tier fills every empty chair).
- **Addresses:** the host's LAN address(es) are shown, as on the Host page.
- **LAN discovery:** hosts announce themselves on the local network, and Join lists them.
- **Late joiners** spectate the match in progress in the arena, then join the room with
  everyone when it ends.
- **The host leaving the room** (before a match) closes it, with "The host fled". Migration
  stays an in-match feature. This is a **draft**, settled at Start M15.
- **Architecture risk, M15's main one:** today the arena starts the session
  (`NetClock.start_pending()` after its riders exist). A room needs the session to start in
  the menu and live across `change_scene` into the arena and back. The `tests/net/*`
  harnesses drive the arena directly and must keep passing unchanged. They are the
  regression net, measured A/B against the commit before M15 rather than judged from one run.

### 4.10 Pause menu

"REINED IN" stays. It is restyled into the theme and keeps its behaviour (freeze offline,
overlay online). Its buttons are **RIDE ON**, **THE TINKERER** (the shared Settings, §4.6),
**LEAVE THE LISTS** and **RAGE QUIT** (draft).

## 5. Closed sessions

Duel, Practice, Same Couch and the attract mode **do not listen on the network**. There is
no UDP port on the LAN, no Windows firewall prompt, and nobody drops into your practice.
`ENetTransport.bind_address` (today `"*"`) binds to loopback and refuses peers. Only Open
Field hosts are joinable. `--host` keeps listening, and `--solo` becomes closed. Pausing is
unchanged: it keys off `NetClock.is_solo()`, which is about peers rather than the port.

## 6. Discord

Built at M14. Each screen gets its own status, for example "In the main menu", "Picking a duel", "In the
Armory", "Tinkering" and "In the lobby (3/4)". The match lines are unchanged. Per
DESIGN.md's Discord row, a status never shows an address or a peer's name.
`Discord._describe` asks Boot for `menu_line()`, the line of the
`MenuStack`'s top page (`MenuPage.discord`, from `lines.json`). The attract mode is not a match (§3).

## 7. What changes for the checks

As built at M14:

| Depends on the old menu | What happened |
|---|---|
| `tools/run_tests.sh` boot smoke test | Unchanged: `Boot` still prints the report, and builds the menus headless without an attract joust |
| `tools/perf_check.sh` (`--profile`) | Unchanged, plus a `menu` arm: `--profile-menu=SEC` measures the main menu with the attract joust riding. The Deck numbers are the user's to run |
| `tools/screenshot.gd` `LOBBY=1` / `ARMORY=1`, pause shots | Kept, against the new pages: the lobby is the main menu, the Armory a page on it. `tools/menu_shots.sh` shoots every page at 1280×800 (29 pictures, `STOP=` for one) |
| `tests/client/armory_test.gd`, `pause_menu_test.gd` | Rewritten against `ArmoryPage` and the page-kit pause menu, with the same claims |
| `tests/client/discord_test.gd` | Unchanged; every page's status is pinned in `tests/client/menu_kit_test.gd` instead |
| `tests/client/input_edge_test.gd` | Every new action is read in `scripts/`; `ui_accept`, restated to add the pad's A, is the engine's to read |
| `tests/net/*_check` | Untouched. They are M15's regression net |
| **New:** `tools/menu_check.sh` | M14's done-when: the assets regenerate byte for byte, a pad-only walk lands every ride as promised, and every setting survives a restart and reaches where it acts |
