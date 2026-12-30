extends SceneTree

# Plays the tutorial on the real table, headless, like a player who does what it says:
# turns every page, tries a wrong answer before each one that is taught, undoes and
# starts over in the middle, plays the second round and goes on with the bot and the
# first-time tips. Exits with 1 if a decision of the first round teaches no answer, the
# rules don't take the one taught, a wrong one is taken, something pointed at isn't on
# screen, a lesson never comes up, the table disagrees with the state or the engine
# logged an error.
# Usage: godot --headless --path . --fixed-fps 30 -s tools/tutorial_run.gd -- [decisions after the tutorial] [log]
#
# Game classes are loaded only after the first frame, as in tools/table_audit.gd.

const SETTINGS := "user://tutorial_run.cfg"
const MAX_FRAMES := 40000
# Lessons for a second round played differently from the one here
const OTHER_WAYS := [&"henamarth_use", &"second_commit_free", &"hasty_stroke"]
# What this player does in the second round, by kind of decision
const HEROES_QUESTING := ["Éowyn", "Beravor"]

class ErrorCounter extends Logger:
	var errors: Array[String] = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			errors.append("%s:%d %s %s" % [file, line, code, rationale])

	func _log_message(_message: String, _error: bool) -> void:
		pass

var problems: Array[String] = []
var _talkative := false
var _pages := 0
var _refused := 0
var _taught := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var extra := int(args[0]) if args.size() > 0 else 40
	_talkative = "log" in args
	await process_frame
	var logger := ErrorCounter.new()
	OS.add_logger(logger)
	var coach_script: GDScript = load("res://scenes/tutorial/coach.gd")
	var tips: GDScript = load("res://scenes/tutorial/first_tips.gd")
	var bot_script: GDScript = load("res://core/decisions/bot_player.gd")
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)
	tips.settings_path = SETTINGS
	tips.forget_what_was_read()
	coach_script.silent = false
	coach_script.request()
	change_scene_to_file("res://scenes/scenarios/scenario.tscn")

	var after := 0
	var undone := false
	var bot = null
	var idle_frames := 0
	var sent := []
	var shown := {}
	for frame in MAX_FRAMES:
		await process_frame
		if not problems.is_empty() or not logger.errors.is_empty() or after >= extra:
			break
		var scenario = current_scene
		if scenario == null or not scenario.has_method("audit_table") or not scenario.is_node_ready():
			continue
		var coach = scenario.coach
		if not coach.page().is_empty():
			_check_page(scenario, coach, shown)
			# The first pages are turned by hand: a click anywhere, then the Space bar
			if _pages <= 4:
				await _turn_by_hand(coach, _pages % 2 == 0)
			else:
				coach.next()
			continue
		if not scenario.is_settled():
			idle_frames = 0
			continue
		idle_frames += 1
		if idle_frames < 4:
			continue
		idle_frames = 0
		var engine = scenario.engine
		for problem in scenario.audit_table():
			problems.append(problem)
		if engine.state.game_over:
			break
		var decision = engine.pending
		if decision == null or sent == [engine, decision.id, decision.version]:
			continue
		var round_number: int = engine.state.round_number
		var guided: bool = round_number <= 2
		var where := "round %d, %s %s" % [round_number, decision.kind, decision.context.get("step", "")]
		var task: Dictionary = coach.task()
		if round_number == 1:
			if not task.has("allow"):
				problems.append("%s: no answer is taught" % where)
				break
			_try_wrong_answers(scenario, decision, task, where)
			if decision.kind == &"commit":
				await _go_back_and_forth(scenario)
			# Halfway, take one back: the task has to return, without its pages
			if not undone and decision.kind == &"travel":
				undone = true
				var pages := _pages
				scenario.undo()
				for i in 60:
					await process_frame
				if _pages != pages or current_scene.coach.is_talking():
					problems.append("pages were repeated after an undo")
				if current_scene.coach.task().get("allow", {}) != {"pass": true}:
					problems.append("the task didn't come back after an undo")
				continue
		var answer: Variant
		if task.has("allow"):
			_taught += 1
			answer = _taught_answer(coach, decision, task["allow"])
		elif guided:
			answer = _second_round_answer(engine, decision)
		if answer == null:
			if bot == null or bot.engine != engine:
				bot = bot_script.new(engine, 0, 0.0, 5)
			answer = bot.answer(decision)
		if not guided:
			after += 1
		if _talkative:
			print("  %s -> %s" % [where, answer])
		sent = [engine, decision.id, decision.version]
		scenario.ui.hide_options()
		scenario.ui.hide_picker()
		if not scenario.answer(answer):
			problems.append("%s: the answer %s was refused" % [where, answer])
		if frame == MAX_FRAMES - 1:
			problems.append("the tutorial never ended")

	for lesson in load("res://scenes/tutorial/tutorial_lessons.gd").all():
		if not lesson.pages.is_empty() and not coach_script._told.has(lesson.id) and lesson.id not in OTHER_WAYS:
			problems.append("the lesson '%s' never came up" % lesson.id)
	if problems.is_empty() and logger.errors.is_empty():
		await _check_skipping(coach_script)
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)
	print("Tutorial: %d pages, %d answers taught, %d wrong ones refused, %d decisions after it" % [_pages, _taught, _refused, after])
	for problem in problems:
		print("  TUTORIAL: " + problem)
	for error in logger.errors:
		print("  ERROR: " + error)
	quit(1 if not problems.is_empty() or not logger.errors.is_empty() else 0)

