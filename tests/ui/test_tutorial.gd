extends TestCase

# The tutorial's texts and its three rounds against the rules, without the table. The whole
# of it, on the real table, is played by tools/tutorial_run.gd.

func _start(seed: int = Coach.SEED) -> GameFixture:
	var game := GameFixture.new()
	game.players.append(ScriptedPlayer.new())
	game.engine.record_events = true
	var decks: Array[DeckList] = [load(Coach.DECK)]
	game.engine.start(GameSetup.new(seed, load(GameFixture.SCENARIO), decks, load(Coach.OPENING)))
	return game

func _hand(game: GameFixture) -> Array:
	return game.state.zone_cards(GameState.Zone.HAND, 0).map(func(card: CardState): return card.definition.name)

func test_the_opening_stacks_both_decks_whatever_the_seed() -> void:
	var opening: OpeningData = load(Coach.OPENING)
	for seed in [Coach.SEED, 1, 99]:
		var game := _start(seed)
		assert_ne(game.pending_kind(), &"mulligan", "the hand is chosen, so there's no mulligan")
		var hand := _hand(game)
		for card_name in opening.draws.slice(0, 7):
			assert_true(card_name in hand, card_name)
		assert_eq(hand.size(), 7)
		var top := game.state.zone_cards(GameState.Zone.ENCOUNTER_DECK).slice(0, opening.encounters.size())
		assert_eq(top.map(func(card: CardState): return card.definition.name), Array(opening.encounters))

func test_a_game_with_an_opening_comes_back_from_its_save() -> void:
	var game := _start()
	game.advance_to_phase(GameState.Phase.TRAVEL)
	var copy := GameEngine.from_save(game.engine.to_save())
	assert_eq(copy.state.snapshot_hash(), game.state.snapshot_hash())
	assert_not_null(copy.setup.opening)

# Takes this kind of action with the card: "play" or "activate"
func _act(game: GameFixture, type: String, card_name: String) -> void:
	for option: Dictionary in game.engine.pending.options:
		if option["type"] == type and game.state.card(option["card"]).definition.name == card_name:
			assert_eq(game.answer(option), "")
			return
	fail("%s can't be used to %s" % [card_name, type])

func _play_first_round(game: GameFixture) -> void:
	assert_eq(game.state.players[0].threat, 27)
	game.advance_to_phase(GameState.Phase.PLANNING)
	_act(game, "play", "Henamarth Riversong")
	game.advance_to_decision(&"commit")
	assert_eq(game.engine.staging_threat(), 3)
	assert_eq(game.answer_cards(["Éowyn", "Henamarth Riversong"]), "")
	game.advance_to_decision(&"travel")
	assert_eq(game.engine.staging_threat(), 4)
	assert_eq(game.events_of(&"quest_resolved")[0]["willpower"], 5)
	assert_eq(game.state.current_quest().progress, 1)
	game.answer([])
	game.advance_to_decision(&"defend")
	var spider := game.engine.find_in_play("Forest Spider")
	assert_eq(game.engine.stat(spider, &"attack"), 3)
	game.answer_cards(["Beravor"])
	assert_eq(game.engine.find_in_play("Beravor").damage, 2)
	game.advance_to_decision(&"attack_target")
	game.answer_cards(["Forest Spider"])
	assert_eq(game.pending_kind(), &"attackers")
	game.answer_cards(["Théodred"])
	assert_eq(spider.damage, 1)
	assert_eq(game.engine.stat(spider, &"hit_points") - spider.damage, 3)
	game.advance_to_phase(GameState.Phase.PLANNING, 2)
	assert_eq(game.state.players[0].threat, 28)

func test_the_numbers_the_first_round_talks_about() -> void:
	_play_first_round(_start())

func test_the_numbers_the_second_round_talks_about() -> void:
	var game := _start()
	_play_first_round(game)
	_play_second_round(game)

func _play_second_round(game: GameFixture) -> void:
	var eowyn := game.engine.find_in_play("Éowyn")
	assert_eq(eowyn.resources, 2)
	assert_eq(game.engine.find_in_play("Théodred").resources, 2)
	_act(game, "play", "Steward of Gondor")
	game.answer_cards(["Éowyn"])
	_act(game, "activate", "Steward of Gondor")
	assert_eq(eowyn.resources, 4)
	_act(game, "play", "Unexpected Courage")
	game.answer_cards(["Beravor"])
	assert_eq(eowyn.resources, 2)
	game.advance_to_decision(&"commit")
	assert_eq(game.engine.staging_threat(), 2)
	game.answer_cards(["Éowyn", "Théodred", "Henamarth Riversong"])
	game.answer_cards(["Théodred"])
	game.advance_to_decision(&"response")
	assert_eq(game.answer("Play A Test of Will"), "")
	game.advance_to_decision(&"travel")
	assert_eq(game.events_of(&"quest_resolved")[1]["willpower"], 6)
	assert_eq(game.state.current_quest().progress, 5)
	game.answer_cards(["Old Forest Road"])
	assert_eq(game.pending_kind(), &"ready_character")
	game.answer_cards(["Théodred"])
	game.advance_to_decision(&"defend")
	assert_eq(game.engine.stat(game.engine.find_in_play("Forest Spider"), &"attack"), 2)
	game.answer_cards(["Beravor"])
	assert_eq(game.engine.find_in_play("Beravor").damage, 2, "no more damage")
	assert_eq(game.engine.pending.context.get("step"), &"after_enemy_attacks")
	_act(game, "activate", "Unexpected Courage")
	game.advance_to_decision(&"attack_target")
	game.answer_cards(["Forest Spider"])
	game.answer_cards(["Théodred", "Beravor"])
	assert_null(game.engine.find_in_play("Forest Spider"))

