extends SceneTree

# What tools/release.sh asks the game:
#   godot --headless --path . -s tools/release_info.gd -- shell    # ShellVersion
#   godot --headless --path . -s tools/release_info.gd -- rules    # RulesVersion

func _initialize() -> void:
	match OS.get_cmdline_user_args()[0]:
		"shell": print("info=", load("res://update/shell_version.gd").fingerprint())
		"rules": print("info=", load("res://net/rules_version.gd").fingerprint())
	quit()
