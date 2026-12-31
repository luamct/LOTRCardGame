#!/bin/sh
# Prepares and publishes a release, the one that installed games update themselves to.
# Usage: ./tools/release.sh prepare   everything in build/release/, nothing leaves this machine
#        ./tools/release.sh publish   GitHub Releases, for anyone to download; then the push
#
# `prepare` gives the next version its number (version.cfg) and picks one of two kinds:
#   update  update.pck, with only what changed since the last full install
#   full    the installers of the three systems (needs the export templates), when an
#           update pack would not be enough (update/shell_version.gd), or with FULL=1
# Then it starts the game headless from what it made, to see that it comes up right.
# Write what changed in build/release/notes.md, between the two, for the release page.
# PACKS_ONLY=1 leaves the installers out, for tools/test_update.sh. $GODOT as in build.sh.
GODOT="${GODOT:-godot}"
REPO=luamct/LOTRCardGame
cd "$(dirname "$0")/.." || exit 1
out=build/release

die() { echo "$1" >&2; exit 1; }
field() { sed -n "s/^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}\$/\1/p"; }
in_git() { [ -e .git ]; }
info() { "$GODOT" --headless --path . -s tools/release_info.gd -- "$1" 2>/dev/null | sed -n 's/^info=//p'; }
# The only change allowed is the version that `prepare` itself writes
check_clean() {
	[ -z "$(git status --porcelain --untracked-files=normal -- . ':!version.cfg' ':!.DS_Store')" ] || die "There are uncommitted changes: commit them first"
}

