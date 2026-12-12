extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_until(func(): return game.engine.pending.type == Decision.Type.SELECT_CARDS)

func _total_willpower(cards: Array[CardState]) -> int:
	var total := 0
	for card in cards:
		total += game.engine.stat(card, &"willpower")
	return total

func _top_encounter_threat() -> int:
	var top := game.state.card(game.state.zone(GameState.Zone.ENCOUNTER_DECK)[0])
	if top.is_type("Enemy") or top.is_type("Location"):
		return game.engine.stat(top, &"threat")
	return 0

func _commit(cards: Array[CardState]) -> void:
	assert_eq(game.answer(cards.map(func(c): return c.id)), "")

func _resolve() -> void:
	game.advance_until(func(): return game.state.phase == GameState.Phase.TRAVEL)

func test_commit_exhausts_and_marks() -> void:
	var heroes := game.state.heroes(0)
	_commit(heroes)
	for hero in heroes:
		assert_true(hero.exhausted)
		assert_true(hero.committed)

func test_only_ready_characters_can_commit() -> void:
	assert_eq(game.engine.pending.options.size(), game.state.characters(0).size())
	assert_ne(game.answer([999]), "")

func test_willpower_wins_adds_progress() -> void:
	var heroes := game.state.heroes(0)
	var expected := _total_willpower(heroes) - game.engine.staging_threat() - _top_encounter_threat()
	_commit(heroes)
	_resolve()
	var quest := game.state.current_quest()
	assert_eq(quest.progress, clampi(expected, 0, quest.definition.quest_points))

func test_threat_wins_raises_threat() -> void:
	var threat_before := game.state.players[0].threat
	var expected := game.engine.staging_threat() + _top_encounter_threat()
	_commit([])
	_resolve()
	assert_eq(game.state.players[0].threat, threat_before + expected)
	assert_eq(game.state.current_quest().progress, 0)

func test_committed_cleared_after_resolution() -> void:
	_commit(game.state.heroes(0))
	_resolve()
	for hero in game.state.heroes(0):
		assert_false(hero.committed)
		assert_true(hero.exhausted)

func test_staging_reveals_one_card_per_player() -> void:
	var deck_before := game.state.zone(GameState.Zone.ENCOUNTER_DECK).size()
	_commit([])
	_resolve()
	assert_eq(game.state.zone(GameState.Zone.ENCOUNTER_DECK).size(), deck_before - 1)

func test_treachery_goes_to_discard() -> void:
	var deck := game.state.zone(GameState.Zone.ENCOUNTER_DECK)
	var treachery_index := deck.find(deck.filter(func(id): return game.state.card(id).is_type("Treachery"))[0])
	var treachery := game.state.card(deck[treachery_index])
	deck.remove_at(treachery_index)
	deck.push_front(treachery.id)
	_commit([])
	_resolve()
	assert_eq(treachery.zone, GameState.Zone.ENCOUNTER_DISCARD)

func test_modifier_counts_in_willpower() -> void:
	var hero := game.state.heroes(0)[0]
	game.engine.add_modifier(hero, &"willpower", 2, Modifier.Duration.END_OF_PHASE)
	assert_eq(game.engine.stat(hero, &"willpower"), hero.definition.willpower + 2)
	_commit([hero])
	assert_eq(game.engine.committed_willpower(), hero.definition.willpower + 2)

func test_end_of_phase_modifier_expires() -> void:
	var hero := game.state.heroes(0)[0]
	game.engine.add_modifier(hero, &"willpower", 2, Modifier.Duration.END_OF_PHASE)
	_commit([])
	_resolve()
	assert_eq(game.engine.stat(hero, &"willpower"), hero.definition.willpower)
