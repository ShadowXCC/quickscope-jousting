# Attribution

**Nothing in this build is downloaded.** Every model, every sound and every
texture in `resources/` is generated from numbers in this repository, by code in
this repository. There is nothing here to credit, licence, attribute or remove.

This file used to be a table of three CC0 packs. M13 deleted them.

| What | Where it comes from | What makes it |
|---|---|---|
| The horse and the rider | `resources/art/generated/figures/` | `tools/gen_art.gd`, from the hit volumes in `scripts/sim/hitboxes.gd` |
| The ground — trees, rocks, fencing, the lists, the towers, the pennants, the banner, the pavilions | `resources/art/generated/dressing/` | `tools/gen_art.gd`, from the placement numbers in `scripts/arena/arena_dressing.gd` and the sizes in `scripts/client/dressing_spec.gd` |
| The rifle and the second's plate | built at run time | `scripts/client/kit_art.gd`, from `SHIELD_HALF` and the muzzle a tracer leaves |
| The camo patterns | `resources/camos/*.tres` | procedural `NoiseTexture2D`, generated at load |
| All 23 sounds | `resources/audio/` | `tools/gen_audio.py`, Python standard library only |

Two of those regenerate byte for byte from their generator and are checked to:
`tools/forge_check.sh` for the models and `tools/pageant_check.sh` for the
sounds. A generated asset that cannot be regenerated is a binary blob with a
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