prepare() {
	if in_git; then
		check_clean
		before=$(git show HEAD:version.cfg) || exit 1
	else
		before=$(cat version.cfg)
	fi
	version=$(($(echo "$before" | field version) + 1))
	base=$(echo "$before" | field base)
	mkdir -p build/bases && touch build/.gdignore
	rm -rf "$out" && mkdir -p "$out"
	"$GODOT" --headless --path . --import >/dev/null 2>&1
	shell=$(info shell)
	rules=$(info rules)
	[ -n "$shell" ] && [ -n "$rules" ] || die "Godot could not read the project"
	kind=update
	if [ "$base" -eq 0 ] || [ -n "$FULL" ] || [ "$shell" != "$(echo "$before" | field shell)" ]; then
		kind=full
		base=$version
	fi
	sed -i.old -e "s/^version=.*/version=$version/" -e "s/^base=.*/base=$base/" -e "s/^shell=.*/shell=\"$shell\"/" version.cfg && rm version.cfg.old

	base_pack="build/bases/v$base.pck"
	if [ $kind = full ]; then
		# The three presets make the same pack, so one serves every system
		rm -f "$base_pack"
		"$GODOT" --headless --path . --export-pack macOS "$base_pack" > "$out/export.log" 2>&1
		[ -s "$base_pack" ] || die "Could not export the pack, see $out/export.log"
		cp "$base_pack" "$out/base.pck"
		if [ -z "$PACKS_ONLY" ]; then
			./tools/build.sh || exit 1
			cp build/macos/LOTRCardGame.zip "$out/LOTRCardGame-macOS.zip"
			cp build/windows/LOTRCardGame.exe "$out/LOTRCardGame-Windows.exe"
			cp build/linux/LOTRCardGame.x86_64 "$out/LOTRCardGame-Linux.x86_64"
		fi
		printf '{"version": %d, "base": %d}\n' "$version" "$base" > "$out/update.json"
	else
		if [ ! -s "$base_pack" ]; then
			echo "Downloading the pack of the install v$base"
			gh release download "v$base" -R "$REPO" -p base.pck -O "$base_pack" || die "The pack of the install v$base is missing"
		fi
		"$GODOT" --headless --path . --export-patch macOS "$out/update.pck" --patches "$PWD/$base_pack" > "$out/export.log" 2>&1
		[ -s "$out/update.pck" ] || die "Could not export the update, see $out/export.log"
		printf '{"version": %d, "base": %d, "size": %d, "sha256": "%s"}\n' "$version" "$base" \
			"$(wc -c < "$out/update.pck")" "$(shasum -a 256 "$out/update.pck" | cut -d ' ' -f 1)" > "$out/update.json"
	fi
	try_out
	in_git && git rev-parse HEAD > "$out/commit"
	echo "$kind" > "$out/kind"
	echo "Version $version ($kind, over install $base, rules $rules) is ready in $out:"
	(cd "$out" && du -h ./*.* | grep -v export.log)
}

# The release as an installed game would run it, in a home folder of its own: it has to
# start with this version and with the rules of the source
try_out() {
	home=$(mktemp -d)
	data=$(HOME="$home" user_folder)/updates
	mkdir -p "$data"
	if [ $kind = update ]; then
		cp "$out/update.pck" "$data/v$version.pck"
		printf '[pack]\n\nversion=%d\nbase=%d\nsize=%d\nstarts=0\n' "$version" "$base" "$(wc -c < "$out/update.pck")" > "$data/state.cfg"
	fi
	# Nobody answers there: the check fails at once
	HOME="$home" XDG_DATA_HOME="$home/.local/share" "$GODOT" --headless --main-pack "$base_pack" --quit-after 200 -- update_from=http://127.0.0.1:9 > "$out/try.log" 2>&1
	rm -rf "$home"
	grep -q "^Game version $version, over install $base\$" "$out/try.log" || die "The release does not start as version $version, see $out/try.log"
	grep -q "^Rules version $rules\$" "$out/try.log" || die "The release has other rules than the source ($rules), see $out/try.log"
	if grep -E "SCRIPT ERROR|Parse Error|Failed to (load|instantiate)" "$out/try.log" >&2; then
		die "The release starts with errors, see $out/try.log"
	fi
	rm "$out/try.log"
}

user_folder() {
	case "$(uname)" in
		Darwin) echo "$HOME/Library/Application Support/Godot/app_userdata/LOTRCardGame" ;;
		*) echo "$HOME/.local/share/godot/app_userdata/LOTRCardGame" ;;
	esac
}

publish() {
	[ -s "$out/update.json" ] && [ -s "$out/commit" ] || die "Nothing prepared: run ./tools/release.sh prepare"
	check_clean
	[ "$(cat "$out/commit")" = "$(git rev-parse HEAD)" ] || die "The code changed since it was prepared: prepare it again"
	git fetch origin main || exit 1
	git merge-base --is-ancestor origin/main HEAD || die "origin/main has commits that are not here"
	version=$(field version < version.cfg)
	base=$(field base < version.cfg)
	if [ "$(cat "$out/kind")" = full ]; then
		notes="Instalação completa. Quem já tem o jogo precisa instalar esta versão uma vez; as próximas voltam a chegar sozinhas."
		[ "$version" -eq 1 ] && notes="Instalação completa. As próximas versões chegam sozinhas, ao abrir o jogo."
		set -- "$out"/LOTRCardGame-* "$out/base.pck" "$out/update.json"
		[ -e "$out/LOTRCardGame-macOS.zip" ] || die "The installers are missing: prepare without PACKS_ONLY"
	else
		notes="Quem já tem o jogo recebe esta versão ao abrir. Para instalar pela primeira vez, baixe a [v$base](https://github.com/$REPO/releases/tag/v$base): ela se atualiza sozinha."
		set -- "$out/update.pck" "$out/update.json"
	fi
	# What changed, written after `prepare`, goes before the installation line
	[ -s "$out/notes.md" ] && notes="$(cat "$out/notes.md")

$notes"
	git commit -q -m "Versão $version" -- version.cfg || exit 1
	git push origin HEAD:main || exit 1
	gh release create "v$version" "$@" -R "$REPO" --target "$(git rev-parse HEAD)" --title "Versão $version" --notes "$notes" --latest
}

case "$1" in
	prepare|publish) "$1" ;;
	*) sed -n '2,14s/^# \{0,1\}//p' "$0"; exit 1 ;;
esac
