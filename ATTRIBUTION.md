# Attribution

**Nothing in this build is downloaded** apart from the code libraries listed at
the end. Every model, every sound, every texture and the logo in `resources/` is
generated from numbers in this repository, by code in this repository. There is
no art or sound here to credit, licence, attribute or remove.

This file used to be a table of three CC0 packs. M13 deleted them.

| What | Where it comes from | What makes it |
|---|---|---|
| The horse and the rider | `resources/art/generated/figures/` | `tools/gen_art.gd`, from the hit volumes in `scripts/sim/hitboxes.gd` |
| The ground — trees, rocks, fencing, the lists, the towers, the pennants, the banner, the pavilions | `resources/art/generated/dressing/` | `tools/gen_art.gd`, from the placement numbers in `scripts/arena/arena_dressing.gd` and the sizes in `scripts/client/dressing_spec.gd` |
| The rifle and the second's plate | built at run time | `scripts/client/kit_art.gd`, from `SHIELD_HALF` and the muzzle a tracer leaves |
| The camo patterns | `resources/camos/*.tres` | procedural `NoiseTexture2D`, generated at load |
| All 31 sounds, the menu music's two layers among them (M14) | `resources/audio/` | `tools/gen_audio.py`, Python standard library only |
| The menus' two pixel faces (M14) | `resources/ui/fonts/` | `tools/gen_font.gd`, from the glyph tables in `tools/fonts/` |
| The menus' frames, surfaces, hitmarkers and sparkles, the button glyphs and the wordmark (M14) | `resources/ui/art/` | `tools/gen_ui_art.gd`, drawn on the CPU from the house palette; the glyphs are generic shapes and letters, no platform's logo |
| The logo — the Discord picture, the window icon and the `.exe` icon | `resources/branding/logo.png` | `tools/gen_logo.gd`, drawn on the CPU from the lane colours in `scripts/client/mount_view.gd` and the stone and timber in `scripts/client/dressing_spec.gd` |

They regenerate byte for byte from their generators and are checked to:
`tools/forge_check.sh` for the models and the logo, `tools/pageant_check.sh`
for the sounds, and `tools/menu_check.sh` for the fonts, the menu art and the menu
sounds (M14). A generated asset that cannot be regenerated is a binary blob with a
story attached.

## What was removed, and where it went

M11 vendored three CC0 1.0 packs — Quaternius's animated horse and knight, and
11 models of Kenney's Castle Kit 2.0 — into `resources/art/`. M12 replaced the
two figure packs with generated ones and M13 replaced the dressing, so all three
were deleted in M13 along with their licence files. They are in this
repository's git history and nowhere else.

They are worth recording because they were worth having. The fit discipline the
whole art direction rests on was **learned** on them: M11 spent a milestone
trimming somebody else's proportions back to constants this repository already
held, which is what made it obvious that the constants could have drawn the
model in the first place.

## Why generated, rather than "we could not find any art"

`scripts/sim/hitboxes.gd` has said since M1 that the model and its constants
"move together or the game lies". Everything a player looks at is answerable to
a number here: a horse's neck is where a round is stopped, a plate's extent *is*
`SHIELD_HALF`, a fence panel is a metre long because the rail loop steps a
metre. A downloaded model has to be measured and trimmed back to those numbers
anyway. Starting from them skips the trimming — and makes every asset
re-tunable by editing a parameter rather than by finding a different artist.

See `INSTALLED_SOFTWARE.md` for what this project has ever downloaded, and
`docs/DESIGN.md` (M11-M13) for the decisions behind the look.

## Code from elsewhere that ships in the build

None of this is art or sound, and none of it is fetched at run time. Four of
them are compiled or copied in when the build is made; netfox is committed.

| What | Licence | Where it is |
|---|---|---|
| netfox 1.35.3 — the tick loop, clock sync, prediction and interpolation (since M1) | MIT, `addons/netfox/LICENSE` | `addons/netfox/`, committed |
| godot-cpp 10.0.0-stable — the C++ bindings `qsj_native` is built on (v0.13.6) | MIT, `native/thirdparty/godot-cpp/LICENSE.md` | compiled into `libqsj_native.*` |
| GodotSteam 4.24 — the Steamworks plug-in: identity, lobbies, invites and Steam's networking (M23) | MIT, `addons/godotsteam/license.md`, shipped beside it as `godotsteam_license.md` | `libgodotsteam.*` beside the game, fetched by `tools/setup_steam.sh`. Optional: without it Steam is off |
| Steamworks SDK 1.65 runtime — `libsteam_api.so` / `steam_api64.dll` (M23) | Valve's Steamworks SDK Access Agreement, which lets a game redistribute these two libraries | beside the game, from the GodotSteam download |
| Discord Social SDK 1.10.19337 — Rich Presence (v0.13.6) | Discord's own terms; its third-party notices ship beside it as `discord_social_sdk_notices.txt` | `libdiscord_partner_sdk.so` / `discord_partner_sdk.dll` beside the game. Optional: delete it and the game runs with presence off |

The Discord library is the only one that is not in this repository: it comes
from the Discord Developer Portal, which needs a login, so there is no URL to
pin a checksum against. `tools/setup_native.sh` copies it in from where it was
unpacked. See `INSTALLED_SOFTWARE.md`.
