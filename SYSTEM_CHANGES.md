# System changes

Changes made outside this project directory, to be reversed later if wanted.

| Change | Created by | Reverse with |
|---|---|---|
| pip cached ~4 MB of HTTP responses (the SCons 4.11.1 wheel and its index pages, six files written at 2026-11-12 19:01:48) in the **existing** `~/.cache/pip/http-v2/` | Installing SCons into `.venv/` (v0.13.6) | `find ~/.cache/pip/http-v2 -type f -newermt "2026-11-12 19:01:47" ! -newermt "2026-11-12 19:01:49" -delete` - or leave it; pip prunes its own cache |
| While the game runs with Steam open, it starts the Steam API as app 480 (Spacewar): Steam shows the player as "playing Spacewar" to their friends, and may count the time as Spacewar playtime on the account. An Open Field room over Steam opens a Steam lobby, which closes with the room | The `SteamLink` autoload (v0.23.0) | Run with `--no-steam`, close Steam, or delete `addons/godotsteam/` (or `*godotsteam*` and `*steam_api*` beside an exported game). A headless run or a harness scene never starts it |
| While the game runs with a Discord client open, it tells that client what this player is doing: the screen, or the mode, team size, round, score, party size and match time. It goes only to the local Discord app (here Vesktop, through `/run/user/1000/discord-ipc-0`), which shows it on the profile. No address, peer name or camo is sent | The `Discord` autoload (v0.13.6) | There is no in-game switch (decided at v0.13.6). Run with `--no-discord`, close Discord, or delete `*discord_partner_sdk*` beside the game |

M0 deliberately avoided touching anything outside the project folder. The notes
below record the places where that was a real choice rather than an accident.

## Not system changes

- **Godot is not installed system-wide.** It is pinned in `.tools/godot/`
  (gitignored) and runs in self-contained mode via the `._sc_` marker, so it
  creates no `~/.config/godot`, `~/.local/share/godot` or `~/.cache/godot`.
  The pre-existing `~/.local/share/godot/app_userdata/` on this machine predates
  this project and was not touched.
- **git `user.name` and `user.email`** are set in this repo's `.git/config`
  only, not globally (`ShadowXCC`, matching the nOSS repo).
- **The Windows export was run under Wine in a throwaway prefix** in the
  session's scratch folder, not `~/.wine`, with `mscoree` and `mshtml` disabled
  so no Mono or Gecko installer ran. Nothing was added to the desktop's menus.
- **The netfox spike binds UDP ports** in the 47990–47999 range on `127.0.0.1`,
  only while it runs. Its logs go to the session scratch folder.
- **M1's net tests bind UDP ports** on `127.0.0.1`, only while they run:
  `tools/ride_check.sh` uses 47910 by default and 48300–48600 when driven by
  `tools/run_tests.sh`, and its `PROXY=1` mode runs `tools/net_sim.py` as a
  local UDP proxy on the port above the one in use. All are overridable with
  `PORT` and `PROXY_PORT`. Logs go to a temp folder, or to `OUT` if set.
- **M2's shot test binds UDP ports** on `127.0.0.1`, only while it runs:
  `tools/shot_check.sh` uses 47920 by default, 48800–48990 when driven by
  `tools/run_tests.sh`, and 48600/48610 for its `PROXY=1` run. Overridable with
  `PORT` and `PROXY_PORT`, like the ride check.
- **The game itself listens on UDP 47910** by default (`--port=N` to change it),
  on all interfaces when hosting, so a LAN peer can reach it. Only while a match
  is being hosted; nothing is opened in a firewall and no port is forwarded.
- **M3's round test binds UDP ports** on `127.0.0.1`, only while it runs:
  `tools/round_check.sh` uses 47930 by default, overridable with `PORT`. It
  starts no proxy. Logs go to a temp folder, or to `OUT` if set.
- **`reports/`** is written by gdUnit4 inside the project folder, and is
  gitignored. `rm -rf reports` clears it.
- **No packages were installed** with apt, snap, flatpak or pip.
- **The game's `user://` folder** (`~/.local/share/QuickscopeJousting/`, from
  `config/use_custom_user_dir`) **now exists, as of M8.** It is the first thing
  this project writes outside the repo. It holds `progression.json` - the camo
  choices and the nine stat counters - plus `progression.json.bak`, the previous
  save kept so an interrupted write is recoverable, and possibly
  `progression.json.corrupt` if a save was ever moved aside as unreadable. A few
  hundred bytes in total, and nothing else is stored there.
  `rm -rf ~/.local/share/QuickscopeJousting` clears it, which resets the paint
  and the record and nothing else - the game treats a missing file as a first
  run, not as an error.
  The unit tests write to `user://tests/` and delete what they write;
  `rm -rf ~/.local/share/QuickscopeJousting/tests` clears any leftovers.
  `--stats-path=PATH` puts the save somewhere else entirely, which is what
  `tools/armory_check.sh` uses so a check never plays into the real record.
