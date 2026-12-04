# proton-install

Run a Windows game installer in a throwaway Steam Proton prefix. For DRM-free installers (GOG, old discs) you want on disk before adding them to Steam as a non-Steam game.

## Requirements

- Steam with a Proton runner
- `bash`
- Optional: `wl-clipboard` (copies the install path), `xrdb` (DPI detection)

## Setup

```sh
curl -O https://raw.githubusercontent.com/HydroshieldMKII/proton-install/main/install-game.sh
chmod +x install-game.sh
```

Set `PROTON_VERSION` at the top of the script, then validate:

```sh
./install-game.sh --check
```

A wrong version lists the installed runners.

## Usage

```sh
./install-game.sh path/to/setup.exe [game name]
./install-game.sh --killall
```

The game name defaults to the installer's parent folder. When the installer asks for a destination, paste the printed `Z:\...` path.

`--killall` stops running installers and deletes leftover prefixes.

## Configuration

| Variable | Notes |
| --- | --- |
| `STEAM_ROOT` | Flatpak Steam: `~/.var/app/com.valvesoftware.Steam/.local/share/Steam` |
| `PROTON_VERSION` | Runner directory name, exact |
| `GAMES_DIR` | Install destination. Must be inside `$HOME` |
| `CACHE_DIR` | Temporary prefixes and `install.log` |
| `WINE_DPI` | `auto`, or a fixed DPI (96 = 100%) |

## Tests

```sh
./install-game.test.sh
```

Runs against a stub Proton in a temporary home.
