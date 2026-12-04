#!/usr/bin/env bash
#
# Tests for install-game.sh. Runs it against a fake $HOME holding a fake
# Proton, so nothing real is launched or touched.
#
# Usage: ./install-game.test.sh

set -uo pipefail

SCRIPT="$(dirname "$(realpath "$0")")/install-game.sh"
VERSION="$(sed -n 's/^PROTON_VERSION="\(.*\)"/\1/p' "$SCRIPT")"
PASSED=0 FAILED=0
HOMES=()
trap 'rm -rf "${HOMES[@]}"' EXIT

# ── Fake environment ────────────────────────────────────────────────────────

# Builds a fresh fake home in $H: a Steam folder with a stub Proton, and an
# installer at $H/dl/Cool Game/setup.exe.
new_home() {
    H="$(mktemp -d)"
    HOMES+=("$H")
    local tool="$H/.local/share/Steam/compatibilitytools.d/$VERSION"
    mkdir -p "$tool/files/bin" "$H/dl/Cool Game" "$H/bin"
    touch "$H/dl/Cool Game/setup.exe"

    # The stub logs every call. "wineboot" creates the prefix; anything ending
    # in .exe is the installer, driven by FAKE_INSTALL (file to create) and
    # FAKE_RC (exit code).
    cat >"$tool/proton" <<'EOF'
#!/usr/bin/env bash
echo "proton $*" >>"$HOME/calls"
case "$2" in
    wineboot.exe) mkdir -p "$STEAM_COMPAT_DATA_PATH/pfx/dosdevices" ;;
    reg)          ;;
    *.exe)
        readlink "$STEAM_COMPAT_DATA_PATH/pfx/dosdevices/z:" >"$HOME/z-drive"
        [ -n "${FAKE_INSTALL:-}" ] && touch "$FAKE_INSTALL"
        exit "${FAKE_RC:-0}" ;;
esac
EOF
    printf '#!/bin/sh\necho "wineserver $*" >>"$HOME/calls"\n' >"$tool/files/bin/wineserver"
    chmod +x "$tool/proton" "$tool/files/bin/wineserver"
}

# run [VAR=value...] -- <args>: runs the script in the fake home, answering
# "y" to the prompt. Sets OUT (stdout+stderr) and RC.
run() {
    local vars=()
    while [ "$1" != "--" ]; do vars+=("$1"); shift; done
    shift
    OUT="$(echo "${ANSWER:-y}" | env -i HOME="$H" PATH="$H/bin:$PATH" "${vars[@]}" bash "${SCRIPT_COPY:-$SCRIPT}" "$@" 2>&1)"
    RC=$?
}

# with_setting NAME VALUE: points SCRIPT_COPY at a copy with one setting changed.
with_setting() {
    SCRIPT_COPY="$H/install-game.sh"
    sed "s|^$1=.*|$1=\"$2\"|" "$SCRIPT" >"$SCRIPT_COPY"
}

# ── Assertions ──────────────────────────────────────────────────────────────

check() {  # check <description> <command...>
    local what="$1"; shift
    if "$@"; then
        PASSED=$((PASSED + 1)); echo "  ok    $what"
    else
        FAILED=$((FAILED + 1)); echo "  FAIL  $what"; echo "$OUT" | sed 's/^/          /'
    fi
}
rc_is()     { [ "$RC" -eq "$1" ]; }
says()      { [[ "$OUT" == *"$1"* ]]; }
called()    { grep -qF -- "$1" "$H/calls" 2>/dev/null; }
no_prefix() { ! compgen -G "$H/.cache/proton-installers/pfx.*" >/dev/null; }
missing()   { [ ! -e "$1" ]; }

t() { echo "$1"; unset SCRIPT_COPY ANSWER; new_home; }

# ── Tests ───────────────────────────────────────────────────────────────────

t "usage"
run -- ;                check "no arguments exits 2"      rc_is 2
                        check "and prints usage"          says "Usage:"
run -- --help;          check "--help exits 0"            rc_is 0
run -- --bogus;         check "unknown option fails"      rc_is 1
run -- "$H/nope.exe";   check "missing installer fails"   says "File not found"

t "settings"
run -- --check;         check "--check passes"            rc_is 0
                        check "DPI falls back to 96"      says "96 (auto)"
printf '#!/bin/sh\necho "Xft.dpi:\t192"\n' >"$H/bin/xrdb"; chmod +x "$H/bin/xrdb"
run -- --check;         check "auto DPI reads Xft.dpi"    says "192 (auto)"
printf '#!/bin/sh\necho "Xft.dpi:\t0"\n' >"$H/bin/xrdb"
run -- --check;         check "nonsense Xft.dpi falls back" says "96 (auto)"
with_setting WINE_DPI abc
run -- --check;         check "bad DPI is rejected"       says "WINE_DPI must be"
with_setting WINE_DPI 20
run -- --check;         check "tiny DPI is rejected"      says "out of range"
with_setting PROTON_VERSION Nope-1
run -- --check;         check "unknown Proton is rejected" says "PROTON_VERSION not found"
                        check "and lists installed ones"  says "$VERSION"
with_setting GAMES_DIR /srv/games
run -- --check;         check "GAMES_DIR outside home is rejected" says "must be inside"
rm -r "$H/.local/share/Steam/compatibilitytools.d"
run -- --check;         check "no Proton at all says so"  says "(none)"

t "successful install"
run FAKE_INSTALL="$H/Games/Cool Game/game.exe" -- "$H/dl/Cool Game/setup.exe"
check "exits 0"                         rc_is 0
check "names the game after the folder" says "Cool Game"
check "shows the Windows path"          says 'Z:\Games\Cool Game'
check "reports success"                 says "Installed in ~/Games/Cool Game"
check "keeps the installed files"       test -f "$H/Games/Cool Game/game.exe"
check "Z: pointed at home"              test "$(cat "$H/z-drive")" = "$H"
check "sets the DPI"                    called "LogPixels /t REG_DWORD /d 96"
check "waits for stray processes"       called "wineserver -w"
check "deletes the prefix"              no_prefix

t "custom name"
run FAKE_INSTALL="$H/Games/Other/game.exe" -- "$H/dl/Cool Game/setup.exe" Other
check "uses the given name"             test -f "$H/Games/Other/game.exe"
run -- "$H/dl/Cool Game/setup.exe" 'Bad: Name'
check "rejects Windows-hostile names"   says "Not usable as a game name"

t "failed install"
run FAKE_RC=3 -- "$H/dl/Cool Game/setup.exe"
check "exits 1"                         rc_is 1
check "reports the exit code"           says "exit code 3"
check "removes the empty game folder"   missing "$H/Games/Cool Game"
check "deletes the prefix"              no_prefix

t "declined"
ANSWER=n
run -- "$H/dl/Cool Game/setup.exe"
check "exits 0"                         rc_is 0
check "creates nothing"                 missing "$H/Games"
check "never starts Proton"             missing "$H/calls"

t "--killall"
mkdir -p "$H/.cache/proton-installers/pfx.stale/pfx"
env -i HOME="$H" STEAM_COMPAT_DATA_PATH="$H/.cache/proton-installers/pfx.stale" sleep 60 &
victim=$!
disown "$victim"
run -- --killall
check "exits 0"                         rc_is 0
check "stops the wineserver"            called "wineserver -k"
check "kills processes of a prefix"     bash -c "! kill -0 $victim 2>/dev/null"
check "deletes stale prefixes"          no_prefix

echo
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]