- **`/tmp/quickscope-shots/`** is where `tools/screenshot.sh` writes its PNGs by
  default (M4). Outside the repo and outside `user://`; `rm -rf
  /tmp/quickscope-shots` clears it, and `OUT=` puts them somewhere else.
- **M5's team test binds UDP ports** on `127.0.0.1`, only while it runs:
  `tools/team_check.sh` uses 47970 by default, overridable with `PORT`. It runs
  **four** Godot processes rather than two, which is the one way this check is
  heavier on the machine than its predecessors; all four exit when it finishes.
  Logs go to a temp folder, or to `OUT` if set.
- **M6's split test binds UDP ports** on `127.0.0.1`, only while it runs:
  `tools/split_check.sh` uses 47975 by default, overridable with `PORT`. Three
  Godot processes rather than four. Logs go to a temp folder, or to `OUT` if
  set.
- **M6's profiler turns vsync off** for the process it runs in
  (`--profile=SECONDS`), so that it measures the frame rather than the monitor.
  It is a window flag on that one process and nothing system-wide; closing the
  game restores whatever the compositor was doing. Nothing is written to disk -
  the report goes to stdout.
- **Two new input actions** in `project.godot`: `local_join` (P) and
  `seat_cycle` (Tab, or the pad's D-pad right). Inside the project file, not in
  any system-wide input configuration.
- **M9 changed nothing outside the repo.** The succession roster holds addresses
  the host observed through ENet and lives in memory for the length of a session;
  nothing is written anywhere, and no port is opened until a peer is actually
  elected. A successor listens on the port the session was already using, so a
  LAN game needs no second port - `--migrate-port` exists only because this
  project's checks run several peers on one machine and they cannot all listen on
  the same one. `tools/migration_check.sh` binds UDP ports on `127.0.0.1` only
  while it runs: 47996 upward by default, overridable with `PORT`, plus one
  listen port per peer for the handover. It sends SIGKILL to Godot processes it
  started itself and to nothing else, and writes its logs to a temp folder, or to
  `OUT` if set, like every other check.
- **M8's only change outside the repo is the save file**, described above.
  `tools/armory_check.sh` binds UDP ports on `127.0.0.1` only while it runs:
  47986 upward by default, overridable with `PORT`, one port per run. Its logs
  and its save files go to a temp folder, or to `OUT` if set, so it writes
  nothing to `user://` and nothing to the repo. The camo shader is compiled into
  the process like every other shader; no shader cache is written outside
  `.godot/`. One new keyboard binding, `A` for the armory on the boot screen, is
  handled in `Boot._unhandled_key_input` rather than added to
  `project.godot`'s input map - so it is not a project setting and there is
  nothing to undo.

- **M7 changed nothing outside the repo.** The bots are nodes the host adds to
  riders nobody is sitting in; the practice dummies are derived from
  `ArenaLayout` and exist only while the rules ask for them. `tools/bot_check.sh`
  writes its logs to a temp folder, or to `OUT` if set, like every other check.
  No new input actions, no new project settings, nothing written outside the
  working tree.

- **M11 changed nothing outside the repo.** The art it downloaded is vendored
  into `resources/art/` and committed; nothing was unpacked anywhere else and
  nothing was installed. The sounds are generated into `resources/audio/` by
  `tools/gen_audio.py`, which writes only where it is pointed and touches no
  system path.

  The **audio buses are built inside the process**, by `AudioMixer`, at the
  moment an arena comes up: eleven of them under Master, created with
  `AudioServer.add_bus` and gone when the process ends. Nothing is written to a
  bus layout resource, no project audio setting was changed, and the system
  mixer is never touched - `--volume` and `--mute` set this game's own Master
  bus and nothing else. A machine with no window builds no buses at all.

  `tools/pageant_check.sh` opens one UDP port on `127.0.0.1` per run (47990 by
  way of `NetTransport.DEFAULT_PORT + 80`) for the length of that run, writes
  its logs to a temp folder or to `OUT` if set, and regenerates the sounds into
  that same temp folder rather than over the committed ones. Two new command
  line flags - `--volume`/`--mute` and `--greybox` - are read from
  `OS.get_cmdline_user_args()` and are not project settings, so there is nothing
  to undo.

- **v0.11.2 changed nothing on the system.** The input fix is a change to how
  this game reads its own bindings, not to any binding outside it: no `.XKB` or
  desktop keymap was touched, and `tests/client/input_edge_test.gd` synthesises
  events inside the test process with `Input.parse_input_event` rather than
  driving the real display server. One new command line flag - `--free-ammo` -
  is read from `OS.get_cmdline_user_args()` and is not a project setting, so
  there is nothing to undo. `config/version` moved from 0.11.1 to 0.11.2.

## M12 (v0.12.0)

No system changes. The generated combatants are built by `tools/gen_art.gd`
through the pinned Godot already in `.tools/`, and committed as text resources
in the repository. Nothing was installed, downloaded or configured outside the
project directory, so there is nothing here to reverse.

- **v0.12.1 changed nothing on the system.** Requiring the player to unscope to
  cycle the bolt is a change to this game's own simulation: no new command line
  flag, no project setting, no new input binding, and no sound regenerated -
  the bolt and chamber cues were already on disk and `tools/gen_audio.py` was
  not run. The harnesses it re-timed open the same `127.0.0.1` UDP ports for
  the length of a run that they always did. `config/version` moved from 0.12.0
  to 0.12.1.

## M13 (v0.13.0)

No system changes. The generated ground is built by the same
`tools/gen_art.gd` through the same pinned Godot already in `.tools/`, and
committed as text resources in the repository. Two new harnesses -
`tools/ground_check.sh` and `tools/ground_shots.sh` - run that same binary;
neither opens a socket, and the shots tool opens a window to render into and
writes PNGs to `/tmp` (overridable with `OUT`), which is what
`tools/forge_shots.sh` and `tools/screenshot.sh` have always done.

**Files were deleted rather than added**, and that is the only thing here worth
noting: `resources/art/horse/`, `resources/art/knight/`, `resources/art/castle/`
and `resources/art/licenses/` are gone from the working tree. They are in git
history, so `git checkout 49b4342 -- resources/art` brings them back. Nothing
was installed, uninstalled or configured outside the project directory.
`config/version` moved from 0.12.1 to 0.13.0.

## v0.13.1

**Nothing outside the project directory changed.** No package was installed or
removed, and no system setting was touched.

Two things are worth writing down anyway, because both are state this version
creates on the machine rather than in the repository:

- **`user://settings.json`** is new - the mouse and stick sensitivity, the
  volume and the hip field of view. On Linux that is
  `~/.local/share/godot/app_userdata/QuickscopeJousting/settings.json`, beside
  the progression save it is modelled on. Deleting it puts every setting back
  to the value the game had before there was a screen to change it on; the game
  writes a fresh one the next time a slider moves. A `.bak` and, if the file
  ever failed to parse, a `.corrupt` may sit beside it.
- **The pad's Start button no longer readies a chair** - it opens the pause
  menu. A is still the pad's ready button, and so is anything at all while
  exactly one chair at this machine is waiting. To put it back, add
  `JOY_BUTTON_START` (button 6) to `match_ready` in `project.godot` and take
  `pause_menu`'s Escape-and-Start binding out with it.

`config/version` moved from 0.13.0 to 0.13.1.

- **v0.13.2 changed nothing outside the project folder**, and makes one of the
  entries above less likely to bite. Every check script in `tools/` now traps
  `EXIT INT TERM` and kills its own children, so an interrupted run no longer
  leaves headless Godot processes holding the UDP ports listed above - which is
  what used to make the *next* run fail for an unrelated-looking reason. Two
  scripts had a trap before this and it killed only the `net_sim.py` proxy.
  Nothing else about the ports, the `user://` folder or the scratch paths has
  changed.

- **v0.13.3 changed nothing outside the project folder.** It wires up four
  sounds that were already in the build and adds a fifth, all generated by
  `tools/gen_audio.py` into `resources/audio/`, which is inside the repository.
  No new port is bound, no `user://` file gains a field, and nothing was
  installed. The one thing worth knowing is inside the game rather than outside
  it: `AudioMixer` is now `PROCESS_MODE_ALWAYS`, so a menu can be heard over an
  offline pause. Its delayed cues still wait for the match - see `_process` -
  so a frozen arena stays silent.

`config/version` moved from 0.13.2 to 0.13.3.

## v0.13.6

Two rows above are new: the pip cache, and the status the game now sends to
the local Discord app. Everything else this version added lives inside the
project folder and is listed in `INSTALLED_SOFTWARE.md`.

- **Read from elsewhere, and left unchanged:** `~/Downloads/DiscordSocialSdk-1.10.19337.zip`
  (four files extracted from it), `~/Projects/nOSS/native/thirdparty/godot-cpp`
  (cloned from) and `~/Projects/nOSS/.tools/llvm-mingw` (copied from).
- **The Windows export was run under Wine in a throwaway prefix** in the
  session's scratch folder, not `~/.wine`, with `mscoree` and `mshtml` disabled,
  as before. The prefix was deleted afterwards. A `wineserver` belonging to a
  different Wine (a Star Citizen runner) was running at the time and was not
  touched.
- **The windowed test runs during this session put short-lived statuses on the
  developer's Discord profile** - "In the lobby", "Practice 1v1 · Knight bots",
  "Online 1v1" - each taken down when the run quit. The headless checks never
  publish: `tools/discord_check.sh` makes and drops a client without sending
  anything, and `tools/perf_check.sh` passes `--no-discord`.
- **Two new command line flags** - `--no-discord` and `--discord-log` - read from
  `OS.get_cmdline_user_args()`, not project settings.
- `project.godot` gains a `Discord` autoload and `config/icon`; the Windows
  export preset gains `application/icon`. Both are inside the project.

`config/version` moved from 0.13.5 to 0.13.6.

## M17 (v0.17.0)

No system changes. Nothing was installed and nothing outside the project folder
was written, apart from these, which are not system changes:

- **A git worktree of v0.16.3** in the session's scratch folder, for the
  suite's A/B, with `.tools` and `native/bin` symlinked into it from this tree.
  It is removed with `git worktree remove` once the A/B is done.
- **New UDP ports, on `127.0.0.1` and only while they run:** `tools/world_check.sh`
  hosts and joins on 47960 for its two-peer section.
- **New command line flags** - `--landscape`, `--terrain`, `--weather`, `--time`,
  `--world-seed` and `--world-log` - read from `OS.get_cmdline_user_args()`, not
  project settings.
- **One windowed run put a status on the developer's Discord profile** for
  about a minute ("Practice 1v1 · Knight bots"): `tools/screenshot.sh`, which
  never passed `--no-discord`. It does now, as `tools/perf_check.sh`,
  `tools/menu_shots.sh`, `tools/world_check.sh` and `tools/world_shots.sh` do.

`config/version` moved from 0.16.3 to 0.17.0.

## v0.18.1: the Steam Deck

`tools/deck_check.sh` measures the game on a Steam Deck over SSH (here
`deck@192.168.1.90`, an LCD Deck on SteamOS 3.9.5). Nothing on this machine
changed. On the Deck:

| Change | Created by | Reverse with |
|---|---|---|
| `~/QuickscopeJousting/` (~90 MB): the Linux export, the launcher `Quickscope Jousting`, `arm.sh`, `telemetry.sh`, `shortcut.py`, and `perf/` (each arm's log and telemetry, and a throwaway settings and record file) | deck_check's copy step | `rm -rf ~/QuickscopeJousting` |
| A non-Steam entry in the Deck's library, "Quickscope Jousting" (appid 4190131133). Steam created `~/.local/share/Steam/userdata/<account>/config/shortcuts.vdf` for it, which did not exist before | deck_check, once, through `steam://addnonsteamgame` | In Game Mode, the entry's ⚙ › Manage › Remove non-Steam game from your library. Leave `shortcuts.vdf` alone: Steam owns it |
| Steam's shader cache for that entry, `~/.local/share/Steam/steamapps/shadercache/4190131133/` (~12 MB) | Steam, the first time it launched the entry | `rm -rf` it, after removing the entry |
| The game's user folder, `~/.local/share/QuickscopeJousting/` (logs and Godot's shader cache, ~4 MB). The arms keep their settings and record in `~/QuickscopeJousting/perf/`; a save appears here only if somebody plays the entry | The game | `rm -rf ~/.local/share/QuickscopeJousting` |
| gamescope's frame limit (`GAMESCOPE_FPS_LIMIT` on the root window) is held at 0 or 60 while each arm runs, and put back to what it was after every arm, however the run ends | `tools/deck/arm.sh` | Nothing to reverse. Should a run die too hard for its cleanup to run, launching and closing any game resets it, as does a reboot |

Not system changes:

- **No root and nothing installed.** It uses the Deck's own `rsync`, `python3`,
  `xprop` and `steam`, and the SSH key that was already on the Deck. This
  machine's `known_hosts` already had it.
- **The headroom arms run with `DISABLE_GAMESCOPE_WSI=1`**, in the game's
  process only: Game Mode paces a game through that layer even with the frame
  limit off, so the frame's real cost cannot be seen through it. The shipped
  arms keep it.
- **New command line flags** - `--quality`, `--weather-fx`, `--torch-shadows`
  and `--profile-shipped` - read from `OS.get_cmdline_user_args()` and never
  saved.

`config/version` moved from 0.18.0 to 0.18.1.

## v0.18.4: Discord on older Linux

No system changes. Everything this version added is inside the project folder:

- **Godot's Linux SDK** in `.tools/linux-sdk/` (see `INSTALLED_SOFTWARE.md`).
  Its `relocate-sdk.sh` rewrites paths in text files inside that folder and
  nowhere else. The download goes through a `mktemp -d` folder that
  `tools/setup_native.sh` deletes on exit.
- **`tools/discord_check.sh` runs Godot under the SDK's glibc 2.28.** Started
  by that loader, Godot misses the `._sc_` beside its binary, so it would make
  its user folders in `~/.local/share` and `~/.config`, and the SDK's
  fontconfig would write caches to `~/.cache/fontconfig`. For that one run the
  check points `XDG_DATA_HOME`, `XDG_CONFIG_HOME` and `XDG_CACHE_HOME` into its
  own temp folder. Checked after the runs here: nothing new in `~/.config/godot`,
  `~/.cache/godot`, `~/.local/share/godot` or `~/.local/share/QuickscopeJousting`.
- **One windowed run put a status on the developer's Discord profile** for
  about seven seconds ("In the main menu"), to confirm Discord still takes
  one from the new build. Every other run was headless or `--no-discord`.

`config/version` moved from 0.18.3 to 0.18.4.

## v0.23.0: Steam (M23)

The one change outside the project is the row above: the game starts Steam's API when it runs
as itself. Nothing else:

- **GodotSteam lives in `addons/godotsteam/`** (gitignored), fetched by `tools/setup_steam.sh`
  through a `mktemp -d` folder it deletes on exit. See `INSTALLED_SOFTWARE.md`.
- **`.secrets/`** (gitignored, mode 700) is in the project, for the user's Steam Web API key.
- **The checks never start real Steam.** Every check runs headless or in a harness scene, where
  Steam stays off; the Steam paths run on the stand-in (`--fake-steam`).
- **`tools/steam_live_check.sh` ran once** (2026-11-19, agreed at Start M23), headless: about 20
  seconds as "playing Spacewar", one Steam lobby opened and closed, one Web API ticket issued.
  Checked afterwards: nothing for app 480 was written under `~/.local/share/Steam` (no
  `appmanifest_480.acf`, no `userdata/*/480`). It ran a second time once the key was in place,
  the same 20 seconds, and sent the key and one ticket to `api.steampowered.com` - the key from
  the file on curl's stdin, never on a command line.
- **The v0.23.0 build was copied to the Deck** (2026-11-19, asked for), over the old one in
  `~/QuickscopeJousting/` as `tools/deck_check.sh` copies it, with GodotSteam's two libraries and
  its licence beside it. The library entry (appid 4190131133) was already there and is unchanged.
  One headless boot there to check it loads GodotSteam wrote a log to the Deck's
  `~/.local/share/QuickscopeJousting/logs/`, already listed above; settings and record went to a
  temp folder it removed. Played from the Deck's library, the game now starts Steam as app 480.
- **The stand-in binds UDP ports on `127.0.0.1`** while it runs: 48400-48699 (a host, by account)
  and 48700-48999 (a client). `tools/steam_check.sh`'s LAN arm uses 48460.
- **`tools/steam_check.sh` section 5 makes a git worktree** of HEAD in a `mktemp -d` folder and
  removes it on exit, with `git worktree remove --force`.
- **The Windows export was booted under Wine** in a throwaway prefix in the session's scratch
  folder, as before.

`config/version` moved from 0.22.2 to 0.23.0.

## v0.23.1

No system changes. The fixed build was copied to the Deck the same way as v0.23.0's (2026-11-19),
over it in `~/QuickscopeJousting/`, and booted there headless once to check it loads GodotSteam;
the library entry is unchanged.

`config/version` moved from 0.23.0 to 0.23.1.

## v0.24.0: the dedicated server (M24)

Docker was already installed and running here; this project changed none of its settings. What it
put in Docker, and what the checks do while they run:

- **Docker's image store** (outside the project, under Docker's own data folder) now holds the
  distroless base, `gcr.io/distroless/cc-debian12:nonroot`, and the images built from it,
  `qsj-server:<version>` and `qsj-server:latest`. Reverse with
  `docker rmi $(docker images -q qsj-server) gcr.io/distroless/cc-debian12:nonroot`. Each build
  also leaves Docker's build cache, which `docker builder prune` clears.
