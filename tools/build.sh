#!/bin/sh
# Exports the game to build/<platform>/ with the presets of export_presets.cfg.
# Usage: ./tools/build.sh [macos|windows|linux]...   (none: all three)
# Needs the export templates of the same Godot version. $GODOT picks another binary.
# Exits with 1 if any of the exports fails.
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.." || exit 1

[ $# -eq 0 ] && set -- macos windows linux
for platform in "$@"; do
	case "$platform" in
		macos|windows|linux) ;;
		*) echo "Unknown platform: $platform (macos, windows or linux)" >&2; exit 1 ;;
	esac
done

# "4.8.stable.official.6b1d9928d" keeps its templates in "4.8.stable"
full_version=$("$GODOT" --version 2>/dev/null | tail -n 1)
if [ -z "$full_version" ]; then
	echo "Godot not found: $GODOT (set GODOT to its path)" >&2
	exit 1
fi
version=$(echo "$full_version" | sed -E 's/\.(official|custom_build|gentoo|arch_linux|nixpkgs).*//')
case "$(uname)" in
	Darwin) templates="$HOME/Library/Application Support/Godot/export_templates/$version" ;;
	*) templates="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$version" ;;
esac

# Keeps the editor from importing what is in there
mkdir -p build && touch build/.gdignore
# Registers class_name scripts and imports the art, in a fresh checkout
"$GODOT" --headless --path . --import >/dev/null 2>&1

failed=0
for platform in "$@"; do
	case "$platform" in
		macos) preset=macOS; file=LOTRCardGame.zip; template=macos.zip ;;
		windows) preset=Windows; file=LOTRCardGame.exe; template=windows_release_x86_64.exe ;;
		linux) preset=Linux; file=LOTRCardGame.x86_64; template=linux_release.x86_64 ;;
	esac
	if [ ! -f "$templates/$template" ]; then
		echo "$preset: export template missing: $templates/$template" >&2
		echo "  Install them in the Godot editor: Editor > Manage Export Templates (version $version)" >&2
		failed=1
		continue
	fi
	mkdir -p "build/$platform"
	target="build/$platform/$file"
	log="build/$platform/export.log"
	# Godot can report an error and still exit with 0: the file has to be a new one
	rm -f "$target"
	if "$GODOT" --headless --path . --export-release "$preset" "$target" > "$log" 2>&1 && [ -s "$target" ]; then
		echo "$preset: $target ($(du -h "$target" | cut -f1 | tr -d ' '))"
	else
		failed=1
		echo "$preset: export failed, see $log" >&2
		grep -i "error" "$log" >&2
	fi
done
exit "$failed"
