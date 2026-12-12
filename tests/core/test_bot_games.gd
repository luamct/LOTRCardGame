extends TestCase

func test_bots_finish_games_without_problems() -> void:
	for seed in range(1, 9):
		var game := BotMatch.new(seed, 0.2)
		game.play()
		assert_eq(game.problem, "", "seed %d" % seed)
		assert_true(game.engine.state.game_over, "seed %d" % seed)

func test_two_bots_play_a_two_player_game() -> void:
	var game := BotMatch.new(5, 0.1, 2)
	game.play()
	assert_eq(game.problem, "")
	assert_true(game.engine.state.game_over)

func test_a_finished_game_replays_to_the_same_end() -> void:
	var game := BotMatch.new(10)
	game.play()
	var copy := GameEngine.from_save(str_to_var(var_to_str(game.engine.to_save())))
	assert_eq(copy.state.result, game.engine.state.result)
	assert_eq(copy.state.end_reason, game.engine.state.end_reason)
	assert_eq(copy.state.round_number, game.engine.state.round_number)
	assert_eq(copy.state.players[0].threat, game.engine.state.players[0].threat)
	for zone in [GameState.Zone.HAND, GameState.Zone.DISCARD, GameState.Zone.PLAY_AREA]:
		assert_eq(copy.state.zone(zone, 0), game.engine.state.zone(zone, 0))
	assert_eq(copy.state.zone(GameState.Zone.VICTORY_DISPLAY), game.engine.state.zone(GameState.Zone.VICTORY_DISPLAY))