- **`DOCKER=1 tools/dedicated_check.sh` runs containers** named `qsj-check-*`, always with `--rm`,
  so none is left behind; its exit trap kills any still running. While one runs, Docker publishes
  its UDP port (47960 by default) on every interface of this machine and adds the firewall rules
  that takes, and takes them away when the container stops. The check also saves the image to a
  tar in its log folder for the cold-start measure and deletes it.
- **The dedicated server listens on UDP on every interface** while it runs, like a hosted match:
  47910 by default, 47960 in `tools/dedicated_check.sh`. Nothing is opened in a firewall and no
  port is forwarded.
- **`tools/report_sink.py` listens on TCP** while a check runs: 48991 on `127.0.0.1`, or on the
  Docker bridge's gateway address (`172.17.0.1` here) under `DOCKER=1`, so a container can reach it.
- **A dedicated server run from the project** (`--dedicated`) writes Godot's own log to the
  game's existing `~/.local/share/QuickscopeJousting/logs/`, as every run does. It opens neither
  the record nor the settings file. In a container, that log is inside the container and goes with
  it.
- **`export/server/`** (gitignored, like the rest of `export/`) holds the server export.
- **A git worktree of v0.23.1** in the session's scratch folder, for the A/B, with `.tools`,
  `native/bin` and `addons/godotsteam` symlinked into it from this tree. The links were removed
  and the worktree with `git worktree remove` once the A/B was done.

