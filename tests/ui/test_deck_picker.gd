extends TestCase

# The list of decks a player chooses from, and the screen that shows it

var _chosen: Array[String] = []

func before_each() -> void:
	_chosen.clear()

func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root

# A screen with one button, which has the focus, and the picker over it
func _open(selected := "") -> DeckPicker:
	var screen := Control.new()
	var button := Button.new()
	screen.add_child(button)
	_root().add_child(screen)
	button.grab_focus()
	return DeckPicker.open(screen, "Play this deck", selected, func(path: String): _chosen.append(path))

func _key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		_root().push_input(event)

func test_the_decks_on_the_list_are_legal_and_share_no_hero() -> void:
	var lists := DeckCatalog.DECKS.map(func(entry: Dictionary): return load(DeckCatalog.path(entry)))
	for deck: DeckList in lists:
		assert_eq(deck.problems(), [] as Array[String], deck.resource_path)
	assert_eq(GameSetup.shared_heroes(lists), [] as Array[String])
	assert_eq(lists.size(), NetHost.MAX_SEATS, "a full table can take one each")

func test_what_is_said_of_each_deck_matches_it() -> void:
	for entry in DeckCatalog.DECKS:
		var deck: DeckList = load(DeckCatalog.path(entry))
		deck.load()
		var names := (deck.heroes + deck.cards).map(func(card: CardData): return card.name)
		assert_true(entry["card"] in names, entry["card"])
		var words: String = entry["plan"] + entry["watch"] + entry["why"]
		for card: CardData in CardDatabase.cards:
			if card.name in words:
				assert_true(card.name in names, "%s is not in %s" % [card.name, entry["name"]])
	# The numbers written in the texts
	var heroes := func(file: String, stat: String) -> int:
		var deck: DeckList = load(DeckCatalog.DIR + file + ".tres")
		deck.load()
		return deck.heroes.reduce(func(sum: int, hero: CardData): return sum + hero.get(stat), 0)
	assert_eq(heroes.call("captains", "threat_cost"), 29)
	assert_eq(heroes.call("mirkwood_tatico", "willpower"), 4)

func test_spheres_are_those_of_the_heroes() -> void:
	assert_eq(DeckCatalog.spheres(load(DeckCatalog.DIR + "solo_revised_core.tres")), ["Leadership", "Spirit", "Lore"] as Array[String])
	assert_eq(DeckCatalog.spheres(load(DeckCatalog.DIR + "mirkwood_tatico.tres")), ["Tactics"] as Array[String])

func test_it_opens_on_the_deck_in_use_or_the_first() -> void:
	var picker := _open()
	assert_eq(picker.deck_path, DeckCatalog.default_deck())
	assert_true(picker.rows[0].has_focus())
	picker.get_parent().free()
	picker = _open(DeckCatalog.DIR + "captains.tres")
	assert_eq(picker.deck_path, DeckCatalog.DIR + "captains.tres")
	assert_true(picker.rows[1].button_pressed)
	picker.get_parent().free()

func test_arrows_walk_the_list_and_enter_takes_the_deck() -> void:
	var picker := _open()
	var screen := picker.get_parent()
	await (Engine.get_main_loop() as SceneTree).process_frame
	_key(KEY_DOWN)
	assert_eq(picker.deck_path, DeckCatalog.path(DeckCatalog.DECKS[1]))
	assert_eq(picker.shown_card.name, "Faramir")
	_key(KEY_ENTER)
	assert_eq(_chosen, [DeckCatalog.path(DeckCatalog.DECKS[1])] as Array[String])
	screen.free()

func test_escape_gives_the_screen_back() -> void:
	var picker := _open()
	var screen := picker.get_parent()
	var button: Button = screen.get_child(0)
	assert_false(button.visible)
	_key(KEY_ESCAPE)
	assert_true(button.visible)
	assert_true(button.has_focus())
	assert_eq(screen.get_child_count(), 1)
	assert_eq(_chosen, [] as Array[String])
	screen.free()

# The window the game is laid out for (stretch mode canvas_items)
func test_every_deck_fits_the_screen() -> void:
	var picker := _open()
	var screen: Control = picker.get_parent()
	screen.size = Vector2(1152, 648)
	for entry in DeckCatalog.DECKS:
		picker.select(DeckCatalog.path(entry))
		for i in 3:
			await (Engine.get_main_loop() as SceneTree).process_frame
		var needs := picker._page.get_combined_minimum_size()
		assert_true(needs.x <= 1152 and needs.y <= 648, "%s needs %s" % [entry["name"], needs])
	screen.free()
