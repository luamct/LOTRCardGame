extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func test_phases_in_order() -> void:
	var phases: Array = []
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	for event in game.engine.events:
		if event["type"] == &"phase_started":
			phases.append(event["phase"])
	assert_eq(phases, [0, 1, 2, 3, 4, 5, 6, 0].map(func(i): return i + 1))

func test_refresh_readies_and_raises_threat() -> void:
	var threat := game.state.players[0].threat
	# Resource, planning and the window that opens the quest phase pass; then all heroes commit
	game.players[0].answers = [{"type": "pass"}, {"type": "pass"}, {"type": "pass"}, game.state.heroes(0).map(func(c): return c.id)]
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	for hero in game.state.heroes(0):
		assert_false(hero.exhausted)
	var raised_by_quest := 0
	for event in game.engine.events:
		if event["type"] == &"quest_resolved":
			raised_by_quest = maxi(event["threat"] - event["willpower"], 0)
	assert_eq(game.state.players[0].threat, threat + raised_by_quest + 1)

func test_end_of_round_modifier_expires() -> void:
	var hero := game.state.heroes(0)[0]
	game.engine.add_modifier(hero, &"attack", 1, Modifier.Duration.END_OF_ROUND)
	game.advance_to_phase(GameState.Phase.REFRESH)
	assert_eq(game.engine.stat(hero, &"attack"), hero.definition.attack + 1)
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_eq(game.engine.stat(hero, &"attack"), hero.definition.attack)

func test_wrong_player_cannot_answer() -> void:
	assert_ne(game.engine.submit(1, {"type": "pass"}), "")

func test_save_and_replay_rebuild_the_same_state() -> void:
	# Resource, planning and the window that opens the quest phase pass; then all heroes commit
	game.players[0].answers = [{"type": "pass"}, {"type": "pass"}, {"type": "pass"}, game.state.heroes(0).map(func(c): return c.id)]
	game.advance_to_phase(GameState.Phase.PLANNING, 3)
	var save: Dictionary = str_to_var(var_to_str(game.engine.to_save()))
	var copy := GameEngine.from_save(save)
	assert_eq(copy.state.round_number, 3)
	assert_eq(copy.state.phase, game.state.phase)
	assert_eq(copy.state.players[0].threat, game.state.players[0].threat)
	for zone in [GameState.Zone.HAND, GameState.Zone.DECK, GameState.Zone.PLAY_AREA]:
		assert_eq(copy.state.zone(zone, 0), game.state.zone(zone, 0))
	assert_eq(copy.state.zone(GameState.Zone.STAGING_AREA), game.state.zone(GameState.Zone.STAGING_AREA))
	assert_eq(copy.history.size(), game.engine.history.size())
