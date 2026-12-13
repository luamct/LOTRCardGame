#!/bin/sh
# Runs the headless test suite. Optional argument: filter on the test file path.
# Without a filter it also plays bot games with every deck and audits the table
# (the real scene, headless) while undoing and redoing: the parts unit tests miss.
GODOT="${GODOT:-$HOME/GameDev/GodotEngine/current/Contents/MacOS/Godot}"
cd "$(dirname "$0")/.." || exit 1
# Registers new class_name scripts before running
"$GODOT" --headless --path . --import >/dev/null 2>&1
"$GODOT" --headless --path . -s tests/runner.gd -- "$@" 2>&1 | grep -vE "^Godot Engine|^Loading cards|^$"
status=$?
[ -n "$1" ] && exit "$status"

failed=0
[ "$status" -ne 0 ] && failed=1
for deck in assets/resources/decks/*.tres; do
	name=$(basename "$deck" .tres)
	out=$("$GODOT" --headless --path . -s tools/bot_games.gd -- 30 1 0.2 "deck=$name" 2>&1)
	if [ $? -ne 0 ]; then
		failed=1
		echo "BOT FAIL ($name):"
		echo "$out" | grep -E "PROBLEM|Games:"
	else
		echo "bot $name: $(echo "$out" | grep "Games:")"
	fi
done
out=$("$GODOT" --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- 200 0.3 seed=7 2>&1)
if [ $? -ne 0 ]; then
	failed=1
	echo "TABLE AUDIT FAIL:"
	echo "$out" | grep -E "Seed:|Table audit|TABLE|ERROR:"
else
	echo "$(echo "$out" | grep "Table audit")"
fi
exit "$failed"
