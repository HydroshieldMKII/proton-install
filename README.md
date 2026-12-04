# proton-install

Run a Windows game installer in a throwaway Steam Proton prefix. Useful for DRM-free installers (GOG, old discs) that you want on disk before adding them to Steam as a non-Steam game.

The prefix is deleted when the installer closes. Only the game files stay, in `~/Games/<game name>`.

## Requirements

- Steam, with at least one Proton runner installed
- `bash`
- Optional: `wl-copy` (wl-clipboard) to get the install path on the clipboard, `xrdb` to match the installer window to your display scale

## Install

```sh
curl -O https://raw.githubusercontent.com/HydroshieldMKII/proton-install/main/install-game.sh
chmod +x install-game.sh
```

Set `PROTON_VERSION` at the top of the script, then test your settings:

```sh
./install-game.sh --check
```

```
  Proton     ~/.local/share/Steam/compatibilitytools.d/GE-Proton11-16-x86_64/proton
  Games      ~/Games
  Cache      ~/.cache/proton-installers
  DPI        192 (auto)
✓ Settings look good
```

If the Proton version is not installed, the error lists the ones that are. Use a printed name as `PROTON_VERSION`.

To get another version, install [Valve's Proton](https://github.com/ValveSoftware/Proton) from your Steam library with the type filter set to Tools, or unpack a third-party build like [GE-Proton](https://github.com/GloriousEggroll/proton-ge-custom/releases) into `compatibilitytools.d/`.

## Usage

```sh
./install-game.sh ~/Downloads/MyGame/setup.exe            # game name: MyGame
./install-game.sh ~/Downloads/setup.exe "My Game"         # game name given
./install-game.sh --check                                 # test the settings
./install-game.sh --killall                               # stop all installers, delete prefixes
```

The game name defaults to the folder that holds the installer. The script shows what it will do and waits for confirmation:

```
  Game       MyGame
  Installer  ~/Downloads/MyGame/setup.exe
  Proton     GE-Proton11-16-x86_64, 192 dpi
  Folder     ~/Games/MyGame

Proceed? [Y/n]
› Creating prefix
› Running installer, install into Z:\Games\MyGame (copied, just paste)
✓ Installed in ~/Games/MyGame (4.2G)
```

When the installer asks where to install, paste the `Z:\Games\MyGame` path. Inside the installer, `Z:` is your home folder.

If nothing ends up in the game folder, the script says so and exits with an error. Wine's output is kept in `~/.cache/proton-installers/install.log`.

## Configuration

Edit the variables at the top of the script:

| Variable | Default | Notes |
| --- | --- | --- |
| `STEAM_ROOT` | `$HOME/.local/share/Steam` | Steam's data directory. Flatpak Steam uses `~/.var/app/com.valvesoftware.Steam/.local/share/Steam`. |
| `PROTON_VERSION` | `GE-Proton11-16-x86_64` | Must match the runner's directory name exactly, spaces included. |
| `GAMES_DIR` | `$HOME/Games` | Where installed games land. Must be inside `$HOME`. |
| `CACHE_DIR` | `$HOME/.cache/proton-installers` | Holds the throwaway prefixes and the installer log. Prefixes are deleted when the script exits, or by `--killall` if anything survives. |
| `WINE_DPI` | `auto` | Installer window scaling. `auto` follows the desktop scale (`Xft.dpi`, which GNOME keeps up to date), or 96 if that cannot be read. Set a number to force one: 96 is 100%, 144 is 150%, 192 is 200%. |

## Tests

```sh
./install-game.test.sh
```

The tests run the script against a fake home folder with a stub Proton, so nothing real is launched or changed.
