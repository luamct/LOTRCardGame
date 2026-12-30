class_name LaunchArgs
extends RefCounted

# The options given after `--` on the command line, for the scene the game starts in.
# They describe that start only: once the player goes back to the main menu they are
# spent, so a click on "Solo game" starts a new game instead of loading `load=` again.

const LOBBY := ["host", "join", "online", "direct", "relay", "port", "name", "ready", "start"]
const TABLE := ["seed", "players", "deck", "load", "tutorial"]

const TABLE_SCENE := "res://scenes/scenarios/scenario.tscn"
const LOBBY_SCENE := "res://scenes/lobby/lobby.tscn"

static var spent := false

static func current() -> PackedStringArray:
	return PackedStringArray() if spent else OS.get_cmdline_user_args()

# The scene the options ask for, skipping the menu, or "" when they ask for none.
# Both the lobby and the table take `deck=`, so on its own it means the table
static func scene_for(args: PackedStringArray) -> String:
	var names := Array(args).map(func(arg: String): return arg.get_slice("=", 0))
	if names.any(func(name: String): return name in LOBBY):
		return LOBBY_SCENE
	if names.any(func(name: String): return name in TABLE):
		return TABLE_SCENE
	return ""
