# UI flow

The main menu and every screen behind it, planned at v0.13.7 (2026-11-13) and built across
three milestones: **M14** (the look, the framework, the main menu and every page wired to
what the game can already do), **M15** (the lobby room and the results page) and **M16**
(the Armory rework and rebinding). The milestone rows and their done-when checks are in
[DESIGN.md](DESIGN.md#milestones). Section numbers here are what code comments cite.

**All three are built: M14 (v0.14.0), M15 (v0.15.0) and M16 (v0.16.0).** Each question round
settled the drafts it owned; each answer is recorded where it was decided, marked **settled at Start
M14**, **Start M15** or **Start M16**. The labels and the joke lines went in as drafted, for review
in `resources/ui/lines.json` - M16's knights' titles among them.

**Planned at v0.18.5 (2026-11-15): M19 (the field) and M20 (the tourney).** M19 gives every bot a
name, a device, a tier from six and a riding style - **built at v0.19.0**, with the answers given at
Start M19 marked **settled at Start M19**. M20 opens the Tourney (§4.11) and brings the crowd.
They touch §4.2, §4.4, §4.5, §4.8-§4.10 and §6-§7, marked where they do. The decisions are in
[DESIGN.md](DESIGN.md#the-field-and-the-tourney-m19-m20).

**Planned at v0.22.2 (2026-11-18): online play, M23-M28.** Open Field gains Steam at M23 (§4.3).
CASUAL JOUST and RANKED JOUST open at M26 (built at v0.26.0), and the GRAND TOURNEY arrives at
M27, all on the pages of a new §4.13. 2v2 followed at M28 (v0.28.0). They touch §4.3, §4.8, §6 and §7 too, marked where they do.
The decisions are in [DESIGN.md](DESIGN.md#online-play-m23-m28).

## 1. Everywhere

- **Every step is a full-screen page**, as in nOSS (`~/Projects/nOSS/docs/UI_FLOW.md` §1).
  Nothing opens as a popup over the main menu, except the Rage Quit confirm (§4.7).
- **The joust never stops.** The attract-mode joust (§3) runs behind every page, dimmed and
  blurred. The main menu shows it least dimmed.
- **Breadcrumb** at the top of each page, using the plain names joined by " › ":
  "Multiplayer › Private › Host".
- **Prompt bar** at the bottom of each page: what the buttons do, as glyphs for the
  last-used device (§2.4).
- **Back:** cancel (Esc, pad B) goes back one page from anywhere. Each page also keeps a Back
  button for the mouse. On the main menu, cancel opens Rage Quit (§4.7).
- **One page at a time:** only the top page is shown, and focus returns to where it was when
  the page above it closes (nOSS `MenuStack`).
- **Pad, keyboard and mouse everywhere.** Every page has wrapping focus, and nothing needs a
  mouse. Today only the pause menu can be driven by a pad.
- **The mouse moves the focus** (v0.16.1): pointing at a control focuses it, with the move tick
  and the hitmarker a d-pad step gives, in every menu - the main menu, every page, the lobby room,
  the results and the pause menu. There is only ever one highlight, the neon focus. Only a real
  move does it (not a page rebuilt under a resting cursor), and not with a button held, the mouse
  captured, a field being typed in, or The Reins waiting for a key.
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

0. **No engine splash** (v0.16.1): `boot_splash/show_image` is off, so the window is the
   house near-black until the first frame.
1. **Intro sting, about 3 s:** the emblem slams in, the airhorn sounds, sparkles, and the
   wordmark appears in pixel blackletter with a rainbow outline. Any input skips it. It
   does not play when returning from a match, and Settings can turn it off (§4.6). **On the way
   out the emblem and the wordmark go first** (v0.16.1), and only then does the backdrop lift, so
   the logo never hangs over the main menu.
2. **Main menu,** with the attract joust already riding behind it.

**The attract mode:**
- **What it is:** two bots ride real passes in the real generated arena and shoot each
  other, in a closed, offline session (§5).
- **Camera:** a slow cinematic camera that follows the riders and cuts to the killcam on a
  kill. Herald banners show without the horn.
- **Two named knights ride it** (M19, settled at Start M19), drawn from Knight to Champion when the
  menus come up. A caption names them for four seconds as each match starts ("Ser N0sc0pe vs Dame
  Lagspike"), and their banners carry their devices.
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
- **A new world every match** (planned at v0.16.3, M17-M18): each attract rematch rolls a new
  landscape, terrain, weather and time, so idling in the menus shows them all off. The world is
  rebuilt live behind a fade. The menu cameras must never see an edge (DESIGN.md, M17 row).
  **Built at M17 (v0.17.0):** the landscape and terrain are new every rematch (the weather and time
  roll too and are drawn from M18); the menu still rolls its own world each time the menus come
  up. tools/world_check.sh holds all four attract set-ups and the still to no edge in every world.
  **Drawn from M18 (v0.18.0):** the weather and the hour roll with every rematch, the joust's
  thunder and beds play under the menus (ducked with the rest), and the still has its rain too.

## 4. Pages

All labels are **flavour name + plain subtitle**. The main-menu labels below were chosen
in the planning round. Every other label is a **draft** for the user to review.

### 4.1 Main menu

The emblem and wordmark sit top-left, with the **splash text** under them: a tilted yellow
line that changes each visit, drawn from about 40 in `lines.json` ("Now with 360°
chivalry", "No scope, no hope"). The buttons are a column on the left, with the joust
behind them on the right. A profile badge sits in a corner - seat 1's knight, "Sir xX_Name_Xx" over
their title (M16) - and a small version string in another.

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
| **THE LONG ROAD** | Ride till you die'd | Locked until M21 (planned at v0.20.1): §4.12. Was THE LONG RIDE, "Story mode" |
| **THE TOURNEY** (draft) | Tourney mode | **Live** (built at v0.20.0): §4.11 |
| **STORY** (draft) | Story mode | Locked (from M21): TODO.md's goal-driven story, with a fixed path on an FTL-style map. Not designed yet |

- **Locked tiles** stay focusable so they can be read, and are dimmed. Pressing one plays
  the denied buzz and shows a joke line from `lines.json`.
- **Duel** offers a tier pick only:
  - SQUIRE: "shoots back, loosely" (today's lobby label)
  - KNIGHT
  - CHAMPION: "takes the head"
- **From M19** (built at v0.19.0) **the tier pick is a bot pick** (`BotPickPage`):
  - a style row: **Random**, Rusher, Marksman, Ambusher, Weaver
  - six tiers: PAGE, SQUIRE, HEDGE KNIGHT, KNIGHT, BANNERET, CHAMPION
  - **CHOOSE KNIGHT**, which opens the knight browser (§4.5's THE ROLL rows) to pick one by name -
    only knights already met (settled at Start M19: "hidden until met"); with none, it says so

  The rider across is always a named knight. The last tier and style are remembered.
  **A tier shows a reveal card** (settled at Start M19: "a reveal, no redraw"): the knight on the
  showcase under its banner, its name, "Banneret · Rusher", what the two mean, the record against it
  and its blazon, with RIDE and Back. The draw favours knights not yet met. Backing out and asking
  for the same tier and style shows the same knight until one has been ridden against. CHOOSE KNIGHT
  rides straight away. Neither page is in the route a match keeps (`MenuMemory`), so leaving a
  match lands on the bot pick, its tier focused.
- **Duel rules** are always the standard set: 1v1, first to 3, fixed ammo (5 rounds a
  pass from v0.20.2; it was 3), no range dummies, no free ammo. From M17-M18 the world, weather and time always roll
  at random. **From M20 a Duel has no crowd**: no stands and no crowd sound, as a private bout.
- **Duel session:** closed (§5). Its stats go to the **practice** bucket, as anything with a
  bot in a chair does today.
- **Leaving any match** (settled at Start M14) lands back on the page it was launched from,
  with the stack rebuilt and the last pick focused (`MenuMemory`), so "one more" is one press.
- **After the match:** the results page (§4.8, built at M15), then Ride again / Change setup /
  Main menu. Change setup lands on the page the ride was picked from (the tier pick, here).

### 4.3 The Lists (Multiplayer)

| Tile | Subtitle | State |
|---|---|---|
| **CASUAL JOUST** | Online · first come, first served | **Live from v0.26.0** (M26): §4.13. Locked from v0.16.1 until then |
| **RANKED JOUST** | Online · rated, Page to Champion | **Live from v0.26.0** (M26): §4.13. Locked from v0.16.1 until then |
| **GRAND TOURNEY** | Online tourney · 8 entrants | **Live from v0.27.0** (M27): §4.13 |
| **OPEN FIELD** (draft) | Online · host or join | Live. Its breadcrumb is **Private** from v0.16.1 ("Multiplayer › Private › Host"), since "Online casual" is Casual Joust's now. **Over Steam from M23** (planned at v0.22.2), below |
| **SAME COUCH** (draft) | Local · two players, one screen | Live |

- **The order** (settled at v0.16.1): matchmaking first, as shooters lead with it, though both
  are locked. **The page opens on OPEN FIELD**, the first tile that goes somewhere; coming back
  from a match still focuses the last pick (`MenuMemory`).
  - **From M26** (built) the page opens on CASUAL JOUST, which goes somewhere now, and opening
    the page pings the service so a replica is up by the time a queue page signs in. The GRAND
    TOURNEY sits third, after the two jousts (M27).
- **Open Field over Steam (M23, planned at v0.22.2, built at v0.23.0):**
  - **Host:** an **Over: STEAM / LAN & IP** row (settled at Start M23: a room rides one carrier,
    since a session takes one). Steam is the default and is remembered; the port and the
    addresses hide while Steam is picked. Without Steam the row offers LAN & IP only, with
    "Steam is not running." under it.
  - **The room** (§4.9) of a Steam room shows, to everybody in it, an **On Steam** heading with the
    **lobby code** ("Lobby code  K7QM-2XA9", "Opening the lobby…" for the moment Steam takes),
    **INVITE A FRIEND** and, where Steam's overlay is drawing, **STEAM OVERLAY** (settled at Start
    M23: both). The LAN addresses go.
  - **The code** is the Steam lobby's id in eight characters, two fours, with a check character
    that catches a typo ("That code has a typo."). Anyone with it may come in (settled at Start
    M23); friends also by Steam's Join Game.
  - **INVITE A FRIEND** opens **Invite a Friend**: online Steam friends, those in app 480 first
    ("· playing"), one press each to send an invite ("Invited %s."), or "No friends online."
  - **Join:** **Lobby code** and **JOIN BY CODE** above the LAN list. A Steam room heard on the
    LAN is listed as before, says its code, and is joined through Steam.
  - **Without Steam**, the code field and its button are greyed with "Steam is not running."
    and everything else works.
  - **An invite** (settled at Start M23: asked first):
    - **In the menus:** a page, "An Invite": "%s invites you." with **NOT NOW** and **JOIN**.
    - **During a match:** a toast at the top, "%s invites you · Pause to answer", and **JOIN %s**
      at the top of the pause menu. JOIN asks "Leave to Join?" ("Leave this match to join %s?",
      **STAY** / **JOIN**). Over the room or the results, where the pause menu cannot open, the
      question comes at once.
    - **Leaving** goes by the match's own way out: WITHDRAW for a tourney, SAVE & QUIT for the Long
      Road, Leave otherwise, and the join starts as soon as the menus are back.
    - **Accepted in Steam's own UI** (or Join Game): from the menus, straight to Connecting; during
      a match, the pause menu opens with the question.
  - **Connecting** names a Steam room by its code: "Riding to the room K7QM-2XA9…".
  - **Names:** online (Open Field), seat 1 is the Steam name with the profile's honorific and
    title, "Ser ShadowXCC · The Unhorsed". A second player at the machine keeps their profile's
    name. Duel, the couch, the tourney and the Long Road keep the profiles' names.
  - **Kick** bars by Steam account in a Steam room, so restarting the game no longer gets round it.
  - **On a Deck** (settled at Start M23), A on a text field asks Steam for its keyboard; when Steam
    will not show one, the game's own opens, as everywhere else.

**Same Couch:**
- **M14:** a *Squire up* page claims devices: whoever is driving the menus holds slot 0 (the
  old lobby always seated the keyboard, which left a pad-only player beside an empty keyboard
  chair), a pad press joins, P frees the keyboard. Then a rules page: 1v1 couch duel, or 2v2
  with the pair on one horse, first-to-N, ammo, and a bot tier for empty chairs. Then the
  arena, as a closed session (§5).
- **M15 (built):** *Squire up* is unchanged, and its button now goes straight to a *local*
  lobby room (§4.9): the chairs, the rules, the bots and readiness, over the arena, still
  closed. The separate rules page went - the rules are the room's. The last couch rules are
  remembered.
- **M16 (built):** each claimed seat has a profile picker under it - here and in the *On this
  machine* roster on Host and Join (settled at Start M16) - remembered per seat in the save. Two
  seats never share a profile: picking the other seat's swaps them. A second seat on a machine with
  one profile gets one made when somebody sits in it.

**Open Field:** two tiles.
- **HOST A JOUST:** the rules (everything today's lobby offers), the port (default 47910;
  `--port` still wins) and an *On this machine* roster, so a local pair can still go online
  (M6).
  - **The host's own address:** the page shows this machine's LAN address(es). There is
    no external IP lookup, since that would contact an outside service.
  - **M15 (built):** goes to the lobby room. The rules moved into the room, where the host
    edits them live (settled at Start M15); the room opens on the last rules the host rode.
    What is left on this page is how to be found: the port, **Show on the LAN** (a toggle,
    default on - settled at Start M15), who is at this machine, and its addresses.
- **JOIN A JOUST:**
  - an address field, a port field, **recent** addresses (newest first) and **favourites**
    (named, starred)
  - the same *On this machine* roster
  - **M15 (built):** **On the LAN** at the top: every room heard lately, by host name, how
    full it is and its rules ("riding" while a match is on), one press to join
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
- **From M19** (built at v0.19.0): Sparring's tier pick is the Duel's bot pick (§4.2: six tiers,
  a style row and CHOOSE KNIGHT), and Custom's "Empty chairs" row has the six tiers, with a
  "Knights ride" row (Random or a style) under it; the host draws a knight for each empty chair. THE PELL and MOVING
  TARGETS keep the dummy and the mobile bot, which are targets, not knights. **From M20 the Yard has
  no crowd**: no stands and no crowd sound.
- `--solo` still starts practice from the command line.
- **Conditions** (planned at v0.16.3, M17-M18): the presets ride in **Clear at Noon**, with
  the landscape and terrain still random. Custom has the four rows - Landscape, Terrain,
  Weather, Time - and starts at Random / Random / Clear / Noon, so night shots can be practised
  on purpose. **Built at M17 (v0.17.0):** Custom shows **Landscape and Terrain** (decided at Start
  M17); Weather and Time get their rows at M18, when they change something. The presets and
  Custom already carry Clear / Noon in their rules, and a Custom page saved before M17 is read as
  Clear / Noon too. **Built at M18 (v0.18.0):** Custom shows all four rows.

### 4.5 The Armory

- **M14:** today's Armory, moved onto a page and restyled. It keeps the camo pick per slot
  with previews, the profile pick and name, and the Record tab, and it can now be driven
  by a pad.
- **M16 (built at v0.16.0)** - three tabs, **Paint**, **Knight** and **Record**, with a **Profile**
  picker at the top of each:
  - **Rider showcase:** one big 3D preview of the rider on the horse with the rifle and the plate,
    on a stand that turns, through `MountArt`, `RiderArt`, `KitArt` and `CamoPaint`
    (`ArmoryShowcase`). It replaces the two small spinning previews. The rifle and plate sit where
    `seat.tscn` puts them, read off the packed scene rather than copied. **The camera follows the
    picker** (settled at Start M16): focusing Rifle eases in on the rifle in the rider's hands, and
    the stand sways instead of turning; anything else eases back out. The camera fits each subject
    to the pane's shape, so neither frame clips at any window size.
  - **Unlocks on:** `UnlockRules.all_unlocked` is false. Settled at Start M16:
    - **Each camo names its column**, `unlock_bucket`: people or practice. **All six shipped camos
      count against people, at their M8 thresholds** (Woodland 25 headshots, Ash 50 rounds won,
      Oxide 100 horse hits, Walnut 50 kills, Tundra 10 no-scopes, Brass 25 matches won). The
      practice column - the whole of it, Training Yard drills included - is for camos added later.
    - **Locked camos stay in the picker** with their progress, "Woodland · 12/25 headshots".
      Stepping onto one tries it on the showcase, buzzes and says "Not earned yet: 12/25
      headshots vs people."; what is worn does not change.
    - **Equipped but locked is grandfathered:** a camo worn when unlocks came in stays on until it
      is taken off, then it is locked like the rest until earned. Nobody loses paint in the update.
    - **Earning one is announced** on the results page (§4.8) with the airhorn and a sparkle, and
      marked "new" in its picker until it is looked at.
  - **Knighthood** (the Knight tab):
    - **An honorific:** Sir, Dame, Ser or none - **none until chosen** (settled at Start M16).
    - **A title, picked from the earned ones** (settled at Start M16), never put on automatically.
      Each title names its column like a camo: most count against people, a few joke ones in
      practice. **Everybody owns "Prestige Squire"** from the start. The criteria are in
      `TitleBook`; the words are in `lines.json` (`knight_titles`).
    - Shown as "Sir xX_Name_Xx, Noscope Paladin" in the Armory, the lobby room, the results page
      and the main-menu badge.
  - **Profiles** (the Knight tab's rows): up to **eight** (settled at Start M16). NEW KNIGHT makes
    one and opens its name; STRIKE OUT deletes one after a confirm with "Keep it" focused, and
    never the last; RIDE AS THIS makes it seat 1's. A second player picks theirs on Squire Up
    (§4.3). They are rows rather than an action bar because four buttons there squeezed the
    showcase until the horse did not fit (seen in a shot).
  - **`progression.json` is version 2**, migrated from 1 on the first boot: profiles get ids,
    which are never reused, the seats are remembered, and the version 1 file is kept beside it as
    `progression.json.v1`.
- **M19 (built at v0.19.0): a fourth tab, THE ROLL.**
  - It lists all 128 knights, weakest tier first, under a heading per tier, with "N of 128 knights
    met" at the top. The focused one stands on the showcase with its camo, under its banner and
    device, and a line gives its record and blazon.
  - **Hidden until met** (settled at Start M19): a knight this profile has never ridden with or
    against is a grey shield, "???" and "Not yet met", and stands on the showcase as a shadow.
  - The record against each knight: met, beaten, knocked out by (a match lost to it), rode with.
    Counted when a match ends, in every mode.
  - The same rows serve CHOOSE KNIGHT (§4.2), the room's knight pick (§4.9) and, at M20, the 2v2
    partner pick (§4.11).
- **M20 (built at v0.20.0): a fifth tab, THE SHELF** (decided at Start M20).
  - The showcase swaps the turning rider for a wooden shelf: four rows by grade, Village Fair at
    the bottom, and a cup for each size along each row - wood, pewter, silver, gold, and a cup, two
    handles, a lid, a tall crowned cup. A cup not yet won is a dark outline.
  - The rows list each size and grade: "of 16 — Won 2 · best runner-up", with "5 of 16 cups · 6
    tourneys entered" at the top. Focusing a row turns its cup to face.
  - `progression.json` is version 3, with the version 2 file kept as `.v2`.
- **M20: the trophy shelf and the tourney record**, on the Record tab.
  - The shelf holds a cup for each size and grade of tourney won. The showcase follows the focus
    onto it.
  - The record is tourneys entered and won, and the best placing, by size and grade.

### 4.6 The Tinkerer (Settings)

One page, shared by the main menu and the pause menu (§4.10). It replaces the pause menu's
four-slider panel. Changes apply and save at once. CLI flags (`--volume`, `--mute`,
`--render-scale`) still win for the run and are not saved.

| Tab | Rows |
|---|---|
| **Controls** | Mouse aim, stick aim (today's), invert Y, scope: hold / toggle. **M16:** *Bindings*, a sub-page (**The Reins**) that remaps the riding and match actions for keyboard+mouse and for pad, with reset. **M29 (built, v0.29.0):** mouse aim on Counter-Strike's scale (0.05-10 in steps of 0.01, a CS player's own number; 0.55 on a new install, decided at Start M29), Mouse DPI (400 to 6400, only for the "94 cm a full turn at 800 DPI" line under it), scoped sensitivity (0.2-2.0×), and *CROSSHAIR*, a sub-page (below) |
| **Audio** | Master, Music, Effects (`Sfx`), Herald, Ambience, Menu sounds |
| **Display** | Window mode, render scale (today it is the `--render-scale` flag only), vsync, FPS cap, quality preset, hip field of view (today's), menu background: live joust / still. **M18 (built, v0.18.0):** weather effects: full / reduced / off (particles, scope drops, sway; choosing Low sets reduced, and it can be turned back up), torch shadows on / off (choosing Low turns it off). **M29 (built, v0.29.0):** viewmodel bob on / off, viewmodel field of view (50-90°, default 68, settled at Start M29), couch split: top and bottom (default) / side by side |
| **Gameplay & accessibility** | Menu text size, plain font, colour-blind lane colours, reduced flashing and shake (tames the MLG effects and the intro; **from M18 the lightning too**, as a soft glow rather than a flash), intro sting on/off |

- **Storage:**
  - `GameSettings` grows. `user://settings.json` moves to version 2, with a migration from 1.
  - `LocalSettingsStore` keeps its atomic writes.
  - Bindings live in the same file (M16): `settings.json` version 3, with only what differs from
    `project.godot` saved.
  - **M29:** version 4. The migration divides mouse aim by 22 onto Counter-Strike's scale, so a
    player's turn per inch of mouse is what it was.
- **The Reins (M16, built at v0.16.0)**, settled at Start M16:
  - **Riding and match actions only:** speed up, slow down, steer, lean, aim (the pad's stick; the
    mouse aims and is not an action), fire, scope, ready, skip the killcam, ride again, pause, next
    chair. **The menus' own controls stay fixed**, so nobody can lock themselves out and the prompt
    bar's glyphs stay true.
  - **One key or mouse button and one pad input each**, as the defaults are.
  - **A clash swaps:** the action that had the input takes the one given up, and the page says
    "Fire and Slow down swapped."
  - A cell is captured by the next press of its kind: a key or a mouse button (not the wheel), or a
    pad button or a stick or trigger pushed past 0.6. Esc cancels; a pad capture gives up after 5 s,
    because every pad button is one a player may want. Backspace or a pad's X puts one cell back to
    how it shipped; RESET ALL asks first.
  - Applied at once from the menus or the pause menu: the action map is edited in place and every
    `InputDevice` re-reads it. Both splitscreen players share the bindings, as they share every
    setting; a pad binding is every pad's.
  - The in-match prompts name what is bound: "K — READY", "B — SKIP" for a pad player.
- **The Cross (M29, built at v0.29.0)**, `CrosshairPage`, a sub-page of Controls:
  - **Rows:** colour (Green, White, Yellow, Cyan, Red, Pink; CS green by default, settled at Start
    M29), length, thickness, gap (in thousandths of the view's height), centre dot, outline, style:
    dynamic / static.
  - **Presets** at the top, medieval names (settled at Start M29): **Herald** (the dynamic cross,
    the default), **Pinprick** (a dot), **Lancer** (a static cross and dot), **Banner** (a large,
    thick cross). A preset shapes the cross and keeps the colour; the page names the preset it
    matches, or says "Your own cross".
  - **A live preview** over a strip of sky and a strip of the lists, drawn by the overlay's own
    shader: the gap opens and closes as the cone would, and every few seconds it dims, as it does
    while the bolt cycles, so the dim reads too. Backspace or a pad's X puts the cross back.
  - **Dynamic** opens and closes the gap with the cone and the sway; static never moves.
  - The scope's reticle is not edited here: the glass is the rifle's, not the player's.
- **Still shared:** both splitscreen players share one set of settings. There is no
  per-player split yet (DESIGN.md).
- **Colour-blind lane colours** must still clear `ground_check`'s 0.60 saturation floor.
- **Fixed by design:** `fov_scoped` stays locked, because the zoom is the mechanic.
  Discord still has no in-game switch, by choice.

### 4.7 Rage Quit

A confirm page titled "RAGE QUIT?". It offers **Stay and fight** (focused first) and
**Flee the realm**. Cancel on the main menu opens it, so a stray Back press never quits the
game.

### 4.8 Results (M15, built)

The final score and each rider's kills, headshots, no-scopes and horse hits, as a table, plus the
callouts ("Most no-scopes", "Horse's least favourite", from `lines.json`). It replaces the HUD's
"THE MATCH IS YOURS … R — RIDE AGAIN" banner, in every arena session.

- **Online and Same Couch** go back to the lobby room. **Each player continues alone** (settled at
  Start M15): the room shows who is still "reading the scroll", and the host cannot START while
  anybody seated is.
- **Duel and Practice** offer Ride again / Change setup / Main menu.
- **Knights and spoils (M16):** each rider's title sits under their name, and **Spoils** lists what
  this machine's players earned that match - "Sir Aldric earned Woodland", "Sir Aldric earned the
  title Helm Splitter" - with the airhorn and a sparkle. Every peer announces its own. A Duel or a
  practice names its own player rather than "Rider", which it did until M16.
- **Everybody reads the same page.** Every peer counts the match (`MatchTally`, with the same
  credits as the save file); a room's host publishes its count, so the page is one dictionary sent
  once. A Duel, a practice and a command-line session read their own.
- **The final killcam plays first.** Results that arrive while it runs wait for it, and so does the
  room page, which would cover it just the same.
- **The killcam from M29 (built at v0.29.0):** the killer's eyes up to the trigger, with the killer's
  hands and camo, then a bullet cam behind the round to the hit, slowing into slow motion at the end
  and holding on the victim as it falls. Before it, the dead player's view falls with its body for
  half a second. The lead-in is cut to fit the 3 s hold. Skipping works as before.
- **The conditions** (built at M18, v0.18.0): one small line under the score, for example
  "Valley · Hills · Storm · Night". The host sends it in the results.
- **Knights (M19, built at v0.19.0):** a bot's row carries its knight's name, with its tier and
  style under it where a person's title goes ("Knight · Rusher"). A plain bot (the command line's)
  is still "Knight (bot)".
- **In a tourney (M20)** the one button is **TO THE BRACKET** (§4.11). A loss goes to the end
  pages instead.

### 4.9 The lobby room (M15, built)

Online (Open Field) and local (Same Couch). Duel and Practice skip it. Its title is **The
Pavilion**.

- **Over the arena, not in the menus** (settled at Start M15). The plan had the session start in
  the menus and cross into the arena and back each match; the room is instead a full-screen page
  over the arena the session already lives in, with the horses on the line behind it. There is no
  scene change between room and match, a rematch has nothing to load, a late joiner is a spectator
  by construction, and the `tests/net` harnesses - which build a `MatchSim` of their own - never
  meet it. The architecture risk this section named went with the scene change.
- **The baseline:**
  - a roster of names (profile names with their honorific and title from M16, "Sir Aldric,
    Noscope Paladin"; `--name` on the command line, which has no title) and where each one is:
    ready, not ready, reading the scroll, on the bench, watching
  - **Your riders:** the chair each player at this machine is in, stepped left and right through
    the free chairs and the bots'
  - **The chairs:** who is in each, ready marked with a tick
  - **READY** for everybody; **START** for the host, lit once everyone seated is ready and back
    from the results. **The host presses START** (settled at Start M15), then a 3 s countdown
    that any un-ready, rule change, seat change or departure cancels
- **The host edits rules live:** teams, first to, ammo, rounds a pass, range dummies, free ammo.
  Everyone sees the change and everyone is un-readied. A 2v2 dropped to a duel empties the seconds'
  chairs and tops a couch pair back up. **From M17** (planned at v0.16.3) the rules gain
  **Landscape, Terrain, Weather and Time**, each Random by default. The host resolves Random when
  the match begins, and everybody rides the same roll. **Built at M17 (v0.17.0):** the room shows
  the **Landscape and Terrain** rows (Weather and Time from M18 - built at v0.18.0). A pinned row takes effect at once,
  so the arena behind the room changes to what will be ridden, behind a fade; the summary names
  what is pinned ("1v1 · first to 3 · … · Valley · Hills").
- **Chat:**
  - **Quick-chat:** fourteen canned lines from `lines.json`, one press each.
  - **Free text:** keyboard-first (Enter sends). A pad's A opens the M14 on-screen keyboard.
    Steam's own keyboard needs Steamworks, which arrives with M10; on a Deck, Steam+X still
    summons it over the field.
  - Both live on **The Heralds' Board** page, reached from the room, the results and the pause
    menu. The room and the results show the log down the right.
  - **During a match** (settled at Start M15): lines arrive as a fading feed at the lower left;
    nobody sends with the rifle up.
  - Somebody who comes in late is sent what was said before.
- **Host powers:**
  - **Kick:** "Show the door". The player lands on Join with "Kicked by the host." and is
    **barred for the life of the room** (settled at Start M15): coming back gets "Barred from
    that room." The bar is by the player's token, so restarting the game gets round it - a real
    identity arrives with Steam (M10), as for migration.
  - **A bot of any tier in any empty chair**, one chair at a time; FILL THE CHAIRS for all of them
    at the rules' tier. The tier is a rule (`MatchRules.chair_bots`), so it travels with the rules
    and survives a migration.
  - **A bot gives up its chair** to a person who arrives when every chair is taken (settled at
    Start M15). Bots are fillers.
  - **From M19** (built at v0.19.0) **a chair's bot is a knight.**
    - Each chair's spinner steps through "Any Page" to "Any Champion" (then the targets): a tier
      draws a knight of the rules' "Knights ride" style, and the chair then shows its name on that
      tier's step.
    - **CHOOSE KNIGHT** under the chairs opens the browser of knights already met, then "Which
      Chair?".
    - FILL THE CHAIRS draws knights at the rules' tier, each with its style rolled (settled at Start
      M19: each knight rides its own style, so a team may be mixed).
    - The roster, the chairs and the results name them.
- **The crowd (M20):** the room's matches have the gallery, with stands and reactions. Same Couch's
  matches have it too.
- **Addresses:** the host's LAN address(es) and port, as on the Host page.
- **LAN discovery:** a room announces itself once a second by UDP broadcast, and Join lists it.
  Godot cannot share a UDP port between sockets (measured at Start M15), and every check runs
  several copies of the game on one machine, so the announcement goes to four ports
  (`LanBeacon.PORTS`, 47900-47903) and each listener takes the first free one. Only the LAN hears
  it; a closed session never announces.
- **Late joiners** spectate the match in progress (a match riding shuts the seating), then join
  the room with everyone when it ends, seated from the bench. **The camera** (settled at Start
  M15): the attract joust's cinematic one, with killcam cuts; LB/RB (Q/E) rides along over each
  occupied chair's shoulder in turn and back. **From M29 (built at v0.29.0)** riding along is that
  rider's eyes, with its crosshair and its hands, and **V** (a pad's **Y**; "Chase camera" on the
  Reins, settled at Start M29) toggles a chase camera over the shoulder. The banner says "LB / RB —
  ride along · Y — chase". A dead 2v2 rider rides along in its teammate's eyes once its own fall
  has been seen, with the same toggle; the Grand Tourney's watchers ride along as the room's do.
- **The host leaving the room closes it** (settled at Start M15), with "The host fled". Migration
  stays an in-match feature: the room holds it off while its doors are open and lets go while a
  match rides, on every peer. A host lost mid-match hands over as before, and the new host keeps
  the room.
- **Command-line sessions skip it** (settled at Start M15): `--host` and `--join` behave as at
  v0.14.0, forming in the arena; `--room` opens a `--host` session as a room, and a joiner is
  shown the host's room if it has one.

### 4.10 Pause menu

"REINED IN" stays. It is restyled into the theme and keeps its behaviour (freeze offline,
overlay online). Its buttons are **RIDE ON**, **THE TINKERER** (the shared Settings, §4.6),
**LEAVE THE LISTS** and **RAGE QUIT** (draft). From M15 a room's online match adds **SAY
SOMETHING**, the chat page (§4.9). **From M18** (built, v0.18.0) a small line names the match's
conditions, as on the results page (§4.8).

**In a tourney (M20, planned at v0.18.5)**, LEAVE THE LISTS asks first, with **Stay** focused:
- **YIELD**: forfeit the match. You are out, and the end pages follow.
- **WITHDRAW**: back to the menus with the tourney saved. The match restarts 0-0 on RESUME.

Rounds already ridden stay in the record either way, as they do today.

**On the Long Road (M21, planned at v0.20.1)**, LEAVE THE LISTS asks first, with **Stay** focused:
- **YIELD**: lose the joust. It costs a life, and you ride past. On your last life it says so, because it means falling back to the last town.
- **SAVE & QUIT**: back to the menus with the run saved. The joust restarts 0-0 on RESUME.

### 4.11 The Tourney (planned at v0.18.5, built at v0.20.0)

The decisions are in [DESIGN.md](DESIGN.md#the-field-and-the-tourney-m19-m20). These are the pages.
Every label is a draft.

**As built (v0.20.0), where it differs from the plan below or fills it in:**

- **Setup:** the Grade row names the grade, and the note line says its tiers ("Squires to
  Bannerets"). A second player claims a device on The Field tab; with two in a 2v2, a row asks
  "They ride: As your second / Their own entry". A code typed on the Rules tab sets every row, and
  a row changed by hand goes back to a fresh draw.
- **The draw:** the venue and "1v1 · 16 · County Tourney · code 8HZV-XAGY-5ZRH" along the top;
  every leaf but yours slams in, a few at a time, then your first opponent last with the airhorn.
  The first press puts them all up; the second rides.
- **The bracket:** a box shows a knight's given name ("N0sc0pe") with its device; the scouting card
  under the tree has the whole of it, with the second of a 2v2 pair. Each score sits in the box of
  the match's winner. A third-place match sits under the final.
- **Your road:** a line a match ("Quarter-final — Sir Luc4n — Won 2-0") and the conditions and your
  tally under it.
- **The ceremony:** the match's words go (the HUD, the report, the room's banner), the camera
  orbits the champion's rider, the cup rises over the saddle in its metal, lit a little so it reads
  at night, and the stands get on their feet. The herald: "SER N0SC0PE THE BOLD — CHAMPION OF THE
  COUNTY TOURNEY AT N0SCOPE GREEN", or "… TAKES …" for a nod. Any press skips.
- **A tourney match has no playtest keys and no prompts on the line**: no R to restart, no ready
  press. RIDE and NEXT MATCH ready everybody in a chair.

- **The tile:** THE TOURNEY on Ride Alone.
  - With a tourney in progress it offers **RESUME** (the bracket, where you left it) or **NEW DRAW**.
  - NEW DRAW abandons the old tourney after a confirm with "Keep riding" focused, and abandoning
    counts as a yield.
  - One tourney is in progress per profile.
- **Setup:** one page in three tabs, as the Tinkerer is laid out. **RIDE** is on every tab, and the
  last setup is remembered (`MenuPrefs`).

  | Tab | Rows (default in bold) |
  |---|---|
  | **The Field** | Teams **1v1** / 2v2 · Entrants 4 / 8 / **16** / 32 · Grade: Village Fair / **County Tourney** / Royal Tourney / King's Joust · Partner (2v2): a tier (**Knight**), CHOOSE KNIGHT, or the couch · Final: **Bo3** / Bo5 · Third place: **off** / on |
  | **Conditions** | Season: **Random** / Summer / Winter · Weather: **Random** (within the season) / Clear / Rain / Storm / Snow · Time: **Through the day** / Random / Dawn / Noon / Dusk / Night · Landscape: **Random** / four · Terrain: **Random** / three |
  | **Rules** | Ammo rule and rounds a pass (the Duel's standard: **fixed, 5 a pass**, from 1-7) · Tourney code (typed, or on the on-screen keyboard) |

  - A pinned weather sets the season it belongs to.
  - **A second player** claims a device here, as on Squire Up (§4.3). In 1v1 they are a second
    entrant, drawn at random. In 2v2 they pick **As your second** or **Own entry**, the latter with a
    knight partner.
- **The draw:** the bracket builds itself before match one. Names slam into their slots, with your
  first opponent last, and the venue's name and the code sit along the top. Then RIDE. There is no
  redraw.
- **Before each match:** no card. The herald calls it on the line: "SEMI-FINAL — SER N0SC0PE".
  The rounds are Round of 32, Round of 16, Quarter-final, Semi-final and Final.
- **After a win:** the final killcam, then the Reckoning (§4.8), then TO THE BRACKET.
- **The bracket page:**
  - **The look:** a mirrored tree on parchment with the menus' mashup, its two halves converging on
    the final at the centre. Your path is in neon. Each line has a device and a name, the scores
    are stamped on, and the fallen are struck through.
  - **Size:** a 32 opens zoomed on your quarter, and the bumpers or the wheel zoom out to the whole.
  - **The round animates in:** winners' lines draw forward match by match, and your next opponent
    is revealed last. Any press skips to the end.
  - **UPSET:** a low tier knocking out a high one gets a stamp, the airhorn and a sparkle.
  - **Scouting:** focus any entrant to read their card: device, tier, style, results this tourney,
    and your record against them.
  - **Buttons:** **NEXT MATCH** starts the next one, and Back asks whether to WITHDRAW.
  - **Behind it:** the next match's weather eases in over the same ground.
- **Couch:** when one couch entrant rides, the other watches full screen. When the two meet, it is a
  splitscreen duel.
- **The end,** whether you are knocked out or have won:
  1. the finished bracket, the champion at its centre
  2. **YOUR ROAD**: your placing ("Top 4 of 32") and every match you rode, with its opponent,
     score, conditions, and your kills, headshots and no-scopes
  3. **the ceremony**: fanfare, the airhorn and the herald crowning the champion with a trophy if
     it is you, or a short nod to whoever won it if it is not
  4. **the spoils**: titles, camos, cups and records, announced as the Reckoning does

  Then back to the Tourney tile.
- **The crowd** is fullest in a tourney, and loudest in the final.
- **Discord:** "Tourney 1v1 · Semi-final vs Ser N0sc0pe · Rain, dusk" while riding. A line from
  `lines.json` is shown while a tourney page is up.

### 4.12 The Long Road (planned at v0.20.1, the road built at v0.21.0, the purse at v0.22.0)

The decisions are in [DESIGN.md](DESIGN.md#the-long-road-m21-m22). These are the pages. Every label
and herald line is a draft. Pages marked **(M22)** arrive with the purse; until then M21's stops are
jousts, gates and towns.

**As built (v0.21.0), where it differs from the plan below or fills it in:**

- **The tiles:** Ride Alone reads DUEL, THE LONG ROAD, THE TOURNEY, and STORY (locked, with the
  old Long Ride's jokes).
- **Setup** is one page: Team, Partner (2v2), Grade with its note, Ammo, Rounds a pass, Road code,
  and A second player. Claiming a second device makes it a 2v2 with the couch as your second.
- **The map:** the conditions and the run's numbers along the top ("LIVES 3 · FALL-BACKS 1 ·
  RENOWN 120 · WOUNDED · HORSE −20%"), then the parchment strip for the stretch. Below it, one line
  for the focused stop ("SKIRMISH — Piers Desync, Footpad · Hedge Knight · best of 1"), and one
  button a way: RIDE ON, or at a fork the kinds ("JOUST", "AN OFFER", "AN INN"). The strip names
  the focused stop's riders, and the next step's when it does not fork. Shut stops (a merchant, an
  event, a den) are struck through until M22. Back is SAVE & QUIT, after a confirm.
- **A stop that is not a joust** is a short page: an inn offers REST (mend, and sleep to morning);
  the rest say they are shut ("The cart is gone.").
- **After a loss:** "Beaten", who took it and the score, REMATCH, and RIDE PAST where it is allowed.
  At a gate the page says "The gate is the only way on."
- **A town:** its name as the title, "Checkpoint kept.", REST, then SMITH, STABLE and TAVERN shut
  until the purse. In a 2v2, THE SECOND SEAT: SWAP SEATS and HAND TO <knight> for a couch pair, or
  TAKE THE SEAT under "<knight> rides second", with a device claimed on the page.
- **Fallen:** "Felled by Ser N0sc0pe.", the numbers, and BACK TO <TOWN> ("1 fall-back left"), or
  THE END.
- **The capital:** the ceremony ("PLAYER — CHAMPION OF ROYAL FL4NK", the trophy rising), then the
  capital's page with RIDE ON and REST HERE.
- **The end:** YOUR ROAD with the epitaph over the road's lines (renown, towns, jousts won, the
  bosses, the rival, the best kill, any falls), then the spoils.
- **The herald** calls the stop, then the knight call follows. A road folk's call names their tier
  only ("BLACK T0M, HIGHWAYMAN — HEDGE KNIGHT"); they ride plain.
- **THE ROLL** (the Armory) lists the road folk under the 128: "The road folk · 3 of 30 met".

**As built (v0.22.0), the purse:**

- **Setup** gains a **Kit** row: Plain and each kit unlocked, with its line, and "2 of 5 kits · more
  unlock as you ride". A typed code leaves the kit as it was.
- **The map** adds CROWNS (one figure a person on the couch) and CURSED to the numbers line, the
  perks a named rider carries to the stop's card ("… · Great helm"), "two to a horse" for an
  outnumbered joust, and a line for each item that fired as the map opened ("Mend: a wound
  closes."). The footer gains **BRIBE** (a blocker, with a Bribe in the pack) and **THE PACK**.
- **THE PACK:** the purse and the kit, gear by seat, the team's horse and gear, each item with a
  check (off holds it back; Bribe and Lucky charm say "pressed where it applies"), trinkets, and any
  curse in red. Back returns to the map.
- **A shop:** "The Smith", "The Stable" or "A Merchant's Cart", a line, then a row a piece: "Bigger
  chamber — 255", "Quick bolt — owned", "Mend — 60 (1)". A catch says so in its line. Paying (a
  couch pair's purses) and For (a 2v2's seat) are spinners above. REROLL (a Lucky charm's count).
  ONWARD.
- **An inn:** REST, A LIFE — price (until the cap), LIFT <curse> — price. Also every town's INN.
- **An event's card:** its title ("The Toll Bridge"), a line or two, a button a choice with its cost
  in its line. A choice that resolves shows what happened in green under the card, then ONWARD. A
  joust choice rides it; after it, the card again with the outcome. A knight seeking to join shows
  the device roster under the card, and TAKE THE SEAT YOURSELF once a second device is claimed.
- **A den or a tavern:** the game's name, a line, the table (green felt), what happened in green,
  "2 of 3 plays left", the Stake (and Face or Call) rows, and PLAY (ROLL, SPIN, STAKE IT, BUY A
  BOX — 85, CALL IT) in the footer beside ONWARD. Thimblerig shows CUP 1-3 after the shuffle. The
  headshot fills the felt with the scope's black ring, the crosshair and HEADSHOT in red. Two wins
  in a row: "2 IN A ROW!".
- **A boss's spoils** ("The Victor's Spoils"), after a gate or the rival: three buttons, For in a
  2v2, REROLL, then "Taken: Courser." and ONWARD.
- **The herald:** "SER N0SC0PE AGAIN — GREAT HELM" for the rival; "THE HELM HOLDS", "THE PLATE
  HOLDS", "THE BUCKLER HOLDS", "IRON WILL" in the lists; "SECOND WIND", "THE PHOENIX RISES",
  "REMOUNT".
- **The Reckoning** says what the joust paid first: "+45 crowns · +30 renown".
- **The end's spoils** add "Unlocked: the Marksman kit", "Unlocked: Glass cannon".
- **The Shelf** (the Armory) puts the key to the capital at the end of each row, one a road grade,
  dark until ridden, and lists "Drover's Road — The key · ridden 1" under THE LONG ROAD.

**The tile: THE LONG ROAD, "Ride till you die'd", on Ride Alone.**
- With a run in progress it offers **RESUME** (the stop where you left off) or **NEW ROAD**.
- NEW ROAD ends the old run after a confirm, with "Keep riding" focused.
- There is one run in progress per profile.

**Setup:** one page, laid out like the tourney's. **RIDE** is on it, and the last setup is
remembered.

| Row | Choices (default in bold) |
|---|---|
| Team | **1v1** / 2v2 |
| Partner (2v2) | **Rolled** / CHOOSE KNIGHT / the couch. A knight starts low and climbs with the road |
| Grade | Pilgrim's Way / **Drover's Road** / Knight's Road / King's Highway, with a note line saying where it starts and how soon Champions come |
| Kit **(M22)** | **Plain**, and any kit unlocked |
| Rules | The ammo rule and rounds a pass (the Duel's standard) |
| Road code | Typed, or on the on-screen keyboard. A code sets every row and rolls the same road |

- **A second player** claims a device here, as on the tourney's setup (§4.11), and rides as your
  second in 2v2.
- **A couch RESUME** asks for the devices again (Squire Up).

**Setting off:**
1. The first map.
2. The herald: "THE LONG ROAD — DAY 1".

**The map page.** This is where you choose the way, and where your run lives.
- **The look:** a parchment strip in the manner of an illuminated manuscript.
  - The road winds up the page, each stop a little painted glyph: joust, offer, skirmish, gate,
    town, inn, shop, event, den.
  - Your banner (or the pair's) marks where you are. Ridden stops are inked over.
  - The margins take the land's and the season's tint.
- **At a fork** the paths split two ways, or three at a crossroads. The pad moves between them, and
  a focused stop's card shows its kind.
- **The next one or two stops** also name their opponent: device, name, tier, style, and a perk if
  they carry one (M22). Further ahead shows only kinds, unless you have a Scout's report.
- **Along the top:** the day and hour, the season, the land and the weather now ("Day 4 · dusk ·
  Autumn · the Moor · Rain").
- **The run's numbers:**
  - lives, and fall-backs left;
  - crowns, one purse a person on the couch **(M22)**;
  - renown;
  - the carried wounds and lameness.
- **The pack (M22):** gear per seat, and one-use items, each with a hold-back toggle.
- **Buttons:** **RIDE ON** to the chosen stop. Back asks whether to SAVE & QUIT.
- **Behind it:** the next spot's world is built under the page.

**Before a joust: no card.** The herald calls it on the line:
- a blocker: "SER N0SC0PE BLOCKS THE ROAD"
- an offer: "SER N0SC0PE ACCEPTS"
- the gate: "THE GATE OF ASHVALE — SER N0SC0PE"
- the capital: "THE KING'S CHAMPION — SER N0SC0PE"
- the rival: "SER N0SC0PE AGAIN" (a perk named, from M22)

The round-1 knight call (M19) follows.

**The HUD on the road:**
- A lives row ("LIVES 3").
- The wounds and lameness ridden in with, shown on the condition line from the first round
  ("WOUNDED ×1 · HORSE −20%").
- Nothing else new. Crowns and perks stay on the pages.

**After a joust:**
1. The final killcam.
2. The Reckoning (§4.8), with the purse **(M22)** and renown.
3. **On a loss, a choice:** **REMATCH** (the same opponent, a fresh joust) or **RIDE PAST** (no
   purse; a knight who beat you may become your rival).
4. **The ride:** about 5 s alongside your horse cantering off down the road. Any press skips it.
5. The map.

**Out of lives:**
- A page, "FALLEN", names who did it.
- Then **BACK TO ASHVALE** ("1 fall-back left"), which goes back to the last town as you reached it.
- With no fall-back left, it goes to the end instead.

**A town:**
- **On arrival:** the town's name (a generated mashup, like the tourney's venues), and a sting as
  the checkpoint is kept.
- **Its places**, each a row:
  - **SMITH** and **STABLE** **(M22)**: rider and rifle gear; horse gear, Farrier and Pardon.
  - **INN**: mend, sleep to morning, buy a life (prices from M22).
  - **TAVERN** **(M22)**: a game of chance.
- **THE SECOND SEAT**, in a 2v2:
  - swap primary and second between two couch players;
  - hand the seat from a knight to a couch player (a device claimed here, as on setup);
  - or from a couch player back to the knight waiting at the inn.
- **ONWARD** to the map.

**The gate and the capital:**
- A full stand at each.
- **At the capital, after a win:**
  1. The tourney's ceremony: the camera orbits your rider, the herald crowns you, and the trophy
     rises.
  2. Then a choice: **RIDE ON** (no more checkpoints, from here) or **REST HERE**, which ends the run
     at the capital.

**The shop (M22):** the smith, the stable, or a road merchant's cart.
- Each piece of stock has a price.
- What you own is marked.
- Rider gear is bought for a seat (yours, or your partner's).
- On the couch, each player buys from their own purse.

**An event card (M22):**
- A title and one or two short lines, then two or three choices, each with what it costs.
- A choice that is a joust or a range goes into the arena and is played; the rest resolve on the
  card.
- **A knight seeks to join** adds **TAKE THE SEAT YOURSELF** when a second device is claimed. It is
  offered right after they join, and again at every town.

**The games (M22):** one short animated page each, at a den stop or a town's tavern.
- **Crown & Scope:** choose a face and a stake; three dice tumble.
- **Rota Fortunae:** stake, then spin the wheel.
- **Thimblerig:** stake, then the cups shuffle and you pick one.
- **The Reliquary:** pay, and it cracks open with a rarity flash.
- **Heads or Headshots:** call it, for a life. A wrong call is a headshot (a scope flash, the
  crack, "HEADSHOT", one life gone). A right call pays well, plus a life. The dealer refuses your last
  life ("No. You need that one.").

Stakes are capped. The herald calls a streak.

**The end, out of lives and fall-backs, or resting at the capital:**
1. **The epitaph:** "FELLED BY SER N0SC0PE · DAY 9 · THE MOOR", or "RESTS IN THE CAPITAL".
2. **YOUR ROAD:** the grade, the towns reached, the gate bosses, the rival, your best kill, and the
   renown it all came to.
3. **The spoils:** titles, camos, the trophy, a new best, and from M22 the unlocks and kits.

Then back to the tile.

**The crowd:** none in the wilds, a few at a roadside village, a full stand at a gate and the
capital, and more of it as your renown grows.

**Discord:**
- On the map: "The Long Road · Day 4, the Moor".
- While riding: "The Long Road · Day 4 · vs Ser N0sc0pe · Rain, dusk".
- A knight may be named; a person never is.

### 4.13 Online (planned at v0.22.2; Casual and Ranked built at v0.26.0, the Grand Tourney at v0.27.0, 2v2 at v0.28.0)

The decisions are in [DESIGN.md](DESIGN.md#online-play-m23-m28). These are the pages. Every label
and line is a draft, settled at the Start of the milestone that builds it. Messages stay short.
**As built at M26** below, photographed by `tools/queue_shots.sh` (21 pictures).

**The queue page** (CASUAL JOUST and RANKED JOUST, M26, built), crumbs "Multiplayer › Online ›
Casual". Tabs: casual has QUEUE and HISTORY, ranked QUEUE, TOP 100 and HISTORY.
- **Signing in:** "Waking the lists…", with "The first visit of the day can take a minute or two."
  It never reads as a failure while it waits (up to ~2 min 15 s from fully idle).
- **FIND A JOUST**, then CANCEL in its place, "In queue 1:24 · 3 searching", and "Ping 42 ms" to the
  service. Over 150 ms: "Ping 188 ms · High ping. Shots may land late." Nobody is blocked.
- **Ranked** shows the tier big ("Knight II", "Champion · 7th", or "Unranked · 3/5") over the record,
  "21 W · 16 L". Casual shows its record.
- **Both queues at once** (settled at Start M26): each page joins its own; "Also in the casual
  queue." under the other's.
- **CANCEL** leaves this page's queue. Leaving the page does not: the queue keeps running.
- **Refusals**, in the status line with FIND A JOUST greyed: "Update the game." (older), "Servers are
  on 0.26.0." (newer), a closed queue's own line ("Not open yet."), "Steam is not running.", and
  "The lists aren't answering." with RETRY. A ban reads "Banned." and its reason.
- **TOP 100:** "1. Ser N0sc0pe — Champion · 1st", your own row lit, and "Your place" under it when
  you are not in it. **HISTORY:** "vs Ysolde · 5 — 3 · Win · Knight II ↑", the date as the help line.

**The banner** (M26, built): while queued, a strip with the queues and the wait, "Casual + Ranked ·
1:24 · CANCEL" (CANCEL is for the mouse; by pad, the page's CANCEL or the pause menu's LEAVE QUEUE).
**Top right over the menus, bottom left over a match** (pictures settled both), and not over the
queue page, which says the same. After accepting it reads "Waiting for your opponent…", "Preparing the
lists…" or "Servers busy. Waiting…". A one-off line takes the strip for 5 s: "Opponent didn't accept.
Back in queue." **Open Field:** hosting or joining a room while queued asks "Leave the queue?" first
(a room and the queue don't mix).

**Match found** (M26, built): a prompt over whatever is on screen, the pause menu first if a match is
riding: "Match found", the mode, a 15 s countdown, **ACCEPT** and **DECLINE** (B declines).
- **Declined or timed out:** "Removed from queue." No cooldown (settled at Start M26).
- **The other player declined:** "Opponent didn't accept. Back in queue." Back at the front.
- **Accepted by both:** "Waiting for your opponent…" until both have, then "Preparing the lists…"
  until the server is ready, then Connecting. Beyond the cap: "Servers busy. Waiting…"
- **During a local match** the pause menu opens first and the prompt sits on it; accepting leaves the
  match by its own way out (a tourney withdraws, the Long Road saves and quits) and rides.

**In the match:** the arena as ever, the crowd included, with quick-chat only between strangers.
- **A player dropped:** "Ser X lost connection · 0:52" over their rider.
- **Back in time:** "Ser X is back."
- **Out of time:** "Ser X forfeits." in ranked, or "A knight takes Ser X's place." in casual.
- **The server lost:** "Server lost. Match void." and back to The Lists.

**Built at M24, ahead of the queue** (v0.24.0), so a command-line join on a ticket
(`--join=ADDRESS --ticket=JWT`) reads sensibly. The lines are in `lines.json` under `online`:
- **Before the match:** the Pavilion (§4.9) with READY and nothing of the host's, crumbs
  "Online › Casual › Pavilion". Your chair is a line, "Ann — Lane A · primary", not a
  choice, and its chat page has the quick lines only. It starts itself once everyone is ready, or 30 s after everyone is
  seated. Leaving asks first: "Your rider rides on without you."
- **On the feed** (the room's own lines): "Ann dropped. 60 s to return.", "Ann is back.",
  "Ann forfeits." in ranked, "A knight rides for Ann." in casual. Free text is refused between
  strangers; the quick-chat lines still go.
- **This client's link went:** RECONNECTING… over the arena, "Link lost. Riding back to the
  server…", with LEAVE. It dials every 2 s for 60 s; then "Server lost. Match void." on The Lists.
- **The server voided the match:** straight to The Lists with its line: "A rider didn't arrive.
  Match void." or "Server time limit. Match void."
- **A ticket turned away:** The Lists with "Ticket refused.", "Ticket expired.", "Wrong server."
  or "Update the game."
- **The same account joined again elsewhere:** the new connection takes the chair, and the old one
  goes to The Lists with "Signed in elsewhere." rather than dialling back.
- **Results:** the Reckoning with the outcome under the score - the score as ridden, "0 — 0", over
  "Ann forfeits." - and one way out,
  MAIN MENU, until M26 brings REQUEUE and REMATCH. Once the results are in, the server going away
  is the end of the match, not a lost link, so the page stays until it is read.

**Results** (§4.8, M26, built): the usual page, plus **REQUEUE**, **REMATCH** (casual only) and
**THE LISTS** ("BACK TO THE LISTS" pushed the buttons past the column, in a picture).
- **REMATCH** counts who pressed it, "REMATCH 1/2", and the same server rides again once both have;
  "No rematch." once either has gone. It lives in the server's 30 s linger.
- **REQUEUE** goes back to the queue page and joins the same queues again.
- **Ranked** adds a line under the score once the service has the result ("Weighing the ranks…"
  meanwhile): "Knight II ↑", "Promoted: Knight I", "Down to Knight III", "Placement 4/5", or
  "Placed: Squire III". Arrows, not ▲▼, which the pixel face lacks.

**The ranked page** (M26, built, from RANKED JOUST): the queue page above, with its tabs. The top 100
hides banned accounts.

**The Grand Tourney** (M27, built at v0.27.0; settled at Start M27), photographed by
`tools/grand_shots.sh` (20 pictures):
- **The page** (GRAND TOURNEY, third on The Lists), crumbs "Multiplayer › Online › Grand Tourney",
  tabs TOURNEY, RECORD and HISTORY. TOURNEY: "Eight ride: people, and knights in every empty
  place.", **FIND A TOURNEY** (a public lobby), **OPEN A LOBBY** (a private one), and under "A
  friend's lobby" a **Lobby code** field with **JOIN BY CODE** ("That code has a typo." before
  anything is sent). The joust queue's refusals read the same here ("Not open yet.", "Update the
  game."). Queued for a joust, it asks "Leave the queue?" first: a lobby and the queue don't mix.
  RECORD: the online record, "6 entered · 1 won · best Champion", and this machine's, with "Win one
  for the Grand Crown." until it is. HISTORY: "Grand Tourney · Runner-up", the date as the help line.
- **The lobby page, "The Gathering"**, one column as the Pavilion (settled at Start M27). The header
  says what happens next and is always in view: "Public · 3/8 · Ready in 0:42 or be removed",
  "Private · 2/8 · K7QM-2XA9", "The draw needs two people.", "Drawing the tourney…". Then **the
  places**, a line each - "Ser N0sc0pe — Ready · Banneret I", "A knight rides here" - and **the
  rules**, as lines ("Grade — County Tourney", "Final — Best of 5" ...). A private leader's rules are
  the single-player setup's rows, stepped in place; each change unreadies everyone. The leader's
  view of another person's place is a row that shows them the door. Actions: **Leave**, **READY** /
  **NOT READY**, and in a private lobby **INVITE A FRIEND** (Steam's game invite, carrying the code).
- **Removed** (unready, kicked, the lobby closed): back on the page, with the line said: "Removed:
  not ready in time.", "Removed from the lobby."
- **Everyone ready:** **the draw**, over the lobby, while the server starts: the single-player
  draw's slam, the venue, "1v1 · 8 · County Tourney" (no code: a Grand Tourney's people cannot be
  ridden from one), and "Preparing the lists…". "Servers busy. Waiting…" or "Server failed. Back in
  the lobby." if it comes to that.
- **On the server**, the single-player tourney's pages, mirrored ("The Grand Bracket"), with a line
  over the bracket: "Quarter-final: Wrenfield vs Dame Ygr4ine · Ready in 0:22". Riding next:
  **READY** (READIED once pressed); still in: **KEEP WATCHING**; out: "You placed Top 4 of 8 · Final:
  Maud vs Bertrand" with **SPECTATE** and **LEAVE**. Back asks "Leave the Tourney?": "A knight rides
  for you in 60 s." or "You keep your placing."
- **After each match:** the Reckoning, with **TO THE BRACKET**; the bracket comes up by itself 12 s
  after the match ends.
- **A dropout**, on the feed: "Bo dropped. 60 s to return.", "Bo is back.", "A knight rides for Bo."
- **The end:** "The Final Bracket" ("Champion: Wrenfield"), YOUR ROAD (your own matches only), the
  ceremony - the Grand Crown rises over the champion's rider - and the spoils: "Wrenfield takes the
  Grand Crown", "Grand Tourneys: 2 entered · 1 won · best Champion", and what it earned ("Wrenfield
  earned Laurel", "... the title Grand Champion"). Then The Lists.
- **The Armory's Shelf** has the Grand Crown on a row of its own, over the cups, with its line ("3
  entered · 2 won · best Champion").
- **Discord:** "In a Grand Tourney lobby (3/8)", "Drawing a Grand Tourney", "Grand Tourney ·
  Semi-final · Rain, dusk", "Watching the Grand Tourney · Final". A person is never named.

**2v2** (M28, built at v0.28.0; settled at Start M28):
- **The queue page** (CASUAL JOUST and RANKED JOUST) gains a **Size** row before FIND A JOUST - 1v1,
  2v2, or Either (both queues at once, for a solo) - and for a solo at 2v2 a **Seat** row: Either,
  Primary or Second. The ranked tier and the record shown are the size picked; at Either, "2v2:
  Squire I" under the 1v1 tier. TOP 100 is the picked size's ladder; HISTORY reads a 2v2 "vs Cy & Di
  · 5 — 3 · Win · Squire I ↑", a stayer's spared loss "vs Maud & Wolfram · 2 — 5 · Spared", and the
  help line "With Ser Bo · 2026-11-20 20:14".
- **"Your partner"**, under it at 2v2: **INVITE A PARTNER** opens a party under a code and then
  Steam's friends, the invite carrying the code ("+qsj_party CODE"); "Party K7QM-2XA9 · waiting for a
  partner" until one joins; a **Party code** field with **JOIN BY CODE** for a friend's. Paired:
  "With Ser Bo · you ride primary", **SWAP** and **LEAVE PARTY**, and no Size row (a pair rides 2v2).
  Either member's FIND A JOUST or CANCEL is both's.
- **A couch pair** (casual only): "Or a second pad: press A to ride as your second." over the
  machine's roster, as on Squire Up; once a second device has a seat, FIND A JOUST queues the couch
  pair, "Fen rides second, on this couch.", over the roster (no party options for a pair). Ranked
  refuses it: "Ranked needs a Steam account each."
- **Queued**: "2v2 · In queue 0:42 · 3 searching", or "1v1 + 2v2 · …" at Either (the page names the
  mode). A casual solo with nobody: "No partner yet. A knight rides second in 0:18."
- **Match found**: "CASUAL JOUST · 2v2", "With Ser Bo · you ride second" (or "With Fen · on this
  couch", or "With a knight · you ride primary"), and "Waiting for the others…" once accepted, the
  banner saying the same.
- **Results**: a stayer whose partner left reads "Partner left. No loss." where the rating goes.
- **A party invite in a match** waits for the menus: "Party invite · join from the menus".
- **The Grand Tourney**: the TOURNEY tab gains Size (1v1, 2v2) before FIND A TOURNEY, and "Eight
  teams ride: duos, couch pairs, solos paired, knights in every gap." A pair has no Size to pick. The
  lobby's header reads "Public · 2v2 · 3/8"; its places are teams as they would be paired now, "Ann &
  Bo — Ready", "Jo & a knight — Not ready", "1/2 ready"; then a solo's Seat row, and the couch's
  second pad. A private leader's rules gain **Teams**, 1v1 or 2v2 ("Pairs are here: 2v2 only." going
  back with a pair in). The bracket names a team "Hal & Ivy".
- **Discord**: "In the 2v2 queue", "In the 2v2 queue · Knight II", "Casual 2v2 · Rain, dusk",
  "Ranked 2v2 · Knight II · Rain, dusk". A Grand lobby counts its teams.

## 5. Closed sessions

Duel, Practice, Same Couch and the attract mode **do not listen on the network**. There is
no UDP port on the LAN, no Windows firewall prompt, and nobody drops into your practice.
`ENetTransport.bind_address` (today `"*"`) binds to loopback and refuses peers. Only Open
Field hosts are joinable. `--host` keeps listening, and `--solo` becomes closed. Pausing is
unchanged: it keys off `NetClock.is_solo()`, which is about peers rather than the port.

## 6. Discord

Built at M14. Each screen gets its own status, for example "In the main menu", "Picking a duel", "In the
Armory", "Tinkering" and, from M15, "In the lobby (3/4)" and "Reading the results" while a page
is over the arena (`TournamentGrounds.menu_line`). The match lines are unchanged. Per
DESIGN.md's Discord row, a status never shows an address or a peer's name.
`Discord._describe` asks Boot for `menu_line()`, the line of the
`MenuStack`'s top page (`MenuPage.discord`, from `lines.json`). The attract mode is not a match (§3).
**From M18** (built, v0.18.0) the match's mode line ends with its weather and time, for example
"Practice 1v1 · Knight bots · Storm, night".

**From M19** (built at v0.19.0) a knight may be named, because the 128 are characters shipped
with the game, not people: "Duel 1v1 vs Ser N0sc0pe · Storm, night", or "vs 2 knights" for a pair. **From M20** a tourney reads
"Tourney 1v1 · Semi-final vs Ser N0sc0pe · Rain, dusk" (built at v0.20.0; a couch duel is "vs the
couch", and the score line under it is the match's). **From M21** (built at v0.21.0) the Long
Road reads "The Long Road · Day 4 · vs Ser N0sc0pe · Rain, dusk", and "The Long Road · Day 4, the
Moor" on the map. A person's name is still never shown.

**From M23-M28** (planned at v0.22.2; the lines settled at each Start): Open Field over Steam reads as
it does today. **Built at M26** (settled at Start M26: the player's own tier in ranked): queued, on
any page, "In the casual queue", "In the ranked queue · Knight II" or "In the casual and ranked
queues · Knight II"; a matchmade match "Ranked Joust · Knight II · Rain, dusk" or "Casual Joust 1v1
· Rain, dusk". The Grand Tourney (built at v0.27.0) reads "Grand Tourney · Semi-final · Rain, dusk", or "Watching the
Grand Tourney · Final" for a person not riding it. Steam names are people's names, so an
opponent who is a person is never named; a knight still may be. Steam's own rich presence is not
ours to set on App ID 480.

## 7. What changes for the checks

As built at M14, and changed at M15 where it says:

| Depends on the old menu | What happened |
|---|---|
| `tools/run_tests.sh` boot smoke test | Unchanged: `Boot` still prints the report, and builds the menus headless without an attract joust |
| `tools/perf_check.sh` (`--profile`) | Unchanged, plus a `menu` arm: `--profile-menu=SEC` measures the main menu with the attract joust riding. The Deck numbers are the user's to run |
| `tools/screenshot.gd` `LOBBY=1` / `ARMORY=1`, pause shots | Kept, against the new pages: the lobby is the main menu, the Armory a page on it. `tools/menu_shots.sh` shoots every page at 1280×800 (35 pictures from M15, with the room, its chat, the countdown, the feed and both results pages; `STOP=` for one) |
| `tests/client/armory_test.gd`, `pause_menu_test.gd` | Rewritten against `ArmoryPage` and the page-kit pause menu, with the same claims |
| `tests/client/discord_test.gd` | Unchanged; every page's status is pinned in `tests/client/menu_kit_test.gd` instead |
| `tests/client/input_edge_test.gd` | Every new action is read in `scripts/`; `ui_accept`, restated to add the pad's A, is the engine's to read |
| `tests/net/*_check` | Untouched by M15 - they build their own `MatchSim`, and every room switch on it is off by default. Run A/B against v0.14.0 |
| **New:** `tools/menu_check.sh` | M14's done-when: the assets regenerate byte for byte, a pad-only walk lands every ride as promised, and every setting survives a restart and reaches where it acts. From M15 Host, Join and Same Couch land in the room, and B on the Pavilion asks first |
| **New at M16:** `tools/knight_check.sh` | M16's done-when: a version 1 save migrated on boot and kept as `.v1`; by pad, a profile renamed on the on-screen keyboard, another made, given an honorific and made seat 1's, a third struck out after a confirm, and all of it found by a fresh process; bindings rebound by pad (a clash swapping) that ride a keyboard player's and a pad player's horse after a restart while the old inputs do nothing; Walnut earned in a real match of people over 80 ms / 5% and refused one kill short; a practice title announced on the Reckoning with the airhorn. `tools/menu_shots.sh` shoots the showcase whole, in close-up and with a locked camo tried on (44 pictures) |
| **New at M15:** `tools/room_check.sh` | M15's done-when: four processes at 80 ms / 5% - a room found by LAN discovery, chat, a live rule change, a ridden match, the same results everywhere, a rematch, a spectating late joiner who is kicked and barred, and "The host fled" |
| **Planned for M17:** `tools/world_check.sh`, `tools/world_shots.sh` | No edge on screen from any rider, scope, attract or spectator camera in all 12 worlds; the same seed builds the same world on two peers; a rematch rebuilds within budget. `menu_check`'s rule comparison keeps working because the four new rows stay "random" until the host resolves them |
| **M18 (v0.18.0):** `tools/weather_check.sh`, `tools/weather_shots.sh` | A rider reads at 500 m in all 16 weather and time combinations (at least 70% of its clear-noon contrast); lightning matches on two peers and in a killcam; the beds are in the cue log; the new settings survive a restart (`menu_check`) |
| **New at M19:** `tools/field_check.sh` | M19's done-when, six sections: the roster regenerates byte for byte, 21-22 a tier and every name and device its own; the six tiers as plain bots against a rider that keeps its line, where kills and kills a shot never fall down the order, and a page on the real ladder fires only on the three closest passes; four Knight-tier knights, one per style, where the rusher rides fastest, half the marksman's shots are past 400 m, 40% of the ambusher's are at a back and the weaver swings widest; three processes at 80 ms / 5% print the same knight, and the successor keeps it when the host is SIGKILLed; `knight_check --mode=field`, a version 2 save migrated to 3 and kept as `.v2`, a Banneret Rusher by pad with no redraw, CHOOSE KNIGHT empty and then listing the one knight met, THE ROLL at "1 of 128"; windowed, the boldest device keeping 70% of a plain banner's read at 500 m in all 16 hours and weathers. `menu_shots` adds THE ROLL (met and unmet), the reveal card and CHOOSE KNIGHT. `tests/client/menu_kit_test.gd`'s tier lists follow `DUEL_KEYS`; `menu_check` and `knight_check` walk the reveal card |
| **New at M20:** `tools/tourney_check.sh`, `tools/tourney_shots.sh` | M20's done-when, eleven sections: a code draws the same field, venue and plan in two processes; the ramp never falls over 1,000 draws a grade; rolled matches within 3 points of the table over 10,000; a piloted storm tourney of 4 to its end on one ground (one world computed, the rest eased), every match on its plan, two storms with two bolt timetables, a save after every match, the final louder; RESUME after a SIGKILL at the same digest; WITHDRAW and the same match again from round 1; YIELD's placing in the record; a couch pair seated in a split duel, and a whole couch tourney ridden by bots in the people's own chairs (`--tourney-autoride`) where each record holds exactly the matches its lineups seated it in; no crowd in a Duel, louder as it matters, the same on host and joiner; the art and the crowd's voice byte for byte; windowed, the 500 m read at the day's four new hours. `tools/tourney_shots.sh` rides a real tourney in a window and shoots the tile, the setup tabs, the draw, a Reckoning, each bracket animating and scouted, your road, the ceremony, the spoils, the brackets at 4, 8 and 32 (zoomed and whole) and the shelf (27 pictures). `menu_check` expects no crowd in the Duel and the Yard; `menu_kit_test` still holds a joke for the tourney's lock, which no tile shows any more. `perf_check` and `deck_check` gain a tourney-final crowd arm |
| **New at M21:** `tools/road_check.sh`, `tools/road_shots.sh` | M21's done-when, ten sections: the road folk regenerate byte for byte; a road code rolls the same road in two processes; the ramp in its grade over 1,000 roads; the road clear of the stands, the lands drifting, the seasons under the ceiling; a piloted stretch setting off wounded, its condition carried round to round and joust to joust; a fall back to the town's checkpoint and the same road ahead, then the end; RESUME after a SIGKILL; a couch pair swapping seats at a town; a second player taking a knight's seat; and, windowed, the 500 m read at every joust hour in every season and its weathers. `road_shots` rides a real road and shoots the tile, setup, map, a joust, the Reckoning, the ride, the four seasons, a gate and its town, the capital and its ceremony, a stop, a loss, a fall and the epitaph (33 pictures). `menu_check` walks the tile, the setup, the map and SAVE & QUIT; `menu_kit_test` keeps a joke for STORY's lock and drops the Long Road's. `perf_check` and `deck_check` gain a road arm at the capital |
| **New at M22:** `tools/purse_check.sh`, `tools/purse_shots.sh` | M22's done-when, seven sections: the house's edge in every game over 10,000 plays, the coin fair and a last life refused; one code's shops, events, dens, perks and spoils the same in two processes; the gear and the purse as arithmetic (`tests/sim/gear_test.gd`, `purse_test.gd`, the killcam's remount marking included); every piece of gear in the live sim (`tests/net/purse_check.tscn`); a piloted stretch where a knight joins, a den deals, a wager is ridden, a gate's boss carries a perk, its spoils are taken and a second player takes the seat at the town; the unlocks read back by a fresh process, `progression.json` still version 5; and the Marksman's and the Pilgrim's kits. `purse_shots` shoots the kit row, the map, the pack, the smith, the stable, a merchant, the inn, all nine cards and a result, each game set, playing and landed, the dealer's refusal, a boss's spoils and the end (37 pictures). Unattended road runs ride past the new stops unless a harness says otherwise, so `road_check` measures what it did |
| **New at M23:** `tools/steam_check.sh`, `tools/steam_live_check.sh` | Six sections: GodotSteam pinned, loading headless and binding every name the game calls, under glibc 2.28; the lobby code and the seams (gdUnit, `tests/online`); a room over the stand-in Steam at 80 ms / 5% through the real menus - Steam on the Host page, the code on the room page and the beacon, a join from the LAN list by code, Steam names, a forged token seated as a newcomer, a kick barred by account; `--no-steam` hosting and joining on ENet with the code greyed; the same with no GodotSteam at all; and `migration_check` over the stand-in (`CARRIER=steam`). `steam_live_check.sh` (only when asked) starts real Steam: a real lobby and code, and the 480 Web API proof. Real Steam, PC against the Deck on a second account, by hand. Windowed checks pass `--no-steam` beside `--no-discord`, and a harness scene never starts Steam |
| **New at M24:** `tools/dedicated_check.sh` | Eight sections at 80 ms / 5% with the server run from the project, or from the image with `DOCKER=1` (which also measures the image and its cold start): a casual match to one results digest on both clients and in the signed report, four bad tickets turned away with no chair, a blip dialled back; a client SIGKILLed and back on its expired ticket, hit while away, and the ready cap; a ranked forfeit; a casual knight that makes way; a killed server voided by both clients; a no-show; the lifetime cap; an idle CPU cap. `tests/online/dedicated_test.gd` holds tickets, orders and the absent rider as unit cases, against vectors from `tools/mint_ticket.py`. Every `tests/net` check A/B against v0.23.1. `tools/dedicated_shots.sh` shoots the 12 pages and lines a player meets on a dedicated server, with its own headless server and opponent, **to be looked at** |
| **New at M26:** `tools/queue_check.sh`, `tools/queue_shots.sh` | Five sections on Docker Compose, the real game from Boot with the stand-in Steam, servers started through the Docker socket, 80 ms / 5%: a decline (the other back at the front, the prompt's server voided), a casual ride and a REMATCH on the same server, ranked in both queues at once to first-to-5 with ratings equal to openskill.py's (`tools/openskill_ref.py --replay`), a prompt over a practice match's pause menu and the match left for the server, the admin's waiting list and a ban's kick. `menu_check` walks CASUAL and RANKED by pad and finds each saying "Steam is not running."; `menu_kit_test` finds them unlocked and the page opening on CASUAL. `tools/queue_shots.sh` shoots 21 pages and states, staged, **to be looked at** |
| **New at M27:** `tools/grand_check.sh`, `tools/grand_shots.sh` | Four sections on Docker Compose with the real game from Boot: the migration and the switch; people seeded apart over 1,000 draws for each count from 2 to 8; a public lobby where the unready is removed 60 s after the rest, a dropout's place is taken by a knight, every client prints the server's bracket digests and the placings land in the service; a private lobby joined by its code and ridden under its leader's rules. `tools/azure_check.sh` section 8 rides a Grand Tourney on Container Instances from here. `tools/grand_shots.sh` shoots the tile, the page's tabs, four lobbies, the draw, the mirrored bracket for a rider, a spectator and the knocked out, the Reckoning, the end pages with the Grand Crown, the Shelf and the Laurel pair (20 pictures), **to be looked at**. `menu_kit_test` finds the tile third and unlocked |
| **Planned for M28:** `tools/team_queue_check.sh` | A duo and two solos ride a ranked 2v2 with roles honoured, OpenSkill's team update against a reference, a couch duo in casual, a knight second after 60 s, a 2v2 Grand Tourney |
| **New at M29:** `tools/fp_check.sh`, `tools/fp_shots.sh` | The crosshair is the shot line at every scope blend; the view turns the frame the mouse moves and a click fires along the aim drawn; magnetism follows the device; the drawn arms sit on their hitboxes; the second's plate on its keys; the eased wheel; the settings migration and the crosshair editor. `fp_shots` shoots the views, the plate's slit and window by day and night, both couch splits, the killcam's eyes and bullet cam, the spectator's eyes and chase, and the new Tinkerer pages, to be looked at. `world_check` moves its rider poses to the eye; `menu_check` walks the new rows |
