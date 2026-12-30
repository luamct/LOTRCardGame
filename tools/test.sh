#!/bin/sh
# Runs the headless test suite. Optional argument: filter on the test file path.
# Without a filter it also plays bot games with every deck and audits the table
# (the real scene, headless) while undoing and redoing: the parts unit tests miss.
# The table is audited alone, with two players, and as the client of a network
# game over ENet on localhost; the audits run in the background meanwhile. And two
# processes play a network game through a local relay, the client crashing midway
# and coming back. The tutorial is played from the first page on, on the real table.
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.." || exit 1
# Registers new class_name scripts before running
"$GODOT" --headless --path . --import >/dev/null 2>&1
output=$(mktemp)
"$GODOT" --headless --path . -s tests/runner.gd -- "$@" > "$output" 2>&1
status=$?
grep -vE "^Godot Engine|^Loading cards|^$" "$output"
rm -f "$output"
[ -n "$1" ] && exit "$status"

failed=0
[ "$status" -ne 0 ] && failed=1
audits=$(mktemp -d)
audit() {
	"$GODOT" --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- "$@" > "$audits/$1-$4.log" 2>&1
	echo $? > "$audits/$1-$4.status"
}
audit 200 0.3 seed=7 solo &
audit 120 0.3 seed=6 players=2 &
audit 120 0.3 seed=5 net=client &
audit 120 0.3 seed=9 deck=mirkwood_vigia &
net_processes() {
	port=$((20000 + $$ % 9000))
	relay="relay=ws://127.0.0.1:$port"
	"$GODOT" --headless --path . -s net/relay/relay_main.gd -- "port=$port" > "$audits/net-relay.out" 2>&1 &
	relay_pid=$!
	"$GODOT" --headless --path . -s tools/net_games.gd -- host "$relay" room=TEST seed=4 > "$audits/net-host.out" 2>&1 &
	host_pid=$!
	sleep 1
	# Kills itself on purpose; the subshell keeps the shell's "Killed" line out of the output
	("$GODOT" --headless --path . -s tools/net_games.gd -- join=TEST "$relay" crash_at=80 > "$audits/net-crash.out" 2>&1; true) 2>/dev/null
	"$GODOT" --headless --path . -s tools/net_games.gd -- join=TEST "$relay" > "$audits/net-client.out" 2>&1
	client_status=$?
	wait $host_pid
	host_status=$?
	kill $relay_pid 2>/dev/null
	host_end=$(grep "Game over" "$audits/net-host.out")
	client_end=$(grep "Game over" "$audits/net-client.out")
	if [ $host_status -ne 0 ] || [ $client_status -ne 0 ] || [ -z "$host_end" ] || [ "$host_end" != "$client_end" ]; then
		echo "NETWORK FAIL (two processes):" > "$audits/net.result"
		cat "$audits/net-host.out" "$audits/net-client.out" | grep -vE "^Godot|^Loading|^$" >> "$audits/net.result"
	else
		echo "network, two processes through the relay, client crashed and came back: $host_end" > "$audits/net.result"
	fi
}
net_processes &
{
	"$GODOT" --headless --path . --fixed-fps 30 -s tools/tutorial_run.gd -- 40 > "$audits/tutorial.out" 2>&1
	echo $? > "$audits/tutorial.result"
} &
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
out=$("$GODOT" --headless --path . -s tools/bot_games.gd -- 20 1 0.3 players=3 interleave 2>&1)
if [ $? -ne 0 ]; then
	failed=1
	echo "BOT FAIL (3 players, answers in any order):"
	echo "$out" | grep -E "PROBLEM|Games:"
else
	echo "bot 3 players, answers in any order: $(echo "$out" | grep "Games:")"
fi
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
if [ "$(cat "$audits/tutorial.result")" -ne 0 ]; then
	failed=1
	echo "TUTORIAL FAIL:"
	grep -E "TUTORIAL|ERROR|Tutorial:" "$audits/tutorial.out"
else
	grep "Tutorial:" "$audits/tutorial.out"
fi
cat "$audits/net.result"
grep -q "NETWORK FAIL" "$audits/net.result" && failed=1
rm -rf "$audits"
exit "$failed"
