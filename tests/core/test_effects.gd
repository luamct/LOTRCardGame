extends TestCase

# state.resolving and the events effect_started / effect_ended: what the table holds up
# while the text of a card in play happens

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func _names() -> Array:
	return game.state.resolving.map(func(entry: Dictionary): return game.state.card(entry["card"]).definition.name)

func _started(card: CardState) -> int:
	return game.events_of(&"effect_started").filter(func(event: Dictionary): return event["card"] == card.id).size()

func test_a_forced_effect_resolves_until_its_target_is_chosen() -> void:
	game.advance_to_phase(GameState.Phase.TRAVEL)
	var enemy := game.put_encounter("Hummerhorns", GameState.Zone.STAGING_AREA)
	game.state.players[0].threat = 45
	game.advance_to_decision(&"damage_hero")
	assert_eq(_names(), ["Hummerhorns"])
	game.answer([game.state.heroes(0)[0].id])
	assert_eq(_names(), [])
	assert_eq(_started(enemy), 1)

func test_when_revealed_waits_for_the_choice_with_its_card_held_up() -> void:
	game.stack_encounter("Dol Guldur Orcs")
	game.advance_to_decision(&"commit")
	game.answer(game.state.heroes(0).map(func(hero: CardState): return hero.id))
	game.advance_to_decision(&"damage_character")
	assert_eq(_names(), ["Dol Guldur Orcs"])
	game.answer([game.state.heroes(0)[0].id])
	assert_eq(_names(), [])

func test_a_treachery_is_set_aside_and_not_shown_twice() -> void:
	var driven := game.stack_encounter("Driven by Shadow")
	game.advance_to_phase(GameState.Phase.TRAVEL)
	assert_eq(driven.zone, GameState.Zone.ENCOUNTER_DISCARD)
	assert_eq(_started(driven), 0)

func test_a_shadow_effect_is_held_up() -> void:
	game.setup_attack("East Bight Patrol", "Dol Guldur Orcs")
	game.answer([])
	var shadow := game.events_of(&"shadow_revealed")[-1]["card"] as int
	assert_eq(_started(game.state.card(shadow)), 1)
	assert_eq(_names(), [])

# Gladden Fields does something each refresh only while it is the active location
func test_a_text_that_does_nothing_is_not_announced() -> void:
	var location := game.put_encounter("Gladden Fields", GameState.Zone.STAGING_AREA)
	if location == null:
		location = game.engine.create_card(CardDatabase.card_by_name("Gladden Fields"), -1, GameState.Zone.STAGING_AREA)
	var run := func(): game.engine.resolve_effect(location, game.engine.script_of(location).before_refresh.bind(game.engine, location))
	run.call()
	assert_eq(_started(location), 0)
	game.engine.move_card(location, GameState.Zone.ACTIVE_LOCATION)
	run.call()
	assert_eq(_started(location), 1)

func test_the_effects_of_an_eliminated_player_end() -> void:
	game = GameFixture.multi(2)
	game.advance_to_phase(GameState.Phase.PLANNING)
	var hero := game.state.heroes(0)[0]
	var track = game.engine._tracks[0]
	game.engine._current = track
	game.engine.begin_effect(hero)
	game.engine._current = game.engine._main
	assert_eq(game.state.resolving.size(), 1)
	game.engine.eliminate(0, "test")
	assert_eq(game.state.resolving.size(), 0)
