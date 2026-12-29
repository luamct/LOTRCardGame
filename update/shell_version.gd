class_name ShellVersion
extends RefCounted

# A fingerprint of what an update pack can't change in an installed game, because it is
# read before UpdateBoot loads the pack: Godot itself, project.godot (the autoload list,
# the input actions, the physics engine...), the theme and UpdateBoot. A release where it
# differs from the last full install has to be a full install too (tools/release.sh).
#
# Only for the source: an exported game has no project.godot.

const FILES := ["res://project.godot", "res://update/update_boot.gd", "res://assets/themes/main_theme.tres"]

static func fingerprint() -> String:
	return of(Engine.get_version_info()["string"], FILES.map(func(path: String): return FileAccess.get_file_as_string(path)))

static func of(engine_version: String, contents: Array) -> String:
	var text := engine_version
	for content: String in contents:
		text += "\n" + content.replace("\r\n", "\n")
	return text.sha256_text().left(8)
