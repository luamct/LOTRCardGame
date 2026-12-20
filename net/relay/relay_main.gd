extends SceneTree

# Runs the relay alone, for the server it is deployed to (see net/relay/Dockerfile) or
# for testing online games on this machine:
#   godot --headless --path . -s net/relay/relay_main.gd [-- port=<n>]
# The port comes from the command line, else from $PORT (set by the host platform),
# else RelayServer.DEFAULT_PORT.

const RelayServerScript := preload("res://net/relay/relay_server.gd")

var _relay: RefCounted

func _initialize() -> void:
	# Headless, the loop would otherwise spin as fast as it can
	Engine.max_fps = 100
	var port := RelayServerScript.DEFAULT_PORT
	if OS.get_environment("PORT") != "":
		port = int(OS.get_environment("PORT"))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("port="):
			port = int(arg.trim_prefix("port="))
	_relay = RelayServerScript.new()
	var error: Error = _relay.listen(port)
	if error != OK:
		printerr("[relay] could not listen on port %d (%s)" % [port, error_string(error)])
		quit(1)

func _process(_delta: float) -> bool:
	_relay.poll()
	return false