`config/version` moved from 0.23.1 to 0.24.0.

## v0.25.0: the service and Azure (M25)

M25 is the first milestone that changes things **outside this machine**: an Azure subscription, a
Microsoft Entra ID tenant and a GitHub account. Everything below is listed with how to take it away.
[docs/azure/BUILD.md](docs/azure/BUILD.md) has the whole teardown in order at its end.

### On Azure (subscription "Azure subscription 1", opened 2026-11-18)

| Change | Created by | Reverse with |
|---|---|---|
| 11 resource providers registered (`Microsoft.App`, `.ContainerInstance`, `.ContainerRegistry`, `.Sql`, `.KeyVault`, `.OperationalInsights`, `.Insights`, `.ManagedIdentity`, `.Storage`, `.PolicyInsights`, `.AlertsManagement`). Registering costs nothing | `tools/azure_bootstrap.sh` | `tools/az.sh provider unregister -n <namespace>`, once nothing uses it; or leave them |
| `rg-qsj-shared` (East US 2) with the Terraform state storage `stqsjtf4hnjfed5` (Standard LRS, keys off, versioned, container `tfstate`), and your **Storage Blob Data Contributor** role on it | `tools/azure_bootstrap.sh` | Last of all: `tools/az.sh group delete -n rg-qsj-shared --yes` |
| The **shared root**: registry `acrqsjfm2let` (Basic, ~$5 a month: the one fixed cost); resource groups `rg-qsj-{dev,prod}` and `rg-qsj-{dev,prod}-servers`; nine managed identities in `rg-qsj-shared` and their role assignments; two GitHub federated credentials; the cost workbook "QSJ costs" | `tools/azure_deploy.sh shared` (Terraform, `deploy/terraform/shared`) | `tools/tf.sh -chdir=deploy/terraform/shared destroy` (after both environments are gone) |
| **Azure Policy** at subscription scope: five custom definitions, the initiative `qsj-cost-guards` and its assignment. It **denies** anything outside East US 2 (Central US for SQL alone), 28 expensive resource types, and costly SKUs, **for anything made in this subscription, not only this project's** | the shared root | the same destroy; or `tools/az.sh policy assignment delete -n qsj-cost-guards` to lift just the denials |
| A **budget** `qsj-monthly` of $10 a month, emailing your Azure sign-in address at 50%, 80%, 100% and on forecast | the shared root | the same destroy |
| The **prod environment** in `rg-qsj-prod`: Log Analytics `log-qsj-prod-eus2`, Application Insights `appi-qsj-prod-eus2`, Key Vault `kv-qsj-prod-<suffix>` (the Steam Web API key and the token-signing key), SQL server `sql-qsj-prod-cus-<suffix>` in **Central US** with the free database `qsj`, the Container Apps environment `cae-qsj-prod-eus2`, the app `ca-qsj-prod-eus2`, and jobs `caj-qsj-prod-migrate` and `caj-qsj-prod-janitor` (every 15 minutes). Images `qsj-service:0.25.0` and `qsj-server:0.25.0` in the registry | `tools/azure_deploy.sh prod`, `tools/azure_secrets.sh prod` | `CONFIRM=prod tools/azure_destroy.sh prod`; images: `tools/az.sh acr repository delete -n acrqsjfm2let --repository qsj-service --yes` (and `qsj-server`) |
| **Game servers**: container groups `qsj-m-<id>` in `rg-qsj-<env>-servers`, made by the service for each match and removed by the janitor | the service | `tools/az.sh container list -g rg-qsj-prod-servers -o table`; `tools/azure_destroy.sh` deletes any left |
| Three throwaway container groups `qsj-region-probe*` in `rg-qsj-prod-servers` (Microsoft's hello-world image, a few seconds each), to learn whether Container Instances works in East US 2 and whether the policy lets 1 vCPU through and stops 3 | by hand, during the build | Already deleted |

**v0.26.1 (2026-11-20):** prod runs `qsj-service:0.26.1` and `qsj-server:0.26.1`; no schema change.
Roll back with Deploy prod for `v0.26.0`.

**M26 (2026-11-20):** prod ran `qsj-service:0.26.0` and `qsj-server:0.26.0` (both pushed to the
registry by the Deploy workflow), and its database has the `Ranked` migration (the `Ratings` table and
rating columns on match players). Roll back by running Deploy prod for `v0.25.0`; the schema change is
additive, so 0.25.0 runs on it. The queues are still closed on prod.

### In Microsoft Entra ID (tenant "Default Directory")

| Change | Created by | Reverse with |
|---|---|---|
| App registrations `qsj-dev-admin` and `qsj-prod-admin`, their service principals (assignment required), the **Admin** app role assigned to you, and the Azure CLI pre-authorised for their `admin.api` scope | the shared root | the shared root's destroy |
| Security groups `qsj-dev-sql-admins` and `qsj-prod-sql-admins` (you and each migrate identity) | the shared root | the same |

### On GitHub (account ShadowXCC)

| Change | Created by | Reverse with |
|---|---|---|
| The **private repository `ShadowXCC/quickscope-jousting`**, with the full history (152 commits at the first push, 2026-11-19). `TODO.md` was never pushed | `tools/gh.sh repo create`, `git push` | `tools/gh.sh repo delete ShadowXCC/quickscope-jousting --yes` (needs the `delete_repo` scope: `tools/gh.sh auth refresh -s delete_repo`) |
| Its **OIDC subject template** (repo, context, job workflow) and five **repository variables** (`AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_CLIENT_ID_CI`, `AZURE_CLIENT_ID_DEPLOY`, `TFSTATE_ACCOUNT`: ids, no secrets) | `tools/azure_github.sh` | Deleting the repository removes them; or `tools/gh.sh variable delete <name>` |
| **Actions runs** of `ci.yml` (about 2 minutes each, from the 2,000 free minutes a month for private repositories) | each push to `main` | Nothing to reverse; runs and their logs expire after 90 days |

### In this repository's `.git/config` (local, not global)

| Change | Reverse with |
|---|---|
| The remote `origin` → `https://github.com/ShadowXCC/quickscope-jousting.git` | `git remote remove origin` |
| A credential helper for github.com that asks `tools/gh.sh` for the token. Your global git config is untouched | `git config --local --unset-all credential.https://github.com.helper` |

### On this machine

| Change | Created by | Reverse with |
|---|---|---|
| **Docker images and build cache**: SQL Server 2022 (2.2 GB), `testcontainers/ryuk`, the .NET SDK and runtime bases, `qsj-service`; a Docker network `qsj-net` while Compose is up | `tools/compose.sh`, the integration tests, image builds | see `INSTALLED_SOFTWARE.md` (v0.25.0); `tools/compose.sh down` removes the network and containers |
| **M26:** `qsj-service:0.26.0` and `qsj-server:0.26.0` in Docker's storage; Compose's database now holds the `Ratings` table and the queue checks' throwaway accounts | `tools/queue_check.sh`, `tools/compose.sh` | `docker rmi qsj-service:0.26.0 qsj-server:0.26.0`; `tools/compose.sh down` drops the database with everything in it |
| **The GitHub CLI's token is in your desktop keyring** (GNOME Keyring, through the Secret Service), as `gh:github.com`, not in `.tools/gh-config/`: `gh` prefers the keyring when one is there. Encrypted, and safer than a file, but outside the project | `tools/gh.sh auth login` (scopes `repo`, `workflow`, `gist`, `read:org`) | `tools/gh.sh auth logout`, which removes it; or delete it in Seahorse (Passwords and Keys) |
| .NET refreshed its certificate-revocation cache in the **existing** `~/.dotnet/corefx/cryptography/crls/` (17 small `.crl` files, 13 of them written at 2026-11-19 13:00:07), before its home was moved into `.tools/` | the first `dotnet build` | Leave it: other .NET programs on this machine already use that cache, and it was there in September |

### Not system changes

- **The tools' sign-ins are in `.tools/`**: Azure CLI in `.tools/azure-config/`, registry logins in
  `.tools/docker-config/`, the GitHub CLI's settings in `.tools/gh-config/`. Nothing went to
  `~/.azure`, `~/.config/gh` or `~/.docker/config.json`. The exception is below.
- **The .NET SDK got a home of its own** (`.tools/dotnet-home`) after its first build wrote to
  `~/.dotnet` (above) and `~/.local/share/NuGet/` (created by that build, and deleted at once).
- **Firefox** ran headless for the admin page's pictures (`tools/admin_shots.py`) with a throwaway
  profile under `.tools/`, deleted after each run; your own profile was never opened.
- **Steam** ran as app 480 for the half minute of the live sign-in check (STEAM=1
  `tools/azure_check.sh`), as M23's proof did, showing "playing Spacewar".

## v0.26.0: casual and ranked (M26)

- **The v0.26.0 build was copied to the Deck** (2026-11-19, asked for), over the old one in
  `~/QuickscopeJousting/` as `tools/deck_check.sh` copies it; only the `.pck` changed. Booted there
  headless once (Steam and Discord off), which wrote a log to the Deck's
  `~/.local/share/QuickscopeJousting/logs/`, already listed above; settings and record went to a
  temp folder it removed. The library entry (appid 4190131133) is unchanged.

## v0.27.0: the Grand Tourney (M27)

- **`qsj-service:0.27.0` and `qsj-server:0.27.0`** in Docker's storage; Compose's database gained
  the `Grand` migration (`MatchPlayers.Placing`) and the grand checks' throwaway accounts and
  tourneys. Undo: `docker rmi qsj-service:0.27.0 qsj-server:0.27.0`; `tools/compose.sh down` drops the
  database with everything in it.
- **Your own save was written to, and repaired** (2026-11-20, 00:30-00:47). Five early smoke runs of
  a Grand Tourney rode on the command line through a test driver that ignored `--stats-path`, so its
  headless players (both as profile 1, "Player 1") wrote into
  `~/.local/share/QuickscopeJousting/progression.json`. Reading the server logs gave exactly what
  survived (each process rewrote the whole file, so the last writer of each run won): 8 matches
  against knights in the practice column (7 won, 14 rounds, 14 kills, 2 deaths, no headshots or
  no-scopes), the record against knights k009, k033, k085 and k096, and a Grand Tourney record. All of
  it was taken back out by hand; nothing else in the file was touched. The file as it was before the
  repair is kept beside it as **`progression.json.m27-smoke`** - delete it once you are happy, or
  copy it back over `progression.json` to undo the repair. The driver now never falls back to your
  save (`tests/online/grand_check.gd`).

## v0.28.0: 2v2 online (M28)

- **`qsj-service:0.28.0` and `qsj-server:0.28.0`** in Docker's storage; Compose's database gained the
  team checks' throwaway accounts, their matches and their 2v2 ratings (rows in `Ratings` with the
  ladder `ranked_2v2`). No migration. Undo: `docker rmi qsj-service:0.28.0 qsj-server:0.28.0`;
  `tools/compose.sh down` drops the database with everything in it.
- Nothing else: no package installed, and your own save was not touched (every check and picture
  run writes to its own temporary stats file).
- **The v0.28.0 build was copied to the Deck** (2026-11-20, asked for), over v0.26.0's in
  `~/QuickscopeJousting/` as `tools/deck_check.sh` copies it; only the `.pck` changed. Booted there
  headless once (Steam and Discord off), which wrote a log to the Deck's
  `~/.local/share/QuickscopeJousting/logs/`, already listed above; settings and record went to a
  temp folder it removed. The library entry (appid 4190131133) is unchanged.
