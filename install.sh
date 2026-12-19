#!/bin/bash
# One-time setup: adds the `bots` command to Terminal (zsh). Safe to run again.
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RC="$HOME/.zshrc"
START="# >>> bots launcher >>>"
END="# <<< bots launcher <<<"

touch "$RC"
# Remove an older copy of the block, if any, then add the current one.
awk -v s="$START" -v e="$END" '$0==s{skip=1} !skip{print} $0==e{skip=0}' "$RC" > "$RC.tmp" && mv "$RC.tmp" "$RC"

cat >> "$RC" <<RCEOF
$START
export BOTS_HOME="$DIR"
bots() { if [ "\$1" = "cd" ]; then cd "\$BOTS_HOME"; else "\$BOTS_HOME/bots" "\$@"; fi; }
$END
RCEOF

echo "Installed. Open a new Terminal window, then type:  bots"
