# Installed packages / software

Things added for this project that you may want to remove later.

## System packages (apt / snap / flatpak / pip)

**None.** Everything below lives inside the project folder.

Already on the system and used, but **not** installed by this project:
`wine` 10.0 (used to run the Windows export), `curl`, `unzip`, `python3`, `git`.

## Downloaded / vendored into the project

| What | Where | Why | Remove with |
|---|---|---|---|
| Godot 4.7.2-stable, Linux x86_64 (~140 MB) | `.tools/godot/` (gitignored) | Engine and editor. Self-contained mode (`._sc_`), so editor settings and caches stay in `.tools/godot/editor_data/` instead of `~/.config/godot`. | `rm -rf .tools/` |
| Godot 4.7.2 export templates, Linux + Windows x86_64 only (~344 MB of a 1.2 GB download) | `.tools/godot/editor_data/export_templates/4.7.2.stable/` (gitignored) | Exporting builds (`tools/export.sh`) | `rm -rf .tools/godot/editor_data/export_templates` |
| netfox 1.35.3 (~470 KB, GDScript only, no native code) | `addons/netfox/`, `addons/netfox.internals/` (committed) | Tick loop, clock sync, client-side prediction, remote interpolation. See the M0 spike result in `docs/DESIGN.md`. | `rm -rf addons/netfox addons/netfox.internals`, drop the `[autoload]` and `[netfox]` entries plus `[editor_plugins]` from `project.godot`, and delete `tests/spike/` |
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

**M11 is the first milestone that downloaded anything since M0**, and it
downloaded art. Three CC0 packs, vendored into `resources/art/` and committed:

| What | Where | Size | Why | Remove with |
|---|---|---|---|---|
| Quaternius's animated horse (1 of 7 animals) | `resources/art/horse/` | 1.1 MB | **Nothing loads it since M12** - the horse is generated. Kept until M13 removes all three packs together | `rm -rf resources/art/horse` |
| Quaternius's animated knight | `resources/art/knight/` | 2.1 MB | **Nothing loads it since M12** - the rider is generated. Kept until M13 | `rm -rf resources/art/knight` |
| Kenney's Castle Kit 2.0 (11 of 79 models + one texture) | `resources/art/castle/` | 0.2 MB | The banner, the fencing, the lists, the towers, the trees | `rm -rf resources/art/castle` |

All three are **CC0 1.0**, which requires no attribution at all; `ATTRIBUTION.md`
records where each came from anyway, and the packs' own licence files are kept
verbatim in `resources/art/licenses/`. Only the files the game draws were
vendored - 3.4 MB of the 16 MB that was downloaded. Nothing was modified: scale,
facing, pose and materials are all applied at run time from numbers in
`ArtLibrary`, `MountArt` and `RiderArt`, so the committed files are byte for
byte what the artists published.

To take the art back out: delete the three folders above and
`resources/art/licenses/`, drop `ATTRIBUTION.md`, and delete
`scripts/client/{art_library,mount_art,rider_art,bone_pose,kit_art}.gd`,
`scripts/arena/arena_dressing.gd` and `tools/pageant_report.*`. The game then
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

Build output, safe to delete any time: `export/`, `.godot/`.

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
