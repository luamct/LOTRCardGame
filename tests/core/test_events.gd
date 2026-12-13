extends TestCase

# Every event the rules emit is shown somewhere: by the table (TableView), in the
# log (GameLog), or listed here as deliberately ignored, with the reason. A new
# event that nobody shows fails this test instead of silently doing nothing.

const IGNORED := {
	"stats_changed": "the table recounts every stat after each event, since constant abilities change stats without one",
	"setup_finished": "the first round_started follows right away",
	"round_ended": "round_started of the next round is shown",
	"phase_ended": "phase_started of the next phase is shown",
	"first_player_changed": "solo only for now: the first player never changes hands",
	"shadow_dealt": "the card_moved into SHADOW already puts the card under its enemy",
}

func test_every_event_is_shown_or_ignored_on_purpose() -> void:
	var emitted := _names_in(["res://core", "res://cards"], "emit\\(&\"(\\w+)\"")
	var shown := _names_in(["res://scenes/scenarios/table_view.gd", "res://core/log/game_log.gd"], "&?\"(\\w+)\"")
	for event_name in emitted:
		if event_name not in shown and event_name not in IGNORED:
			fail("event %s is emitted but neither the table nor the log shows it" % event_name)
	for event_name in IGNORED:
		assert_true(event_name in emitted, "%s is listed as ignored but no longer emitted" % event_name)

func _names_in(paths: Array, pattern: String) -> Dictionary:
	var regex := RegEx.create_from_string(pattern)
	var names := {}
	for path: String in paths:
		for file in _scripts(path):
			for found in regex.search_all(FileAccess.get_file_as_string(file)):
				names[found.get_string(1)] = true
	return names

func _scripts(path: String) -> Array[String]:
	if path.ends_with(".gd"):
		return [path]
	var found: Array[String] = []
	var dir := DirAccess.open(path)
	for file in dir.get_files():
		if file.ends_with(".gd"):
			found.append(path.path_join(file))
	for sub in dir.get_directories():
		found.append_array(_scripts(path.path_join(sub)))
	return found
