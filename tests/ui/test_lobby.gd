extends TestCase

# What the lobby shows in each step: before connecting, and in a room as host or guest

const SETTINGS := "user://test_lobby.cfg"
const DECK := "res://assets/resources/decks/solo_revised_core.tres"
const OTHER_DECK := "res://assets/resources/decks/mirkwood_tatico.tres"
const SMALL_DECK := "res://assets/resources/decks/leadership_denethor.tres"

func before_each() -> void:
	_forget_settings()

func _forget_settings() -> void:
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)

func _open() -> Lobby:
	var spent_before := LaunchArgs.spent
	LaunchArgs.spent = true
	var lobby: Lobby = load("res://scenes/lobby/lobby.tscn").instantiate()
	lobby.settings_path = SETTINGS
	(Engine.get_main_loop() as SceneTree).root.add_child(lobby)
	LaunchArgs.spent = spent_before
	return lobby

func _close(lobby: Lobby) -> void:
	lobby.free()
	Net.leave()
	_forget_settings()

func _seat(player_name: String, deck: String, ready := true, peer := 2) -> Dictionary:
	return {"name": player_name, "deck": deck, "ready": ready, "peer": peer}

# As if the relay had opened a room, without a connection
func _host(others: Array = []) -> void:
	Net.relay_url = "ws://nowhere"
	Net.room = "ABCD"
	Net.connected = true
	Net.host = NetHost.new("Ana", DECK)
	Net.host.send = func(_peer: int, _message: Dictionary): pass
	Net.host.seats.append_array(others)

func _join(ready := false) -> void:
	Net.relay_url = "ws://nowhere"
	Net.connected = true
	Net.client = NetClient.new("Bia", OTHER_DECK)
	Net.client.send = func(_message: Dictionary): pass
	Net.client.ready = ready
	Net.client.seat = 1
	Net.client.seats = [{"name": "Ana", "deck": DECK, "ready": true, "connected": true},
		{"name": "Bia", "deck": OTHER_DECK, "ready": ready, "connected": true}]

func _before_connecting(lobby: Lobby) -> Array[bool]:
	return [lobby._name_row.visible, lobby._host_button.visible, lobby._way_link.visible, lobby._back_button.visible]

func _row_text(lobby: Lobby, i: int) -> Array:
	return lobby._seats_box.get_child(i).get_children().map(func(label: Label): return label.text)

func test_before_connecting_it_asks_who_and_how() -> void:
	var lobby := _open()
	assert_eq(_before_connecting(lobby), [true, true, true, true] as Array[bool])
	assert_true(lobby._code_row.visible)
	for hidden: Control in [lobby._direct_row, lobby._room_row, lobby._seats_box, lobby._warning_label,
			lobby._ready_button, lobby._start_button, lobby._leave_button]:
		assert_false(hidden.visible, hidden.name)
	_close(lobby)

func test_the_link_switches_to_the_direct_connection_and_it_is_saved() -> void:
	var lobby := _open()
	assert_eq(lobby._way_link.text, "Direct connection")
	lobby._way_link.pressed.emit()
	assert_true(lobby._direct_row.visible)
	assert_false(lobby._code_row.visible)
	assert_eq(lobby._way_link.text, "Use a room code")
	lobby._port_edit.text = "9000"
	lobby._save_settings()
	lobby.free()
	lobby = _open()
	assert_true(lobby._direct_row.visible, "the way is remembered")
	assert_eq(lobby._port(), 9000)
	_close(lobby)

func test_a_port_that_is_no_number_is_the_default() -> void:
	var lobby := _open()
	lobby._port_edit.text = "abc"
	assert_eq(lobby._port(), NetSession.DEFAULT_PORT)
	lobby._port_edit.text = "80"
	assert_eq(lobby._port(), 1024)
	_close(lobby)

func test_the_host_sees_the_code_the_players_and_start() -> void:
	var lobby := _open()
	_host([_seat("Bia", OTHER_DECK, false)])
	lobby._refresh()
	assert_eq(_before_connecting(lobby), [false, false, false, false] as Array[bool])
	assert_false(lobby._code_row.visible)
	assert_true(lobby._room_row.visible)
	assert_eq(lobby._room_label.text, "ABCD")
	assert_true(lobby._leave_button.visible)
	assert_false(lobby._ready_button.visible)
	assert_true(lobby._start_button.visible)
	assert_true(lobby._start_button.disabled, "Bia is not ready")
	assert_eq(_row_text(lobby, 0), ["Ana (you)", "Questers", "✓"])
	assert_eq(_row_text(lobby, 1), ["Bia", "Warriors", "…"])
	Net.host.seats[1]["ready"] = true
	lobby._refresh()
	assert_false(lobby._start_button.disabled)
	_close(lobby)

