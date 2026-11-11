# Attribution

Every model in `resources/art/` was made by somebody else and released under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), which waives
copyright entirely: no credit is required to use any of it. This file exists
anyway, because knowing where a file came from is worth more than the licence
makes you promise.

Nothing here is modified. The models are vendored exactly as they were
downloaded; everything this project does to them - scale, facing, the pose, the
flat-shaded materials - is done at run time from numbers in `ArtLibrary`,
`MountArt` and `RiderArt`, so the file on disk and the file on the artist's
site are the same bytes.

| What | Where | By | Licence | Downloaded from |
|---|---|---|---|---|
| Horse (rigged, 6 animations) — **no longer loaded, M12** | `resources/art/horse/` | [Quaternius](https://quaternius.com) | CC0 1.0 | [OpenGameArt: LowPoly Animated Farm Animal Pack](https://opengameart.org/content/lowpoly-animated-farm-animal-pack) |
| Knight (rigged, 12 animations) — **no longer loaded, M12** | `resources/art/knight/` | [Quaternius](https://quaternius.com) | CC0 1.0 | [OpenGameArt: LowPoly Animated Knight](https://opengameart.org/content/lowpoly-animated-knight) |
| Castle Kit 2.0 (banner, pennant, wall, fence, tower, trees, rocks) | `resources/art/castle/` | [Kenney](https://kenney.nl) | CC0 1.0 | [OpenGameArt: Castle Kit](https://opengameart.org/content/castle-kit) |

**The two figure packs are no longer drawn (M12).** The horse and the rider are
generated from this repository's own numbers by `tools/gen_art.gd` and loaded from
`resources/art/generated/figures/`; nothing in `scripts/` or `tools/` names
`resources/art/horse/` or `resources/art/knight/` any more, and
`tools/forge_check.sh` greps for exactly that. The files stay on disk until M13
replaces the dressing and removes all three packs together, so this table still
describes what the repository holds rather than what the game draws.

The packs' own licence files are kept verbatim in `resources/art/licenses/`.
The knight archive ships without one; its CC0 terms are stated on the
OpenGameArt submission linked above.

Only the files this game actually draws were vendored - 11 of the Castle Kit's
79 models, one of the farm pack's seven animals - so `resources/art/` is about
3.4 MB rather than the 16 MB that was downloaded.

## What is not downloaded

The rifle, the second's plate, the camo patterns and every sound in the build
are generated from numbers in this repository: `KitArt`, the
`NoiseTexture2D`s inside `resources/camos/*.tres`, and `tools/gen_audio.py`.
They have no licence, no attribution and nothing to remove - see
`INSTALLED_SOFTWARE.md`.
