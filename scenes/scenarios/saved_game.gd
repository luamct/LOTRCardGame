class_name SavedGame
extends RefCounted

# A replay file (GameEngine.to_save) on disk: the one the table writes after every
# answer, the one it replaced when a new solo game started, or any other.

const LAST := "user://last_game.save"
# The game that was in LAST when a new solo game was started from the menu
const PREVIOUS := "user://previous_game.save"

# The guided game, kept apart from the games above
const TUTORIAL := "user://tutorial.save"

# {} when there is no file, or it isn't a save this game can open
static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var saved = str_to_var(FileAccess.get_file_as_string(path))
	return saved if saved is Dictionary and _is_save(saved) else {}

static func write(path: String, save: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(var_to_str(save))

# A new game overwrites LAST with its first answer: keep the one there
static func keep_last(last: String = LAST, previous: String = PREVIOUS) -> void:
	if FileAccess.file_exists(last):
		DirAccess.copy_absolute(last, previous)

# How many players the saved game has. Only a solo one can be opened from the menu: at
# a single table nobody would answer for the others
static func player_count(save: Dictionary) -> int:
	return save["setup"]["decklists"].size()

static func _is_save(saved: Dictionary) -> bool:
	var setup = saved.get("setup")
	if not setup is Dictionary or not saved.get("history") is Array:
		return false
	if not setup.has("seed") or not setup.get("scenario") is String or not setup.get("decklists") is Array:
		return false
	var paths: Array = [setup["scenario"]] + setup["decklists"]
	if setup.has("opening"):
		paths.append(setup["opening"])
	return paths.size() > 1 and paths.all(func(path): return path is String and ResourceLoader.exists(path))
