extends TestCase

func _open_ui() -> ScenarioUI:
	var ui := ScenarioUI.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(ui)
	return ui

func test_every_phase_of_the_round_has_an_icon_and_a_name() -> void:
	var track := PhaseTrack.new()
	assert_eq(PhaseTrack.PHASES.size(), Enums.TurnPhase.size() - 1)
	assert_eq(track.icons.size(), PhaseTrack.PHASES.size())
	assert_eq(track.names.map(func(label: Label): return label.text),
		["Resource", "Planning", "Quest", "Travel", "Encounter", "Combat", "Refresh"])
	track.free()

func test_the_tile_is_on_the_current_phase() -> void:
	var track := PhaseTrack.new()
	assert_false(track.highlight.visible, "nothing is lit during setup")
	track.set_phase(Enums.TurnPhase.Quest)
	assert_true(track.highlight.visible)
	for openness in [0.0, 1.0]:
		track.openness = openness
		var tile := Rect2(track.highlight.position, track.highlight.size)
		for i in track.icons.size():
			var center := track.icons[i].position + track.icons[i].size / 2
			assert_eq(tile.has_point(center), PhaseTrack.PHASES[i] == Enums.TurnPhase.Quest, "%s, open %s" % [track.names[i].text, openness])
	track.free()

func test_the_names_show_only_when_open() -> void:
	var track := PhaseTrack.new()
	assert_eq(track.names[0].modulate.a, 0.0)
	var bottom := track.panel.position.y + track.panel.size.y
	track.openness = 1.0
	assert_eq(track.names[0].modulate.a, 1.0)
	assert_eq(track.panel.position.y + track.panel.size.y, bottom, "it opens upward")
	assert_eq(track.panel.size.x, PhaseTrack.WIDTH)
	track.free()

func test_the_mouse_opens_the_track() -> void:
	var ui := _open_ui()
	var track := ui.phase_track
	track.panel.mouse_entered.emit()
	track._opening.custom_step(1.0)
	assert_eq(track.openness, 1.0)
	track.panel.mouse_exited.emit()
	track._opening.custom_step(1.0)
	assert_eq(track.openness, 0.0)
	ui.free()

func test_the_action_banner_is_under_the_track_and_as_wide() -> void:
	var ui := _open_ui()
	ui.show_action("Mountains of Mirkwood: you may take 1 of the top 5 cards of your deck", &"attackers", "CONFIRM")
	ui.show_questing_panel()
	ui.show_outcome("12 + shadow vs defense 3\nDestroyed")
	var track := ui.phase_track.get_global_rect()
	var banner := ui.action_panel.get_global_rect()
	assert_eq(banner.position.x, track.position.x)
	assert_eq(banner.size.x, track.size.x)
	assert_true(banner.position.y >= track.end.y)
	ui.free()
