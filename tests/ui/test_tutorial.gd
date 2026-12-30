extends TestCase

# The tutorial's texts and first round against the rules, without the table. The whole
# of it, on the real table, is played by tools/tutorial_run.gd.

const SETTINGS := "user://test_tutorial.cfg"

func before_each() -> void:
	_forget()

func _forget() -> void:
	if FileAccess.file_exists(SETTINGS):
		DirAccess.remove_absolute(SETTINGS)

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

func test_the_numbers_the_first_round_talks_about() -> void:
	var game := _start()
	assert_eq(game.state.players[0].threat, 27)
	game.advance_to_phase(GameState.Phase.PLANNING)
	var play: Dictionary = game.engine.pending.options.filter(func(option: Dictionary):
		return option["type"] == "play" and game.state.card(option["card"]).definition.name == "Henamarth Riversong")[0]
	assert_eq(game.answer(play), "")
	game.advance_to_decision(&"commit")
	assert_eq(game.engine.staging_threat(), 3)
	assert_eq(game.answer_cards(["Éowyn", "Théodred", "Henamarth Riversong"]), "")
	assert_eq(game.pending_kind(), &"theodred")
	game.answer_cards(["Théodred"])
	game.advance_to_decision(&"travel")
	assert_eq(game.engine.staging_threat(), 5)
	assert_eq(game.events_of(&"quest_resolved")[0]["willpower"], 6)
	assert_eq(game.state.current_quest().progress, 1)
	game.answer_cards(["Old Forest Road"])
	assert_eq(game.pending_kind(), &"ready_character")
	game.answer_cards(["Théodred"])
	game.advance_to_decision(&"defend")
	var spider := game.engine.find_in_play("Forest Spider")
	assert_eq(game.engine.stat(spider, &"attack"), 3)
	game.answer_cards(["Beravor"])
	assert_eq(game.engine.find_in_play("Beravor").damage, 1)
	game.advance_to_decision(&"attack_target")
	game.answer_cards(["Forest Spider"])
	assert_eq(spider.damage, 1)
	assert_eq(game.engine.stat(spider, &"hit_points") - spider.damage, 3)
	game.advance_to_phase(GameState.Phase.PLANNING, 2)
	assert_eq(game.state.players[0].threat, 28)
	assert_eq(game.engine.find_in_play("Théodred").resources, 3)

func test_every_lesson_and_tip_is_well_formed() -> void:
	for lessons: Array[Lesson] in [TutorialLessons.all(), FirstTips.all()]:
		var ids := {}
		for lesson in lessons:
			assert_false(ids.has(lesson.id), "%s is there twice" % lesson.id)
			ids[lesson.id] = true
			assert_true(lesson.on.has("event") != lesson.on.has("decision"), "%s needs one trigger" % lesson.id)
			assert_false(lesson.pages.is_empty() and lesson.task.is_empty(), "%s says nothing" % lesson.id)
			assert_eq(lesson.task.has("allow"), lesson.task.has("why"), "%s: a refusal needs a reason" % lesson.id)
			for said: Dictionary in lesson.pages + ([lesson.task] if not lesson.task.is_empty() else []):
				assert_eq(said["text"].count("*") % 2, 0, said["text"])
				if said.has("picture"):
					assert_not_null(CardDatabase.card_by_name(said["picture"]), said["picture"])
	var tips := FirstTips.all().map(func(tip: Lesson): return tip.id)
	for lesson in TutorialLessons.all():
		for tip in lesson.teaches:
			assert_true(tip in tips, "%s teaches %s, which is no tip" % [lesson.id, tip])

func test_tips_are_remembered_on_disk() -> void:
	var path_before := FirstTips.settings_path
	FirstTips.settings_path = SETTINGS
	FirstTips.forget_what_was_read()
	assert_true(FirstTips.enabled)
	assert_false(FirstTips.was_seen(&"surge"))
	FirstTips.mark_seen(&"surge")
	FirstTips.set_enabled(false)
	FirstTips.forget_what_was_read()
	assert_true(FirstTips.was_seen(&"surge"))
	assert_false(FirstTips.was_seen(&"doomed"))
	assert_false(FirstTips.enabled)
	FirstTips.settings_path = path_before
	FirstTips.forget_what_was_read()
	_forget()

func test_the_note_goes_beside_what_it_is_about() -> void:
	var screen := Vector2(1152, 648)
	var size := Vector2(340, 160)
	for target: Rect2 in [Rect2(20, 14, 90, 90), Rect2(950, 20, 90, 120), Rect2(500, 300, 100, 140), Rect2(900, 560, 200, 70)]:
		var note := Rect2(CoachBubble.place(size, [target], [], screen), size)
		assert_false(note.intersects(target), "over %s" % target)
		assert_true(Rect2(Vector2.ZERO, screen).encloses(note), "off screen for %s" % target)
	assert_eq(CoachBubble.place(size, [], [], screen), (screen - size) * 0.5)
