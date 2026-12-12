#!/bin/sh
# Runs the headless test suite. Optional argument: filter on the test file path.
GODOT="${GODOT:-$HOME/GameDev/GodotEngine/current/Contents/MacOS/Godot}"
cd "$(dirname "$0")/.." || exit 1
# Registers new class_name scripts before running
"$GODOT" --headless --path . --import >/dev/null 2>&1
"$GODOT" --headless --path . -s tests/runner.gd -- "$@" 2>&1 | grep -vE "^Godot Engine|^Loading cards|^$"
exit "${PIPESTATUS[0]:-0}"