func test_the_third_round_finishes_the_stage() -> void:
	var game := _start()
	_play_first_round(game)
	_play_second_round(game)
	game.advance_to_phase(GameState.Phase.PLANNING, 3)
	var hand := _hand(game)
	assert_eq(hand.count("Gandalf"), 1)
	assert_eq(game.state.current_quest().definition.quest_points - game.state.current_quest().progress, 3)
	assert_eq(game.state.active_location().definition.quest_points, 3)
	_act(game, "activate", "Steward of Gondor")
	_act(game, "play", "Gandalf")
	assert_eq(game.pending_kind(), &"gandalf")
	assert_true("Reduce your threat by 5" == game.engine.pending.options[2], "the third one")
	var threat := game.state.players[0].threat
	game.answer("Reduce your threat by 5")
	assert_eq(game.state.players[0].threat, threat - 5)
	game.advance_to_decision(&"commit")
	game.answer_cards(["Éowyn", "Gandalf", "Henamarth Riversong"])
	game.advance_until(func(): return not game.events_of(&"stage_defeated").is_empty())
	var resolved := game.events_of(&"quest_resolved")[2]
	assert_eq([resolved["willpower"], resolved["threat"]], [9, 3])
	assert_eq(game.state.round_number, 3)
	assert_eq(game.events_of(&"location_explored").size(), 1)
	var stages: Array = game.engine.setup.scenario.quest_cards.map(func(card: QuestCardData): return card.stage)
	assert_eq(stages.max(), 3, "the stages the last page counts")

func test_every_lesson_is_well_formed() -> void:
	var ids := {}
	for lesson in TutorialLessons.all():
		assert_false(ids.has(lesson.id), "%s is there twice" % lesson.id)
		ids[lesson.id] = true
		assert_true(lesson.on.has("event") != lesson.on.has("decision"), "%s needs one trigger" % lesson.id)
		assert_false(lesson.pages.is_empty() and lesson.task.is_empty(), "%s says nothing" % lesson.id)
		assert_eq(lesson.task.has("allow"), lesson.task.has("why"), "%s: a refusal needs a reason" % lesson.id)
		for said: Dictionary in lesson.pages + ([lesson.task] if not lesson.task.is_empty() else []):
			assert_eq(said["text"].count("*") % 2, 0, said["text"])
			if said.has("picture"):
				assert_not_null(CardDatabase.card_by_name(said["picture"]), said["picture"])

func test_only_the_last_page_leaves_for_the_menu() -> void:
	var pages: Array = []
	for lesson in TutorialLessons.all():
		pages.append_array(lesson.pages)
	assert_true(pages.pop_back().has("leaves"))
	assert_false(pages.any(func(page: Dictionary): return page.has("leaves")))

func test_what_the_copy_button_takes() -> void:
	var lesson: Lesson = TutorialLessons.all()[0]
	assert_eq(CoachBubble._to_copy(lesson.pages[0]), "[welcome, page 1 of 8]\nWelcome to Mirkwood\n"
		+ "You lead 3 heroes through the forest. The encounter deck is your enemy.")
	for other: Lesson in TutorialLessons.all():
		if other.task.has("allow"):
			assert_true(CoachBubble._to_copy(other.task).begins_with("[%s, task]\n" % other.id), other.id)
			assert_true(other.task["why"] in CoachBubble._to_copy(other.task))

func test_what_each_comparison_brings() -> void:
	var page: Dictionary = {}
	for lesson: Lesson in TutorialLessons.all():
		for said: Dictionary in lesson.pages:
			for outcome: Dictionary in said.get("outcomes", []):
				page = said
				assert_true(CoachBubble.STAT_ICONS.has(outcome["more"]) and CoachBubble.STAT_ICONS.has(outcome["less"]))
	assert_true("Willpower > Threat => Progress on the quest\nThreat > Willpower => Your threat increases" in CoachBubble._to_copy(page))

func test_the_note_goes_beside_what_it_is_about() -> void:
	var screen := Vector2(1152, 648)
	var size := Vector2(340, 160)
	for target: Rect2 in [Rect2(20, 14, 90, 90), Rect2(950, 20, 90, 120), Rect2(500, 300, 100, 140), Rect2(900, 560, 200, 70)]:
		var note := Rect2(CoachBubble.place(size, [target], [], screen), size)
		assert_false(note.intersects(target), "over %s" % target)
		assert_true(Rect2(Vector2.ZERO, screen).encloses(note), "off screen for %s" % target)
	assert_eq(CoachBubble.place(size, [], [], screen), (screen - size) * 0.5)
