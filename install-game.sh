#!/usr/bin/env bash
#
# Run a Windows game installer in a throwaway Steam Proton prefix.
# The prefix is deleted afterwards; only what the installer wrote into
# GAMES_DIR stays.

set -euo pipefail

# ── Settings ────────────────────────────────────────────────────────────────

STEAM_ROOT="$HOME/.local/share/Steam"
PROTON_VERSION="GE-Proton11-16-x86_64"
GAMES_DIR="$HOME/Games"                    # must be inside $HOME (see Z: below)
CACHE_DIR="$HOME/.cache/proton-installers" # prefixes and the installer log

# Size of the installer window. "auto" follows the GNOME display scale, or
# force a DPI:  100%=96  125%=120  150%=144  175%=168  200%=192  250%=240
WINE_DPI="auto"

# ── Output ──────────────────────────────────────────────────────────────────

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    DIM=$'\e[2m' RED=$'\e[31m' GREEN=$'\e[32m' YELLOW=$'\e[33m' OFF=$'\e[0m'
else
    DIM="" RED="" GREEN="" YELLOW="" OFF=""
fi

row()  { printf '  %s%-10s%s %s\n' "$DIM" "$1" "$OFF" "$2"; }
step() { printf '%s›%s %s\n' "$DIM" "$OFF" "$*"; }
ok()   { printf '%s✓%s %s\n' "$GREEN" "$OFF" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$OFF" "$*" >&2; }
die()  { printf '%s✗%s %s\n' "$RED" "$OFF" "$*" >&2; exit 1; }

# /home/me/Games -> ~/Games
short() { printf '%s' "${1/#"$HOME"/\~}"; }

usage() {
    cat <<EOF
Usage: ${0##*/} <setup.exe> [game name]   run an installer
       ${0##*/} --check                   test the settings
       ${0##*/} --killall                 stop all installers, delete prefixes

The game name defaults to the folder that holds setup.exe.
Settings are at the top of $(short "$(realpath "$0")").
EOF
}

# ── Settings checks ─────────────────────────────────────────────────────────

# Valve runners live in steamapps/common, third-party builds (GE-Proton, Tkg)
# in compatibilitytools.d.
PROTON_BASES=("$STEAM_ROOT/steamapps/common" "$STEAM_ROOT/compatibilitytools.d")

# Sets PROTON and WINESERVER; both stay empty when PROTON_VERSION is not installed.
find_proton() {
    PROTON="" WINESERVER=""
    local base
    for base in "${PROTON_BASES[@]}"; do
        [ -x "$base/$PROTON_VERSION/proton" ] || continue
        PROTON="$base/$PROTON_VERSION/proton"
        WINESERVER="$base/$PROTON_VERSION/files/bin/wineserver"
        return
    done
}

installed_protons() {
    local base dir found=""
    for base in "${PROTON_BASES[@]}"; do
        for dir in "$base"/*/; do
            [ -x "${dir}proton" ] || continue
            printf '    %s\n' "$(basename "$dir")"
            found=yes
        done
    done
    [ -n "$found" ] || echo "    (none)"
}

# Prints the DPI to use. "auto" reads Xft.dpi, which GNOME keeps in sync with
# the display scale; Wine itself always starts at 96.
wine_dpi() {
    local dpi="$WINE_DPI"
    if [ "$dpi" = auto ]; then
        dpi="$(xrdb -query 2>/dev/null | awk '$1 == "Xft.dpi:" { print int($2); exit }' || true)"
        (( ${dpi:-0} >= 96 )) || dpi=96   # no xrdb, or nothing sensible in it
    fi
    printf '%s' "$dpi"
}

check_settings() {
    [ -d "$STEAM_ROOT" ] || die "STEAM_ROOT not found: $STEAM_ROOT"

    find_proton
    [ -n "$PROTON" ] ||
        die "PROTON_VERSION not found: $PROTON_VERSION"$'\n'"  Installed:"$'\n'"$(installed_protons)"
    [ -x "$WINESERVER" ] || die "wineserver not found: $WINESERVER"

    # The installer sees $HOME as Z:, so the games folder has to be under it.
    [[ "$GAMES_DIR" == "$HOME"/* ]] || die "GAMES_DIR must be inside $HOME: $GAMES_DIR"

    [[ "$WINE_DPI" == auto || "$WINE_DPI" =~ ^[0-9]+$ ]] ||
        die "WINE_DPI must be \"auto\" or a number: $WINE_DPI"
    local dpi
    dpi="$(wine_dpi)"
    (( dpi >= 96 && dpi <= 480 )) || die "WINE_DPI out of range (96-480): $dpi"
}

# ── --killall ───────────────────────────────────────────────────────────────

killall_installers() {
    find_proton
    local dir proc
    shopt -s nullglob

    if [ -n "$WINESERVER" ]; then
        for dir in "$CACHE_DIR"/pfx.*; do
            WINEPREFIX="$dir/pfx" "$WINESERVER" -k 2>/dev/null || true
        done
    fi

    # Wine children have Windows-style command lines, so match on the
    # environment (NUL-separated, hence -z) instead of pgrep -f.
    for proc in /proc/[0-9]*; do
        if grep -qzF "STEAM_COMPAT_DATA_PATH=$CACHE_DIR/pfx." "$proc/environ" 2>/dev/null; then
            kill -9 "${proc#/proc/}" 2>/dev/null || true
        fi
    done

    rm -rf "$CACHE_DIR"/pfx.*
    ok "Stopped all installers, cleaned $(short "$CACHE_DIR")"
}

# ── Install ─────────────────────────────────────────────────────────────────

proton()     { "$PROTON" run "$@" >>"$LOG" 2>&1; }
wineserver() { WINEPREFIX="$PFX" "$WINESERVER" "$@" 2>/dev/null; }

copy_to_clipboard() {
    [ -n "${WAYLAND_DISPLAY:-}" ] && command -v wl-copy >/dev/null &&
        wl-copy -- "$1" >/dev/null 2>&1
}

cleanup() {
    wineserver -k || true
    rm -rf "$STEAM_COMPAT_DATA_PATH"
    rmdir "$DEST" 2>/dev/null || true   # only goes away if nothing was installed
}

install_game() {
    [ -f "$1" ] || die "File not found: $1"
    check_settings

    local setup name win_dest reply rc=0
    setup="$(realpath "$1")"
    name="${2:-$(basename "$(dirname "$setup")")}"
    # The name becomes a Windows folder, so no characters Windows rejects.
    [[ -n "$name" && "$name" != .* && "$name" != *[/\\:\*\?\"\<\>\|]* ]] ||
        die "Not usable as a game name: '$name'"$'\n'"  Pass one: ${0##*/} $1 \"Game Name\""

    DEST="$GAMES_DIR/$name"
    win_dest="Z:\\${GAMES_DIR#"$HOME"/}\\$name"
    win_dest="${win_dest//\//\\}"
    LOG="$CACHE_DIR/install.log"

    echo
    row "Game"      "$name"
    row "Installer" "$(short "$setup")"
    row "Proton"    "$PROTON_VERSION, $(wine_dpi) dpi"
    row "Folder"    "$(short "$DEST")"
    echo
    read -rp "Proceed? [Y/n] " reply || reply=n
    if [[ "$reply" =~ ^[Nn] ]]; then exit 0; fi

    # Created up front: some installers reject a destination that does not exist.
    mkdir -p "$DEST" "$CACHE_DIR"
    : >"$LOG"

    STEAM_COMPAT_DATA_PATH="$(mktemp -d "$CACHE_DIR/pfx.XXXXXX")"
    STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_ROOT"
    export STEAM_COMPAT_DATA_PATH STEAM_COMPAT_CLIENT_INSTALL_PATH
    PFX="$STEAM_COMPAT_DATA_PATH/pfx"
    trap cleanup EXIT

    step "Creating prefix"
    proton wineboot.exe -u || true
    [ -d "$PFX/dosdevices" ] || die "Could not create the prefix, see $(short "$LOG")"

    proton reg add 'HKCU\Control Panel\Desktop' \
        /v LogPixels /t REG_DWORD /d "$(wine_dpi)" /f || warn "Could not set the DPI"

    # Point Z: at $HOME instead of Proton's default of /
    ln -sfn "$HOME" "$PFX/dosdevices/z:"

    if copy_to_clipboard "$win_dest"; then
        step "Running installer, install into $win_dest (copied, just paste)"
    else
        step "Running installer, install into $win_dest"
    fi
    proton "$setup" || rc=$?
    # Some installers hand over to a second process and return early.
    wineserver -w || true

    if [ -z "$(ls -A "$DEST")" ]; then
        die "Nothing was installed in $(short "$DEST") (installer exit code $rc), see $(short "$LOG")"
    fi
    [ "$rc" -eq 0 ] || warn "Installer exit code $rc, see $(short "$LOG")"
    ok "Installed in $(short "$DEST") ($(du -sh "$DEST" | cut -f1))"
}

# ── Main ────────────────────────────────────────────────────────────────────

case "${1:-}" in
    "")          usage >&2; exit 2 ;;
    -h|--help)   usage ;;
    --killall)   killall_installers ;;
    --check)
        check_settings
        row "Proton" "$(short "$PROTON")"
        row "Games"  "$(short "$GAMES_DIR")"
        row "Cache"  "$(short "$CACHE_DIR")"
        row "DPI"    "$(wine_dpi) ($WINE_DPI)"
        ok "Settings look good"
        ;;
    -*)          die "Unknown option: $1 (try --help)" ;;
    *)           install_game "$@" ;;
esac
