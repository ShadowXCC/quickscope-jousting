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
- **No packages were installed** with apt, snap, flatpak or pip.
- **The game's `user://` folder** (`~/.local/share/QuickscopeJousting/`, from
  `config/use_custom_user_dir`) does not exist yet: nothing in M0 writes a save
  file. Once it does, `rm -rf ~/.local/share/QuickscopeJousting` clears it.
