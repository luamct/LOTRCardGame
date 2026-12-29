class_name UpdateBoot
extends Node

# The first autoload (`Boot`): puts the downloaded update over the installed game before
# anything else of the game loads. Godot loads the autoloads one at a time, in order, so
# whatever comes after this one (the other autoloads, the main scene) already comes from
# the update. It can't update itself, nor what Godot reads before it: see ShellVersion.
# For the same reason it uses no other script of the game.
#
# An update pack holds only what changed since the full install it was made over, the
# `base` in version.cfg, so it is only good over that install. Updater downloads it.
#
# An update that breaks the start of the game would lock the player out, since the fix
# comes through the game itself. So each start with it is counted until the first scene
# is up (settled), and after MAX_STARTS that never got there it is dropped for good.

const VERSION_FILE := "res://version.cfg"
const FOLDER := "user://updates"
const MAX_STARTS := 3
const STALE_DOWNLOAD := 24 * 60 * 60

# The version the game runs as, and the install it sits on
static var version := 0
static var base := 0

func _init() -> void:
	_read_version()
	if not enabled():
		return
	var pack := pack_to_load(FOLDER, version, base)
	if pack != "":
		if ProjectSettings.load_resource_pack(pack):
			_read_version()
		else:
			drop(FOLDER, true)
	print("Game version %d, over install %d" % [version, base])

# Only exported builds update themselves: from the source, git does it. `update_from=`
# (another address, for tests) turns it on anywhere
static func enabled() -> bool:
	return OS.has_feature("template") or source_option() != ""

static func source_option() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("update_from="):
			return arg.trim_prefix("update_from=")
	return ""

static func _read_version() -> void:
	var file := ConfigFile.new()
	if file.load(VERSION_FILE) == OK:
		version = file.get_value("release", "version", 0)
		base = file.get_value("release", "base", 0)

# ---------------------------------------------------------------- The downloaded pack

static func pack_path(folder: String, pack_version: int) -> String:
	return folder.path_join("v%d.pck" % pack_version)

static func read_state(folder: String) -> ConfigFile:
	var state := ConfigFile.new()
	state.load(folder.path_join("state.cfg"))
	return state

static func write_state(folder: String, state: ConfigFile) -> Error:
	return state.save(folder.path_join("state.cfg"))

# The next start will use this pack, already checked and in its place
static func keep(folder: String, pack_version: int, pack_base: int, size: int) -> Error:
	var state := read_state(folder)
	state.set_value("pack", "version", pack_version)
	state.set_value("pack", "base", pack_base)
	state.set_value("pack", "size", size)
	state.set_value("pack", "starts", 0)
	return write_state(folder, state)

# Forgets the pack; a broken one is remembered, so it isn't downloaded again
static func drop(folder: String, broken := false) -> void:
	var state := read_state(folder)
	if broken:
		state.set_value("broken", "version", state.get_value("pack", "version", 0))
	if state.has_section("pack"):
		state.erase_section("pack")
	write_state(folder, state)

static func kept_version(folder: String) -> int:
	return read_state(folder).get_value("pack", "version", 0)

static func broken_version(folder: String) -> int:
	return read_state(folder).get_value("broken", "version", 0)

# The pack to put over the install, or "" for none. Counts the start, and clears away
# the packs that are no longer good
static func pack_to_load(folder: String, installed: int, installed_base: int) -> String:
	if not DirAccess.dir_exists_absolute(folder):
		return ""
	var state := read_state(folder)
	if state.has_section("pack"):
		var path := pack_path(folder, state.get_value("pack", "version", 0))
		var starts: int = state.get_value("pack", "starts", 0)
		if state.get_value("pack", "base", -1) != installed_base or state.get_value("pack", "version", 0) <= installed:
			drop(folder)
		elif _size_of(path) != state.get_value("pack", "size", 0):
			drop(folder)
		elif starts >= MAX_STARTS:
			drop(folder, true)
		else:
			state.set_value("pack", "starts", starts + 1)
			# A start that can't be counted couldn't be given up on either
			if write_state(folder, state) == OK:
				_clear(folder, path.get_file())
				return path
	_clear(folder, "")
	return ""

# The game started: the count goes back to zero
static func settled(folder: String) -> void:
	var state := read_state(folder)
	if state.get_value("pack", "starts", 0) > 0:
		state.set_value("pack", "starts", 0)
		write_state(folder, state)

static func _size_of(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file != null else -1

# Another window of the game may be downloading right now: its file is left alone
static func _clear(folder: String, except: String) -> void:
	for file in DirAccess.get_files_at(folder):
		var path := folder.path_join(file)
		var old_download := file.ends_with(".part") and Time.get_unix_time_from_system() - FileAccess.get_modified_time(path) > STALE_DOWNLOAD
		if old_download or (file.ends_with(".pck") and file != except):
			DirAccess.remove_absolute(path)
