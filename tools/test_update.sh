#!/bin/sh
# An update from end to end, with real packs and no GitHub: in a copy of the project,
# prepares a full release and then a second one that changes, adds and removes files,
# serves it on localhost, and checks that the installed game downloads it, starts as the
# new version with the rules of the new source, turns away a damaged download, and gives
# up on an update that never starts. Everything headless, in a home folder of its own.
# Takes about a minute and 1 GB of temporary disk.
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.." || exit 1
"$GODOT" --headless --path . --import >/dev/null 2>&1
work=$(mktemp -d)
port=$((21000 + $$ % 9000))
trap 'kill $server $game 2>/dev/null; wait 2>/dev/null; rm -rf "$work"' EXIT
mkdir "$work/game" "$work/home" "$work/site"
tar -c --exclude ./.git --exclude ./build --exclude ./.claude . | tar -x -C "$work/game"

fail() { echo "UPDATE FAIL: $1" >&2; [ -f "$work/log" ] && cat "$work/log" >&2; exit 1; }
release() { (cd "$work/game" && PACKS_ONLY=1 ./tools/release.sh prepare) || fail "the release was not made"; }
rules() { (cd "$work/game" && "$GODOT" --headless --path . -s tools/release_info.gd -- rules 2>/dev/null | sed -n 's/^info=//p'); }
# Runs the installed game until it says $1, for at most 60 s
play_until() {
	HOME="$work/home" XDG_DATA_HOME="$work/home/.local/share" "$GODOT" --headless --main-pack "$work/installed.pck" -- "update_from=http://127.0.0.1:$port" > "$work/log" 2>&1 &
	game=$!
	for _ in $(seq 300); do
		grep -q "$1" "$work/log" && break
		sleep 0.2
	done
	kill $game 2>/dev/null
	wait $game 2>/dev/null
	grep -q "$1" "$work/log" || fail "the game never said: $1"
}
said() { grep -q "$1" "$work/log" || fail "the game did not say: $1"; }

# Version 1, installed
printf '[release]\n\nversion=0\nbase=0\nshell=""\n' > "$work/game/version.cfg"
release
cp "$work/game/build/release/base.pck" "$work/installed.pck"

# Version 2: a new class used by an autoload, other rules, and a deck that is gone
(
	cd "$work/game" || exit 1
	printf 'class_name FreshFromTheUpdate\nextends RefCounted\n\nstatic func hello() -> String:\n\treturn "hello from the update"\n' > core/fresh_from_the_update.gd
	sed -i.old 's/^func _ready():$/func _ready():\n\tprint(FreshFromTheUpdate.hello())/' scenes/global/card_database.gd
	rm scenes/global/card_database.gd.old assets/resources/decks/mirkwood_vigia.tres
)
grep -q FreshFromTheUpdate "$work/game/scenes/global/card_database.gd" || fail "could not change the autoload"
release
rules_2=$(rules)
mkdir -p "$work/site/latest/download" "$work/site/download/v2"
cp "$work/game/build/release/update.json" "$work/site/latest/download/"
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$work/site" >/dev/null 2>&1 &
server=$!
sleep 1

# A damaged download changes nothing
head -c "$(wc -c < "$work/game/build/release/update.pck")" /dev/zero > "$work/site/download/v2/update.pck"
play_until "Update: the download is damaged"
said "^Game version 1, over install 1"
cp "$work/game/build/release/update.pck" "$work/site/download/v2/"
play_until "Update: READY, last version is 2"
said "^Game version 1, over install 1"
play_until "Update: CURRENT, last version is 2"
said "^Game version 2, over install 1"
said "^hello from the update"
play_until "Rules version"
said "^Rules version $rules_2\$"
grep -E "SCRIPT ERROR|Parse Error" "$work/log" && fail "the updated game has errors"

# An update that never gets to the menu goes back to the install
state=$(find "$work/home" -name state.cfg)
sed -i.old 's/^starts=.*/starts=3/' "$state"
play_until "Update: CURRENT"
said "^Game version 1, over install 1"
echo "update: version 1 became version 2 (rules $rules_2), and went back when it could not start"
