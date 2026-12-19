#!/bin/bash
# bot: HDR-merge 5-star bracket sets (installs the Lightroom plugin, then opens it)
# Installs the Auto HDR Merge plugin into Lightroom Classic (first run only),
# then opens it from Library > Plug-in Extras. All settings are asked inside Lightroom.
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOD="$HOME/Library/Application Support/Adobe/Lightroom/Modules"
mkdir -p "$MOD"
if [ ! -e "$MOD/AutoHDR.lrplugin" ]; then
  ln -s "$DIR/AutoHDR.lrplugin" "$MOD/AutoHDR.lrplugin"
  echo "Installed the Auto HDR Merge plugin."
  echo "Quit and reopen Lightroom Classic once, then run this again."
  exit 0
fi
if ! pgrep -qf "Adobe Lightroom Classic"; then
  echo "Open Lightroom Classic first (Library module, on the folder with your brackets)."; exit 1
fi
# Finds the plugin's item in Library > Plug-in Extras by its start ("Auto HDR Merge"),
# so it works whether macOS shows "..." or the single ellipsis character.
OUT="$(osascript "$DIR/AutoHDR.lrplugin/open-menu.applescript" 2>&1)"
case "$OUT" in
  OK) ;;
  NOTFOUND*)
    echo "Lightroom hasn't loaded the HDR plugin yet."
    echo "Plug-in Extras shows: ${OUT#NOTFOUND: }"
    echo "Open File > Plug-in Manager, click Add, and pick:"
    echo "  $DIR/AutoHDR.lrplugin"
    exit 1 ;;
  *)
    echo "Couldn't open the plugin automatically."
    echo "macOS said: $OUT"
    echo "In Lightroom, use Library > Plug-in Extras > Auto HDR Merge 5-star sets"
    exit 1 ;;
esac
