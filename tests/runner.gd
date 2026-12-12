extends SceneTree

# Headless test runner.
# Usage: Godot --headless --path . -s tests/runner.gd [-- <filter>]
# Runs every tests/**/test_*.gd whose path contains <filter>; each test_* method
# is a test. A test fails on a failed assertion or on any engine/script error.

class ErrorCounter extends Logger:
	var errors: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		errors.append("%s:%d %s %s" % [file, line, code, rationale])

	func _log_message(message: String, error: bool) -> void:
		pass

func _initialize() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]

	# Let autoloads such as CardDatabase run their _ready first
	await process_frame

	var logger := ErrorCounter.new()
	OS.add_logger(logger)

	var files: Array[String] = []
	_collect("res://tests", files)
	files.sort()

	var passed := 0
	var failed: Array[String] = []

	for path in files:
		if filter != "" and not path.contains(filter):
			continue

		var errors_before_load := logger.errors.size()
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate() or logger.errors.size() > errors_before_load:
			failed.append(path)
			print("FAIL ", path, " could not be loaded")
			for problem in logger.errors.slice(errors_before_load):
				print("     ", problem)
			continue

		for method in script.get_script_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_"):
				continue

			var test: TestCase = script.new()
			var errors_before := logger.errors.size()
			test.before_each()
			await test.call(name)

			var problems: Array[String] = test.failures.duplicate()
			problems.append_array(logger.errors.slice(errors_before))

			var label := "%s::%s" % [path.trim_prefix("res://tests/"), name]
			if problems.is_empty():
				passed += 1
			else:
				failed.append(label)
				print("FAIL ", label)
				for problem in problems:
					print("     ", problem)

	print("")
	print("%d passed, %d failed" % [passed, failed.size()])
	quit(1 if failed.size() > 0 else 0)

func _collect(dir_path: String, out: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir_path):
		_collect(dir_path.path_join(sub), out)
	for file in DirAccess.get_files_at(dir_path):
		if file.begins_with("test_") and file.ends_with(".gd"):
			out.append(dir_path.path_join(file))
