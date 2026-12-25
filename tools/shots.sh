#!/bin/bash
# Renders screenshots with software Vulkan. Usage: tools/shots.sh NAME [game args...]
# Example: tools/shots.sh village --start-s=4420 --hold --overview=60:120 --quit-after=10
cd "$(dirname "$0")/.."
name=$1; shift
if timeout 60 ~/bin/godot --headless --path . --check-only --script valley_road/game/vr_game.gd 2>&1 | grep -q "Parse Error"; then
  timeout 60 ~/bin/godot --headless --path . --check-only --script valley_road/game/vr_game.gd 2>&1 | grep "Error" | head; exit 1
fi
source /opt/lavapipe/use-lavapipe.sh 2>/dev/null
dir="$HOME/.local/share/godot/app_userdata/Valley Road/shots"
rm -f "$dir"/*.png
timeout 900 xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --path . --resolution 1280x720 -- --autostart --shots "$@" > /tmp/shots_$name.log 2>&1
mkdir -p /home/claude/shots/$name
cp "$dir"/*.png /home/claude/shots/$name/ 2>/dev/null
grep -E "SCRIPT ERROR|run ended" /tmp/shots_$name.log | head -5
ls /home/claude/shots/$name
