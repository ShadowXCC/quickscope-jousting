# System changes

Changes made outside this project directory, to be reversed later if wanted.

| Change | Created by | Reverse with |
|---|---|---|
| Nothing yet. | — | — |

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
  `config/use_custom_user_dir`) does not exist yet: nothing in M0 writes a save
  file. Once it does, `rm -rf ~/.local/share/QuickscopeJousting` clears it.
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
- **M7 changed nothing outside the repo.** The bots are nodes the host adds to
  riders nobody is sitting in; the practice dummies are derived from
  `ArenaLayout` and exist only while the rules ask for them. `tools/bot_check.sh`
  writes its logs to a temp folder, or to `OUT` if set, like every other check.
  No new input actions, no new project settings, nothing written outside the
  working tree.