func _turn_by_hand(coach, with_key: bool) -> void:
	var page: Dictionary = coach.page()
	for i in 12:
		await process_frame
	for pressed in [true, false]:
		if with_key:
			var key := InputEventKey.new()
			key.keycode = KEY_SPACE
			key.pressed = pressed
			root.push_input(key)
		else:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = Vector2(500, 400)
			click.pressed = pressed
			root.push_input(click, true)
	if coach.page() == page:
		problems.append("%s didn't turn the page" % ("Space" if with_key else "a click"))
		coach.next()

# The left arrow rereads the pages, first to last, and the right one comes back to the
# same task without the game having moved
func _go_back_and_forth(scenario) -> void:
	var coach = scenario.coach
	var task: Dictionary = coach.task()
	var answers: int = scenario.engine.history.size()
	var steps := 0
	while steps < 100:
		var page: Dictionary = coach.page()
		await _press(KEY_LEFT)
		if coach.page() == page:
			break
		steps += 1
	if steps != _pages:
		problems.append("the left arrow went back %d pages of %d" % [steps, _pages])
	if scenario.answer({"type": "pass"}):
		problems.append("an answer was taken while rereading")
	for i in steps:
		if coach.page().is_empty():
			problems.append("the right arrow left the pages after %d of %d" % [i, steps])
		await _press(KEY_RIGHT)
	for i in 10:
		await process_frame
	if not coach.page().is_empty() or coach.task() != task or not coach.bubble.is_open() or scenario.engine.history.size() != answers:
		problems.append("the right arrow didn't come back to the task")

func _press(keycode: Key) -> void:
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.keycode = keycode
		key.pressed = pressed
		root.push_input(key)
	await process_frame

# Leaving on the first page gives the same game with nothing held back
func _check_skipping(coach_script: GDScript) -> void:
	coach_script.request()
	change_scene_to_file("res://scenes/scenarios/scenario.tscn")
	for i in 400:
		await process_frame
		if current_scene != null and current_scene.is_node_ready() and not current_scene.coach.page().is_empty():
			break
	current_scene.coach.bubble.quiet_pressed.emit()
	for i in 600:
		await process_frame
		if current_scene.controller.shown_decision() != null:
			break
	if current_scene.coach.is_talking() or not current_scene.coach.task().is_empty() or current_scene.coach.is_leading():
		problems.append("it went on after being skipped")
	if not current_scene.answer({"type": "pass"}):
		problems.append("the table takes no answer after skipping")

# An outline follows its card: the diagonals of the four corners cross where the camera
# shows the middle of the card, which a box around it in perspective would miss
func _check_outlines(scenario, coach) -> void:
	for card in scenario.player.heroes_area.cards:
		var outline: PackedVector2Array = coach.outlines_of(["card:" + card.data.name])[0]
		if outline.size() != 4:
			continue
		var middle: Vector2 = scenario.player.camera.unproject_position(card.global_position)
		var crossing = Geometry2D.segment_intersects_segment(outline[0], outline[2], outline[1], outline[3])
		if crossing == null or crossing.distance_to(middle) > 1.0:
			problems.append("the outline of %s is off center" % card.data.name)

func _check_page(scenario, coach, shown: Dictionary) -> void:
	_check_outlines(scenario, coach)
	var page: Dictionary = coach.page()
	_pages += 1
	if _talkative:
		print("[%s] %s" % [page.get("title", ""), page["text"]])
	if coach.in_tutorial() and shown.has(page["text"]):
		problems.append("said twice: %s" % page["text"])
	shown[page["text"]] = true
	for target in page.get("targets", []):
		if coach.outlines_of([target], page.get("event", {})).is_empty():
			problems.append("'%s' points at %s, which isn't on screen" % [page.get("title", ""), target])
	# The table doesn't take answers while it talks
	var decision = scenario.controller.shown_decision()
	if decision != null and coach.lets_answer(null):
		problems.append("an answer was taken while '%s' was on screen" % page.get("title", ""))

func _try_wrong_answers(scenario, decision, task: Dictionary, where: String) -> void:
	var wrong: Array = []
	if decision.type == decision.Type.ACTION_WINDOW:
		wrong = decision.options.duplicate()
	elif decision.type == decision.Type.SELECT_CARDS:
		wrong = [[]] if decision.min_count == 0 else []
		for card_id in decision.options:
			wrong.append([card_id])
	for value in wrong:
		if scenario.coach._is_answer(task["allow"], value):
			continue
		var before: int = scenario.engine.history.size()
		if scenario.answer(value) or scenario.engine.history.size() != before:
			problems.append("%s: took %s, which isn't what it teaches" % [where, value])
		_refused += 1
	for target in task.get("targets", []):
		if scenario.coach.outlines_of([target]).is_empty():
			problems.append("%s: the task points at %s, which isn't on screen" % [where, target])

func _taught_answer(coach, decision, allow: Dictionary) -> Variant:
	if allow.has("cards"):
		var chosen := []
		for card_name in allow["cards"]:
			for card_id in decision.options:
				if coach._name_of(card_id) == card_name:
					chosen.append(card_id)
					break
		return chosen
	for option in decision.options:
		if coach._is_answer(allow, option):
			return option
	return {"type": "pass"}

# Steward on Théodred, used at once, two heroes questing, and every response taken.
# null leaves it to the bot
func _second_round_answer(engine, decision) -> Variant:
	match decision.kind:
		&"action_window":
			for option in decision.options:
				if option["type"] != "pass" and engine.state.card(option["card"]).definition.name == "Steward of Gondor":
					return option
			return {"type": "pass"}
		&"attach_target":
			return [engine.find_in_play("Théodred").id]
		&"commit":
			return decision.options.filter(func(id): return engine.state.card(id).definition.name in HEROES_QUESTING)
		&"response":
			return decision.options[-1]
	return null
