#!/usr/bin/env bash
# install.sh - put the osswitch Linux half where GNOME can find it.
#
#   ./install.sh              install the command and both desktop launchers
#   ./install.sh -DryRun      print what would happen, change nothing
#   ./install.sh -Remove      take all of it back out again
#
# Installs into the per-user locations only ($HOME/.local): nothing is written
# system-wide and no privilege is needed to install. The switch itself asks for
# a password at the moment it runs, through pkexec, and only for that.

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
BIN_DIR="$HOME/.local/bin"
APP_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/hicolor"

DRY=0
REMOVE=0
for arg in "$@"; do
  case "$arg" in
    -DryRun|--dry-run) DRY=1 ;;
    -Remove|--remove)  REMOVE=1 ;;
    -h|--help)         sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'install.sh: unknown option %s\n' "$arg" >&2; exit 2 ;;
  esac
done

say()  { printf '%s\n' "$*"; }
do_it() {
  if (( DRY )); then printf 'would: %s\n' "$*"; return 0; fi
  "$@"
}

need() {
  command -v "$1" >/dev/null 2>&1 || { printf 'install.sh: %s is required\n' "$1" >&2; exit 1; }
}
need install
need mkdir

# Is the machine we are installing on already running Linux? If so, a
# "Switch to Linux" button would reboot into... Linux. That is not a switch,
# it is a restart button with a confusing name, so it is not installed: the
# only thing worth doing from Linux is going to Windows.
#
# Read BootCurrent and ask what that entry is. Nothing here touches the
# firmware, and efibootmgr needs no privilege to be read.
INSTALL_LINUX=1
if command -v efibootmgr >/dev/null 2>&1; then
  boot_current=$(efibootmgr 2>/dev/null | sed -n 's/^BootCurrent: //p' | tr -d '[:space:]')
  if [[ -n $boot_current ]]; then
    current_desc=$(efibootmgr -v 2>/dev/null | awk -v want="$boot_current" '
      match($0, /^Boot[0-9A-F][0-9A-F][0-9A-F][0-9A-F]\*?/) {
        id  = substr($0, RSTART + 4, 4)
        rest = substr($0, RSTART + RLENGTH)
        sub(/^[[:space:]]+/, "", rest)
        desc = rest
        if (index(desc, "\t") > 0) desc = substr(desc, 1, index(desc, "\t") - 1)
        if (!found && id == want) { print desc; found = 1 }
      }')
    case "${current_desc,,}" in
      *manjaro*|*linux*|*ubuntu*|*debian*|*fedora*|*centos*|*rhel*|*arch*|*nixos*|*gentoo*|*alpine*|*kali*|*mint*|*elementary*|*zorin*|*pop*|*deepin*|*uos*|*kylin*|*orphan*|*tails*|*qubes*) INSTALL_LINUX=0 ;;
    esac
    if (( INSTALL_LINUX == 0 )); then
      say "This machine already boots Linux ($current_desc) -"
      say "installing only the 'Switch to Windows 11' launcher."
    fi
  fi
fi

FILES=("$BIN_DIR/osswitch" "$APP_DIR/osswitch-windows.desktop"
       "$ICON_DIR/48x48/apps/osswitch-windows.png"
       "$ICON_DIR/256x256/apps/osswitch-windows.png"
       "$APP_DIR/osswitch-linux.desktop"
       "$ICON_DIR/48x48/apps/osswitch-linux.png"
       "$ICON_DIR/256x256/apps/osswitch-linux.png")
(( INSTALL_LINUX )) && INSTALL_FILES=("$APP_DIR/osswitch-linux.desktop"
       "$ICON_DIR/48x48/apps/osswitch-linux.png"
       "$ICON_DIR/256x256/apps/osswitch-linux.png") || INSTALL_FILES=()

if (( REMOVE )); then
  say "Removing osswitch:"
  for f in "${FILES[@]}"; do
    if [[ -e $f ]]; then do_it rm -f "$f"; say "  removed $f"; fi
  done
  if (( DRY )); then say "(dry run - nothing was deleted)"; else
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APP_DIR" || true
    command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$ICON_DIR" >/dev/null 2>&1 || true
    say "Done. The boot order was never modified by any of this."
  fi
  exit 0
fi

say "Installing the osswitch Linux half:"
do_it mkdir -p "$BIN_DIR" "$APP_DIR" "$ICON_DIR/48x48/apps" "$ICON_DIR/256x256/apps"

