#!/usr/bin/env bash
# The Linux updater: what the PowerShell script in src/dkc_update.c does on
# Windows. The game copies this file to a temporary place and runs it as
#   linux_update.sh <install root> <zip url> <pid to wait for> <version>
#
# The setup pack holds only the source tree and the setup program. Files are
# added and replaced, never deleted, so build/ (the rebuilt game, saves, save
# states, config.ini, keybinds.ini) and rom.cfg stay. An update must never cost
# the player a save: build/saves is copied to save-backups/ first, and put back
# if it differs afterwards.
set -uo pipefail

# Give the player a window to watch, when there is no terminal already.
if [ "${5:-}" != --in-terminal ] && [ ! -t 1 ]; then
  for term in x-terminal-emulator konsole gnome-terminal xfce4-terminal xterm; do
    command -v "$term" >/dev/null 2>&1 || continue
    case "$term" in gnome-terminal) sep=-- ;; xfce4-terminal) sep=-x ;; *) sep=-e ;; esac
    "$term" "$sep" bash "$0" "$1" "$2" "$3" "$4" --in-terminal && exit 0
  done
  exec >>"$1/update.log" 2>&1
fi

ROOT=$1 URL=$2 WAIT_PID=$3 VERSION=$4
SAVES="$ROOT/build/saves"
BACKUP=""
WORK=""

fail() {
  echo
  echo "Update failed: $1"
  echo "Your game, saves and settings were not changed by the failed step."
  [ -n "$BACKUP" ] && echo "A copy of your saves is in $BACKUP"
  [ -n "$WORK" ] && rm -rf "$WORK"
  if [ -t 0 ]; then
    read -r -p "Press Enter to close"
  elif command -v zenity >/dev/null 2>&1; then
    zenity --error --no-markup --text="Update failed: $1" 2>/dev/null
  elif command -v kdialog >/dev/null 2>&1; then
    kdialog --error "Update failed: $1" 2>/dev/null
  fi
  exit 1
}

hashes() { (cd "$SAVES" && find . -type f -exec sha256sum {} + | sort -k2); }

echo "Donkey Kong Country Recomp update to $VERSION"
while kill -0 "$WAIT_PID" 2>/dev/null; do sleep 0.2; done

WORK=$(mktemp -d "${TMPDIR:-/tmp}/dkc-update.XXXXXX") || fail "no temporary folder"
echo "Downloading $URL"
if command -v curl >/dev/null 2>&1; then
  curl -L --fail -o "$WORK/update.zip" "$URL" || fail "download failed"
else
  wget -O "$WORK/update.zip" "$URL" || fail "download failed (curl or wget is needed)"
fi

echo "Extracting..."
mkdir "$WORK/x"
if command -v unzip >/dev/null 2>&1; then
  unzip -q "$WORK/update.zip" -d "$WORK/x" || fail "the update package could not be unpacked"
elif command -v bsdtar >/dev/null 2>&1; then
  bsdtar -xf "$WORK/update.zip" -C "$WORK/x" || fail "the update package could not be unpacked"
else
  fail "install unzip to unpack updates"
fi
SRC=$(find "$WORK/x" -mindepth 1 -maxdepth 1 -type d | head -n 1)
[ -n "$SRC" ] && [ -f "$SRC/DonkeyKongCountrySNESRecomp" ] ||
  fail "the update package is empty or not a Linux one"

BEFORE=""
if [ -d "$SAVES" ]; then
  BACKUP="$ROOT/save-backups/$(date +%Y-%m-%d_%H%M%S)_before_$VERSION"
  echo "Backing up your saves and save states to $BACKUP"
  mkdir -p "$BACKUP" && cp -a "$SAVES/." "$BACKUP/" || fail "the save backup failed"
  BEFORE=$(hashes)
fi

echo "Installing (saves, save states and settings are kept)..."
# tar unlinks a file before writing it, so running programs can be replaced;
# -m stamps the files with the present time, so the rebuild sees them as new.
tar -C "$SRC" -cf - \
  --exclude=config.ini --exclude=keybinds.ini --exclude=rom.cfg --exclude=update.ini \
  --exclude='*.srm' --exclude='*.sav' --exclude='*.thumb' --exclude='*.bak' --exclude='*.state' \
  --exclude=saves --exclude=save-backups . |
  tar -C "$ROOT" -xmf - || fail "copy failed"

if [ -n "$BACKUP" ] && [ "$(hashes)" != "$BEFORE" ]; then
  cp -a "$BACKUP/." "$SAVES/"
  echo "Your saves were changed during the copy and have been restored from the backup."
fi

# The setup reads the ROM path from the root rom.cfg.
root_rom=""
[ -f "$ROOT/rom.cfg" ] && root_rom=$(head -n 1 "$ROOT/rom.cfg" | tr -d '\r')
if { [ -z "$root_rom" ] || [ ! -f "$root_rom" ]; } && [ -f "$ROOT/build/rom.cfg" ]; then
  game_rom=$(head -n 1 "$ROOT/build/rom.cfg" | tr -d '\r')
  if [ -n "$game_rom" ] && [ -f "$game_rom" ]; then
    printf '%s' "$game_rom" >"$ROOT/rom.cfg"
    echo "Keeping your ROM: $game_rom"
  fi
fi

# Newer than the rebuilt game: that is how the setup knows to build once more.
SETUP="$ROOT/DonkeyKongCountrySNESRecomp"
chmod +x "$SETUP"
touch "$SETUP"
rm -rf "$WORK"
echo
echo "Done. The setup window opens next: press BUILD THE GAME (or Generate & rebuild) to finish."
cd "$ROOT" || exit 1
env -u SNESRECOMP_MENU -u SNESRECOMP_UPDATE_CHECKED -u SNESRECOMP_SETUP_HANDOFF \
  setsid "$SETUP" </dev/null >/dev/null 2>&1 &
sleep 2