func test_an_offline_player_shows_as_offline() -> void:
	var lobby := _open()
	_host([_seat("Bia", OTHER_DECK, true, 0)])
	lobby._refresh()
	assert_eq(_row_text(lobby, 1)[2], "offline")
	_close(lobby)

func test_a_guest_sees_ready_and_no_start_nor_code() -> void:
	var lobby := _open()
	_join()
	lobby._refresh()
	assert_true(lobby._ready_button.visible)
	assert_false(lobby._ready_button.button_pressed)
	assert_false(lobby._start_button.visible)
	assert_false(lobby._room_row.visible)
	assert_true(lobby._leave_button.visible)
	lobby._ready_button.button_pressed = true
	assert_true(Net.client.ready)
	assert_eq(lobby._ready_button.text, "Ready ✓")
	_close(lobby)

func test_leaving_goes_back_to_the_first_step() -> void:
	var lobby := _open()
	_join(true)
	lobby._refresh()
	lobby._leave_button.pressed.emit()
	assert_false(Net.active)
	assert_eq(_before_connecting(lobby), [true, true, true, true] as Array[bool])
	assert_false(lobby._leave_button.visible)
	assert_true(lobby._host_button.has_focus())
	_join()
	lobby._refresh()
	assert_false(lobby._ready_button.button_pressed, "ready is asked again in the next room")
	_close(lobby)

func test_warnings_show_only_when_there_are_any() -> void:
	var lobby := _open()
	_host([_seat("Bia", OTHER_DECK)])
	lobby._refresh()
	assert_false(lobby._warning_label.visible)
	Net.host.seats[1]["deck"] = DECK
	lobby._refresh()
	assert_true(lobby._warning_label.visible)
	assert_true(lobby._warning_label.text.contains("in more than one deck"), lobby._warning_label.text)
	_close(lobby)

func test_an_illegal_deck_is_a_warning_and_the_game_can_start() -> void:
	var lobby := _open()
	Net.leave()
	_host()
	Net.host.seats[0]["deck"] = SMALL_DECK
	lobby._refresh()
	assert_true(lobby._warning_label.text.begins_with("Ana's deck is not legal"), lobby._warning_label.text)
	assert_false(lobby._start_button.disabled)
	_close(lobby)

func test_the_deck_is_chosen_on_its_own_screen() -> void:
	var lobby := _open()
	assert_eq(lobby._deck(), DECK)
	assert_eq(lobby._deck_button.text, "Questers")
	_host()
	lobby._refresh()
	lobby._deck_button.pressed.emit()
	var picker: DeckPicker = lobby.get_child(-1)
	picker.select(OTHER_DECK)
	picker.choose()
	assert_eq(lobby._deck_button.text, "Warriors")
	assert_eq(lobby._deck_spheres.get_child_count(), 1, "three heroes of Tactics")
	assert_eq(lobby._deck(), OTHER_DECK)
	assert_eq(Net.host.seats[0]["deck"], OTHER_DECK, "the others see it")
	_close(lobby)

func test_a_saved_deck_that_left_the_list_is_not_kept() -> void:
	var lobby := _open()
	lobby._select_deck(SMALL_DECK)
	assert_eq(lobby._deck_button.text, "Leadership Denethor", "any deck can be asked for on the command line")
	lobby._save_settings()
	lobby.free()
	lobby = _open()
	assert_eq(lobby._deck(), DeckCatalog.default_deck())
	_close(lobby)

func test_a_refusal_for_good_goes_back_and_says_why() -> void:
	var lobby := _open()
	_join()
	lobby._refresh()
	Net.refused.emit("the table is full")
	Net.leave()
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_true(lobby._host_button.visible)
	assert_eq(lobby._status_label.text, "The host said: the table is full")
	_close(lobby)

func test_the_focus_goes_to_the_main_action_of_the_step() -> void:
	var lobby := _open()
	assert_true(lobby._name_edit.has_focus() or lobby._host_button.has_focus())
	_join()
	lobby._refresh()
	assert_true(lobby._ready_button.has_focus())
	Net.leave()
	_host()
	lobby._refresh()
	assert_true(lobby._start_button.has_focus())
	_close(lobby)

func test_the_caret_blinks_and_is_taller_than_the_text() -> void:
	var lobby := _open()
	for field: LineEdit in [lobby._name_edit, lobby._code_edit, lobby._address_edit, lobby._port_edit]:
		assert_true(field.caret_blink)
		var font := field.get_theme_font("font")
		assert_true(font.get_height(18) >= 18, "caret of %d" % font.get_height(18))
	_close(lobby)
