# Installed packages / software

Things added for this project that you may want to remove later.

## System packages (apt / snap / flatpak / pip)

**None.** Everything below lives inside the project folder.

Already on the system and used, but **not** installed by this project: Docker 29.9.3 (from M24,
for the dedicated server's image),
`wine` 10.0 (used to run the Windows export), `curl`, `unzip`, `python3`, `git`,
and `objdump` (binutils), which `tools/glibc_floor.sh` reads libraries with
from v0.18.4. `g++` built the Linux half of `qsj_native` from v0.13.6 until
v0.18.4, which handed it to Godot's Linux SDK (below); nothing uses it now.

## Downloaded / vendored into the project

| What | Where | Why | Remove with |
|---|---|---|---|
| Godot 4.7.2-stable, Linux x86_64 (~140 MB) | `.tools/godot/` (gitignored) | Engine and editor. Self-contained mode (`._sc_`), so editor settings and caches stay in `.tools/godot/editor_data/` instead of `~/.config/godot`. | `rm -rf .tools/` |
| Godot 4.7.2 export templates, Linux + Windows x86_64 only (~344 MB of a 1.2 GB download) | `.tools/godot/editor_data/export_templates/4.7.2.stable/` (gitignored) | Exporting builds (`tools/export.sh`) | `rm -rf .tools/godot/editor_data/export_templates` |
| netfox 1.35.3 (~470 KB, GDScript only, no native code) | `addons/netfox/`, `addons/netfox.internals/` (committed) | Tick loop, clock sync, client-side prediction, remote interpolation. See the M0 spike result in `docs/DESIGN.md`. | `rm -rf addons/netfox addons/netfox.internals`, drop the `[autoload]` and `[netfox]` entries plus `[editor_plugins]` from `project.godot`, and delete `tests/spike/` |
| godot-cpp 10.0.0-stable (~604 MB once built, mostly its generated bindings) | `native/thirdparty/godot-cpp` (git submodule; the build output inside it is ignored by its own `.gitignore`) | C++ bindings for `qsj_native`, the Discord Rich Presence extension (v0.13.6). **Cloned from the copy in `~/Projects/nOSS`**, not downloaded; `.gitmodules` points at GitHub so a fresh checkout can fetch it. | `git submodule deinit -f native/thirdparty/godot-cpp && git rm native/thirdparty/godot-cpp && rm -rf .git/modules/native` |
| SCons 4.11.1 (~4 MB, pure Python) | `.venv/` (gitignored) | Builds `qsj_native`. **Downloaded from PyPI with pip into the venv** - the only new download v0.13.6 made. Nothing was installed system-wide. | `rm -rf .venv` |
| LLVM MinGW 20261006, UCRT (~618 MB) | `.tools/llvm-mingw/` (gitignored) | Cross-compiling `qsj_native` for Windows. **Copied from `~/Projects/nOSS/.tools/llvm-mingw`**, not downloaded; `tools/setup_native.sh` fetches the same pinned, checksummed release on a machine without it. | `rm -rf .tools/llvm-mingw` |
| Godot's Linux SDK `godot-2023.08.x-4`, x86_64 (123 MB download, ~420 MB unpacked) | `.tools/linux-sdk/` (gitignored) | Builds the Linux `qsj_native` (v0.18.4): GCC 13.2 with a glibc 2.28 sysroot, the toolchain Godot's own Linux builds come from, so the extension loads wherever Godot does. `tools/discord_check.sh` also runs Godot under its glibc 2.28 to prove it. **Downloaded** from github.com/godotengine/buildroot by `tools/setup_native.sh`. Upstream publishes no checksum, so the pinned sha256 is that of the copy first downloaded here. | `rm -rf .tools/linux-sdk`. Linux builds of `qsj_native` then stop and ask for `tools/setup_native.sh`, on purpose |
| Discord Social SDK 1.10.19337, four files (~24 MB) | `.tools/discord_social_sdk/` (gitignored); `tools/setup_native.sh` copies the two runtime libraries into `native/bin/` (also gitignored) | Discord Rich Presence. Loaded at runtime, so the build never needs it and the game runs without it. **Extracted from `~/Downloads/DiscordSocialSdk-1.10.19337.zip`** - the zip nOSS used, left where it was - taking only `include/cdiscord.h`, the Linux `.so`, the Windows `.dll` and `License-Notices.txt` out of its 781 MB. | `rm -rf .tools/discord_social_sdk native/bin/*discord_partner_sdk*` |
| GodotSteam 4.24 GDExtension (MIT), with the Steamworks SDK 1.65 runtime libraries `libsteam_api.so` and `steam_api64.dll` (Valve's Steamworks SDK Access Agreement); ~27 MB download, 18 MB kept | `addons/godotsteam/` (gitignored) | Steam for Open Field: invites, lobby codes, Steam's relay, Steam names (M23). **Downloaded** from codeberg.org/godotsteam by `tools/setup_steam.sh`, Linux and Windows x86_64 only, the editor updater left out. Codeberg publishes no checksum, so the pinned sha256 is that of the copy first downloaded here (2026-11-18). Without it the game runs with Steam off. Also fetched once into the session scratch folder to read its contents before pinning it | `rm -rf addons/godotsteam`; the game then runs with Steam off and Open Field on LAN & IP |
| gdUnit4 6.2.2 (~2.9 MB, GDScript only) | `addons/gdUnit4/` (committed) | Unit tests for the pure logic (`tests/sim/`). Copied from the user's nOSS project, which already pins this version, rather than downloaded, so the two projects stay on the same one. Excluded from exports via `export_presets.cfg`. | `rm -rf addons/gdUnit4`, drop it from `project.godot` `[editor_plugins]` and from the export presets' `exclude_filter`, and delete `tests/sim/` |

Both Godot downloads were verified against the published `SHA512-SUMS.txt`
before being unpacked. `tools/setup_dev.sh` re-fetches and re-verifies them on a
fresh checkout, so none of it needs to be committed.

Nothing was downloaded for M1: netfox was already in, and gdUnit4 was copied
from `~/Projects/nOSS`, which had it at 6.2.2 already.

Nothing was downloaded for M2 either. The rifle, the scope and the
lag-compensated hitscan are all GDScript and one `.gdshader` written in this
repo; the hit tests are analytic maths rather than a physics or collision
library, so there was nothing to add.

Nothing was downloaded for M3. The round flow, the ammunition economy, the
damage model and the turnaround are all GDScript written in this repo, and the
new test harness (`tools/round_check.sh`) runs the two Godot processes that were
already being used by the M1 and M2 checks.

`tools/net_sim.py` is also taken from nOSS (its `tools/net_sim.py`). Standard
library Python only, no dependency to install.

**M11 is the only milestone that has ever downloaded anything since M0**, and
it downloaded art: three CC0 1.0 packs vendored into `resources/art/` and
committed - Quaternius's animated horse (1.1 MB) and knight (2.1 MB), and 11 of
Kenney's Castle Kit 2.0 models with one texture (0.2 MB).

**All three were deleted in M13, and there is nothing left to remove.** M12
replaced the two figure packs with generated models and M13 replaced the
dressing, so `resources/art/` now holds only `generated/` - 19 `.tres` files,
208 KB, every one of them written by `tools/gen_art.gd` from numbers in this
repository. `resources/art/licenses/` went with them. The packs are in git
history and nowhere else; `ATTRIBUTION.md` records what they were and why they
are gone. `tools/ground_check.sh` fails the build if anything downloaded comes
back.

To take the art out altogether: `rm -rf resources/art` and delete
`scripts/client/{art_library,mount_art,rider_art,kit_art,figure_spec,dressing_spec}.gd`,
`scripts/arena/arena_dressing.gd`, `tools/gen_art.gd`,
`tools/pageant_report.*`, `tools/forge_*` and `tools/ground_*`. The game then
draws the greybox primitives it drew before M11, which are still in
`scenes/rider/*.tscn` - `--greybox` runs exactly that configuration, so the
result is a state the build can already be put into.

**M11 downloaded no sound, and no software was installed for it.** All 23 sounds
in `resources/audio/` are written by `tools/gen_audio.py` using nothing but the
Python standard library - `wave`, `struct`, `math`, `random`, `zlib`. Each is
seeded by its own name, so running the script again reproduces the committed
bytes exactly; `tools/pageant_check.sh` checks that it does. There is no sample
to licence, credit or remove: `rm -rf resources/audio` and the game is silent.
No audio library, no ffmpeg, no sox, no text-to-speech. Nothing was installed
with apt, snap, flatpak or pip.

**M12 and M13 added no software, and downloaded nothing.** The combatants and
the ground are both written by `tools/gen_art.gd`, which is GDScript in this
repository using nothing but Godot's own `ArrayMesh` - no modelling tool, no
mesh library, no importer, no asset pack. The output is 208 KB of text `.tres`
committed to the repository, and `tools/forge_check.sh` regenerates all 19 of
them and diffs the bytes. Nothing new was installed with apt, snap, flatpak or
pip; three packs were **removed** (see above).

Build output, safe to delete any time: `export/`, `.godot/`, and from v0.13.6
`native/bin/` and `native/build/` (re-run `tools/setup_native.sh` to get them
back, which also re-copies Discord's library).

**M5 added no software.** Two riders to a horse, the spyglass, the plate and the
four-process team check are all GDScript written in this repo, and
`tools/team_check.sh` runs four of the same Godot processes the M1-M4 checks
already ran. Nothing new was installed with apt, snap, flatpak or pip.

**M6 added no software.** The splitscreen views, the per-device input, the
frame profiler and the three-process split check are all GDScript written in
this repo. `tools/split_check.sh` runs three of the same Godot processes the
M1-M5 checks already ran - one fewer than M5, because two of the four chairs are
two players in one process. Nothing new was installed with apt, snap, flatpak or
pip.

**M9 added no software.** Host migration is GDScript written in this repo -
`scripts/net/host_migration.gd` and the snapshot that was already there. It uses
the same ENet that has carried every match since M1, with its per-peer timeouts
tightened from inside the game rather than by any system setting.
`tools/migration_check.sh` runs up to four of the same Godot processes the
earlier checks ran, and **kills one of them with SIGKILL** in every run - which
is the point, and is why its logs show processes dying. Nothing new was
installed with apt, snap, flatpak or pip.

**M8 added no software, and deliberately downloaded no textures.** The camo
patterns are procedural `NoiseTexture2D` resources generated at load inside each
`resources/camos/*.tres`, so there is no image file to licence, attribute or
remove - which also means the whole cosmetic layer travels as two ids. The
shader, the progression store, the armory screen and `tools/armory_check.sh` are
GDScript and one `.gdshader` written in this repo; the check runs the same Godot
processes every check since M1 has run, one at a time for the solo runs and two
for the paired ones. Nothing new was installed with apt, snap, flatpak or pip.

**M7 added no software.** The bots, the tier table, the standing dummies and the
bot check are all GDScript written in this repo. `tools/bot_check.sh` runs the
same Godot processes every check since M1 has run - mostly one at a time, since
practice is a lone host, and two for the paired 2v2 at the end. Nothing new was
installed with apt, snap, flatpak or pip.

**v0.11.2 added no software.** The input edge fix, the any-key ready floor, the
reticle alignment and the free-ammunition rule are GDScript and one `.gdshader`
edit in this repo. `tests/client/input_edge_test.gd` presses keys through
Godot's own `Input` singleton - no automation tool, no virtual input device, no
`xdotool`. Nothing new was installed with apt, snap, flatpak or pip.

**v0.13.1 added no software.** The pause menu, the settings file and
`tools/pause_check.sh` are GDScript, one `.tscn` and one shell script in this
repo. The check's synthetic pad goes through Godot's own `Input` singleton -
no automation tool, no virtual input device, nothing new from apt, snap,
flatpak or pip.

**v0.13.2 added no software, and downloaded nothing.** It is a review pass: one
migration fault fixed, two input leaks closed, a hardcoded setting read from
where it lives, one check's margin stated, cleanup traps added to every check
script, and documentation corrected. All GDScript and shell in this repository.
One file was **deleted** - `scenes/rider/rider.tscn`, M1's single-scene rider,
which nothing had loaded since M5. Nothing was installed with apt, snap, flatpak
or pip.

**v0.13.3 added no software, and downloaded nothing.** It wires up `SNORT`,
`HIT_WOOD`, `UI_MOVE` and `UI_CONFIRM`, which M11 generated and nothing played,
and adds one new sound - `hit_stone` - for the tilt. That file is **generated**
by `tools/gen_audio.py` from standard-library Python already in this
repository, seeded by its own name, and `tools/pageant_check.sh` regenerates
all twenty-four byte for byte. There is no recording to licence, credit or
remove. One file was **added**: `resources/audio/hit_stone.wav` (3.9 KB) and
its `.import`. Nothing was installed with apt, snap, flatpak or pip.

**v0.13.6 is the first native code in this project, and it brought a
toolchain.** Discord Rich Presence needs Discord's C library, which GDScript
cannot call, so `qsj_native` - a C++ GDExtension ported from nOSS - loads it.
Four things came with it, all inside the project folder and all in the table
above: godot-cpp (cloned from nOSS), SCons (pip, into `.venv/`), LLVM MinGW
(copied from nOSS) and four files of the Discord Social SDK (extracted from the
zip in `~/Downloads`). **SCons is the only one that was downloaded.** Nothing was
installed with apt, snap or flatpak, and nothing was installed system-wide by
pip.

To take all of it out: `rm -rf .venv .tools/llvm-mingw .tools/discord_social_sdk
native/bin native/build`, `git submodule deinit -f native/thirdparty/godot-cpp`,
then delete `native/`, `scripts/client/discord.gd` and its `Discord` line in
`project.godot`'s `[autoload]`. Leaving the extension unbuilt is enough to turn
presence off: the game then prints three "can't open library" errors at start
and runs normally.

## v0.24.0: the dedicated server (M24)

**Docker was already on this machine** (Docker Engine 29.9.3, with its buildx and compose plugins,
and this account in the `docker` group). This project installed none of it and changed none of its
settings.

**One download: the server image's base**, `gcr.io/distroless/cc-debian12:nonroot` (about 37 MB
unpacked), pulled into Docker's own image store and pinned in `deploy/game-server/Dockerfile` by
its digest (`sha256:9dac0a79…`). It is glibc, libgcc and libstdc++ and nothing else.

**Built here, into the same store:** `qsj-server:<version>` and `qsj-server:latest`, by
`tools/server_image.sh` - the game's own dedicated-server export on that base. Nothing is pushed
anywhere; a registry is M25's.

`tools/mint_ticket.py` and `tools/report_sink.py` are standard-library Python, like
`tools/net_sim.py`. Nothing was installed with apt, snap, flatpak or pip.

To take it all out:

```
docker rmi $(docker images -q qsj-server) gcr.io/distroless/cc-debian12:nonroot
rm -rf export/server
```

Removing Docker itself is not this project's to do: it was here first.

## v0.18.1: the Steam Deck

**Nothing installed, on either machine.** `tools/deck_check.sh` uses `ssh` and
`rsync` here, and on the Deck only what SteamOS ships: `rsync`, `python3`,
`xprop` and `steam`. What it leaves on the Deck, and how to take it off, is in
`SYSTEM_CHANGES.md`.

## v0.18.4: Discord on older Linux

**One download: Godot's Linux SDK** (table above), 123 MB into
`.tools/linux-sdk/`. Nothing was installed with apt, snap, flatpak or pip,
and nothing system-wide. `tools/setup_native.sh` fetches it through a temp
folder it deletes on exit.

Built with this machine's `g++`, the extension asked for glibc 2.38, which
came from the C++ runtime linked into it rather than from this game's code.
Built with the SDK, it asks for 2.28, the same as Godot.

To take it out: `rm -rf .tools/linux-sdk`. Linux builds of `qsj_native` then
stop and ask for `tools/setup_native.sh`. That is deliberate: falling back to
the machine's `g++` is how the 2.38 build shipped. The game itself runs
without the extension.

## v0.26.0: Casual and Ranked Joust (M26)

| What | Where | Size | Why | Remove with |
|---|---|---|---|---|
| openskill 6.2.0, from PyPI into its own venv (pure Python, MIT) | `.tools/openskill-ref/` | 14 MB | The ratings' reference: `tools/openskill_ref.py` runs it to make the service's test vectors and to check `tools/queue_check.sh`'s ratings. Fetched by `ONLY=os tools/setup_cloud.sh` | `rm -rf .tools/openskill-ref` |

**Docker images** (in Docker's own storage, so also in `SYSTEM_CHANGES.md`): `qsj-service:0.26.0` and
`qsj-server:0.26.0`, built here for Compose and pushed to the registry by the deploy. Remove with
`docker rmi qsj-service:0.26.0 qsj-server:0.26.0`; older versions' tags go the same way.

## v0.25.0: the service and Azure (M25)

**Four tools, all pinned into `.tools/` (gitignored) by `tools/setup_cloud.sh`, each checked against
its publisher's checksum.** Nothing installed system-wide; no apt, snap or flatpak. The wrappers
(`tools/dotnet.sh`, `tools/tf.sh`, `tools/az.sh`, `tools/gh.sh`, through `tools/cloud_env.sh`) keep
each tool's sign-ins, caches and config in `.tools/` too.

| What | Where | Size | Why | Remove with |
|---|---|---|---|---|
| .NET SDK 10.0.404 (runtime 10.0.15, LTS) | `.tools/dotnet/` | 629 MB | Builds and tests the C# service | `rm -rf .tools/dotnet .tools/dotnet-home` |
| NuGet packages, pinned in `service/Directory.Packages.props` and locked (EF Core 10.0.15, Azure SDK, xunit.v3, Testcontainers, ...), and the local tool `dotnet-ef` 10.0.15 | `.tools/nuget/` (+ `.tools/xdg-data/NuGet`) | 1.4 GB | Restored from nuget.org by the SDK | `rm -rf .tools/nuget .tools/xdg-data` |
| Terraform 1.17.2, and its providers azurerm 5.14.0, azuread 3.10.0, azapi 2.14.0, random 3.9.1 (pinned, `.terraform.lock.hcl` committed) | `.tools/terraform/` (providers in its `plugin-cache/`) | 872 MB | The Azure infrastructure | `rm -rf .tools/terraform deploy/terraform/*/.terraform` |
| Azure CLI 2.93.0, from PyPI into its own venv (pip checks each wheel against the index's hashes) | `.tools/azure-cli/`; its sign-in in `.tools/azure-config/`; `.tools/bin/az` is a shim for Terraform | 748 MB | Signing in, the bootstrap, the scripts | `rm -rf .tools/azure-cli .tools/azure-config .tools/bin` |
| GitHub CLI 2.105.0 | `.tools/gh/`; its sign-in in `.tools/gh-config/` | 41 MB | The repository, Actions, Releases | `rm -rf .tools/gh .tools/gh-config .tools/xdg-state` |

**Docker images** (in Docker's own storage, so also listed in `SYSTEM_CHANGES.md`):

| Image | Size | Why |
|---|---|---|
| `mcr.microsoft.com/mssql/server:2022-CU28-ubuntu-22.04` | 2.2 GB | SQL Server for Compose and the integration tests |
| `testcontainers/ryuk:0.14.0` | 5 MB | Testcontainers' reaper, which removes its test containers |
| `mcr.microsoft.com/dotnet/sdk:10.0.404-noble-amd64` and `aspnet:10.0.15-noble-chiseled-extra-amd64` (pinned by digest) | in the build cache | The service image's two stages |
| `qsj-service:0.25.0` (and `:latest`, and its registry tag) | 356 MB | Built here |

To take M25's local tools out:

```
rm -rf .tools/dotnet .tools/dotnet-home .tools/nuget .tools/terraform .tools/azure-cli \
       .tools/azure-config .tools/gh .tools/gh-config .tools/docker-config .tools/bin .tools/xdg-*
rm -rf deploy/terraform/*/.terraform service/**/bin service/**/obj
tools/compose.sh down
docker rmi mcr.microsoft.com/mssql/server:2022-CU28-ubuntu-22.04 testcontainers/ryuk:0.14.0 \
       $(docker images -q qsj-service) $(docker images -q '*/qsj-service') $(docker images -q '*/qsj-server')
docker builder prune
```

Removing the sign-in folders signs this machine out of Azure and GitHub. The cloud side is in
`SYSTEM_CHANGES.md`.