# The launcher needs an absolute path, and the spec's own placeholder for the
# home directory (%h) is deprecated - desktop-file-validate rejects it outright.
# So the .desktop.in templates are rendered here instead.
#
# Whether the launcher can ask before rebooting is decided HERE, from what this
# machine actually has: zenity or yad. Both are well-trodden front-ends for the
# same GTK dialog.
#
# With neither, the launcher gets --no-confirm and reboots on click, which is
# exactly how this button behaved before it ever asked. That is deliberate: the
# point of the launcher is to switch OS in one click, and a launcher that can
# only fail at you is worse than one that does not ask. A launcher must never be
# the reason the machine will not switch.
DIALOG_WHAT="none"
CONFIRM_FLAG="--gui --no-confirm"
if command -v zenity >/dev/null 2>&1; then
  DIALOG_WHAT="zenity"; CONFIRM_FLAG="--gui"
elif command -v yad >/dev/null 2>&1; then
  DIALOG_WHAT="yad"; CONFIRM_FLAG="--gui"
fi

do_it install -m 0755 "$HERE/osswitch" "$BIN_DIR/osswitch"
for which in windows; do
  do_it install -m 0644 "$HERE/osswitch-$which.desktop.in" \
                "$APP_DIR/osswitch-$which.desktop"
  if (( DRY )); then
    printf 'would: render @HOME@ -> %s in %s\n' "$HOME" "$APP_DIR/osswitch-$which.desktop"
    printf 'would: set Exec flags to "%s" (dialog: %s)\n' "$CONFIRM_FLAG" "$DIALOG_WHAT"
  else
    sed -i -e "s|@HOME@|$HOME|g" -e "s|@CONFIRM@|$CONFIRM_FLAG|g" \
           "$APP_DIR/osswitch-$which.desktop"
  fi
done
if (( INSTALL_LINUX )); then
  do_it install -m 0644 "$HERE/osswitch-linux.desktop.in" \
                "$APP_DIR/osswitch-linux.desktop"
  if (( DRY )); then
    printf 'would: render @HOME@ -> %s in %s\n' "$HOME" "$APP_DIR/osswitch-linux.desktop"
    printf 'would: set Exec flags to "%s" (dialog: %s)\n' "$CONFIRM_FLAG" "$DIALOG_WHAT"
  else
    sed -i -e "s|@HOME@|$HOME|g" -e "s|@CONFIRM@|$CONFIRM_FLAG|g" \
           "$APP_DIR/osswitch-linux.desktop"
  fi
fi

# Icons come from the artwork the Windows half already uses, so both launchers
# look the same on both systems. ImageMagick is optional: without it the 512px
# originals are installed at both sizes and GNOME scales them.
for which in windows; do
  src="$REPO/assets/$which-512.png"
  [[ -f $src ]] || { printf 'install.sh: missing artwork %s\n' "$src" >&2; exit 1; }
  for size in 48 256; do
    dest="$ICON_DIR/${size}x${size}/apps/osswitch-$which.png"
    if command -v magick >/dev/null 2>&1; then
      do_it magick "$src" -resize "${size}x${size}" "$dest"
    elif command -v convert >/dev/null 2>&1; then
      do_it convert "$src" -resize "${size}x${size}" "$dest"
    else
      do_it cp "$src" "$dest"
    fi
  done
done
if (( INSTALL_LINUX )); then
  for size in 48 256; do
    dest="$ICON_DIR/${size}x${size}/apps/osswitch-linux.png"
    if command -v magick >/dev/null 2>&1; then
      do_it magick "$REPO/assets/linux-512.png" -resize "${size}x${size}" "$dest"
    elif command -v convert >/dev/null 2>&1; then
      do_it convert "$REPO/assets/linux-512.png" -resize "${size}x${size}" "$dest"
    else
      do_it cp "$REPO/assets/linux-512.png" "$dest"
    fi
  done
fi

if (( DRY )); then
  say "(dry run - nothing was written)"
  exit 0
fi

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APP_DIR" || true
command -v gtk-update-icon-cache   >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$ICON_DIR" >/dev/null 2>&1 || true

say ""
say "Installed:"
say "  $BIN_DIR/osswitch"
if (( INSTALL_LINUX )); then
  say "  two launchers: 'Switch to Windows 11' and 'Switch to Linux'"
else
  say "  one launcher: 'Switch to Windows 11' (this machine already boots Linux)"
fi
say ""
if [[ $DIALOG_WHAT == none ]]; then
  say "No zenity or yad here, so the launchers reboot when clicked, no question."
  say "That is how this button worked before it ever asked, and it is what"
  say "keeps a one-click launcher a one-click launcher. To get the question"
  say "back:  sudo pacman -S zenity, then re-run ./install.sh"
else
  say "Dialog tool: $DIALOG_WHAT  (the launchers ask before rebooting)"
fi
say ""
say "Try it before you trust it:"
say "  osswitch status"
say "  osswitch windows --dry-run     # applies, verifies, does NOT reboot"
say "  osswitch restore               # drop the pending switch"
