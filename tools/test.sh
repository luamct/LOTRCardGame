#!/bin/sh
# Runs the headless test suite. Optional argument: filter on the test file path.
# Without a filter it also plays bot games with every deck and audits the table
# (the real scene, headless) while undoing and redoing: the parts unit tests miss.
# The table is audited alone, with two players, and as the client of a network
# game over ENet on localhost; the audits run in the background meanwhile.
GODOT="${GODOT:-$HOME/GameDev/GodotEngine/current/Contents/MacOS/Godot}"
cd "$(dirname "$0")/.." || exit 1
# Registers new class_name scripts before running
"$GODOT" --headless --path . --import >/dev/null 2>&1
"$GODOT" --headless --path . -s tests/runner.gd -- "$@" 2>&1 | grep -vE "^Godot Engine|^Loading cards|^$"
status=$?
[ -n "$1" ] && exit "$status"

failed=0
[ "$status" -ne 0 ] && failed=1
audits=$(mktemp -d)
audit() {
	"$GODOT" --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- "$@" > "$audits/$1-$4.log" 2>&1
	echo $? > "$audits/$1-$4.status"
}
audit 200 0.3 seed=7 solo &
audit 120 0.3 seed=3 players=2 &
audit 120 0.3 seed=5 net=client &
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
wait
for log in "$audits"/*.log; do
	name=$(basename "$log" .log)
	if [ "$(cat "$audits/$name.status")" -ne 0 ]; then
		failed=1
		echo "TABLE AUDIT FAIL ($name):"
		grep -E "Seed:|Network game|Table audit|TABLE|ERROR:|Network:" "$log"
	else
		echo "audit ${name#*-}: $(grep "Table audit" "$log")"
	fi
done
rm -rf "$audits"
exit "$failed"
