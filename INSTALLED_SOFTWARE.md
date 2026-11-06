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

Both downloads were verified against Godot's published `SHA512-SUMS.txt` before
being unpacked. `tools/setup_dev.sh` re-fetches and re-verifies them on a fresh
checkout, so none of it needs to be committed.

Build output, safe to delete any time: `export/`, `.godot/`.
