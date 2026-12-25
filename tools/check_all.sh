#!/bin/bash
# Parse-checks every GDScript file. Usage: tools/check_all.sh
cd "$(dirname "$0")/.."
fail=0
for f in $(find valley_road tools addons -name "*.gd"); do
  out=$(timeout 60 ~/bin/godot --headless --path . --check-only --script "$f" 2>&1 | grep -E "SCRIPT ERROR|Parse Error|error" | grep -v "^$" | head -5)
  if [ -n "$out" ]; then echo "== $f"; echo "$out"; fail=1; fi
done
echo "check done (fail=$fail)"
