extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func _play(card: CardState) -> String:
	return game.answer({"type": "play", "card": card.id})

func _activate(card: CardState, action: String) -> String:
	return game.answer({"type": "activate", "card": card.id, "action": action})

func test_attachment_asks_for_a_target_and_boosts_it() -> void:
	var stone := game.put_in_hand("Celebrían's Stone")
	game.engine.add_resources(game.hero("Théodred"), 2)
	game.reopen_action_window()
	assert_eq(_play(stone), "")
	assert_eq(game.pending_kind(), &"attach_target")
	var eowyn := game.hero("Éowyn")
	game.answer([eowyn.id])
	assert_eq(stone.zone, GameState.Zone.ATTACHED)
	assert_eq(stone.attached_to, eowyn.id)
	assert_eq(game.engine.stat(eowyn, &"willpower"), 4 + 2)

func test_attachments_are_discarded_with_their_host() -> void:
	var eowyn := game.hero("Éowyn")
	var stone := game.put_in_hand("Celebrían's Stone")
	game.engine.attach(stone, eowyn, 0)
	game.engine.deal_damage(eowyn, 3)
	assert_eq(stone.zone, GameState.Zone.DISCARD)

func test_steward_of_gondor_adds_two_resources() -> void:
	var theodred := game.hero("Théodred")
	var steward := game.put_in_hand("Steward of Gondor")
	game.engine.attach(steward, theodred, 0)
	game.reopen_action_window()
	var before := theodred.resources
	assert_eq(_activate(steward, "resources"), "")
	assert_eq(theodred.resources, before + 2)
	assert_true(steward.exhausted)

func test_unexpected_courage_readies_the_hero() -> void:
	var beravor := game.hero("Beravor")
	var courage := game.put_in_hand("Unexpected Courage")
	game.engine.attach(courage, beravor, 0)
	game.engine.exhaust(beravor)
	game.answer({"type": "pass"})
	game.advance_to_phase(GameState.Phase.QUEST)
	game.answer([])
	assert_eq(_activate(courage, "ready"), "")
	assert_false(beravor.exhausted)

func test_galadhrims_greeting_reduces_threat_and_is_discarded() -> void:
	var greeting := game.put_in_hand("The Galadhrim's Greeting")
	game.engine.add_resources(game.hero("Éowyn"), 3)
	game.reopen_action_window()
	var threat := game.state.players[0].threat
	assert_eq(_play(greeting), "")
	game.answer("Reduce one player's threat by 6")
	assert_eq(game.state.players[0].threat, threat - 6)
	assert_eq(greeting.zone, GameState.Zone.DISCARD)

func test_will_of_the_west_shuffles_the_discard_back_and_leaves_the_game() -> void:
	var discarded := game.put_in_hand("Forest Snare")
	game.engine.discard(discarded)
	var will := game.put_in_hand("Will of the West")
	game.engine.add_resources(game.hero("Éowyn"), 1)
	game.reopen_action_window()
	assert_eq(_play(will), "")
	assert_eq(discarded.zone, GameState.Zone.DECK)
	assert_eq(will.zone, GameState.Zone.REMOVED)

func test_sneak_attack_gandalf_comes_back_to_hand_at_end_of_phase() -> void:
	var sneak := game.put_in_hand("Sneak Attack")
	var gandalf := game.put_in_hand("Gandalf")
	game.engine.add_resources(game.hero("Théodred"), 1)
	game.reopen_action_window()
	var threat := game.state.players[0].threat
	assert_eq(_play(sneak), "")
	if game.pending_kind() == &"sneak_attack":
		game.answer_cards(["Gandalf"])
	assert_eq(gandalf.zone, GameState.Zone.PLAY_AREA)
	assert_eq(game.pending_kind(), &"gandalf")
	game.answer("Reduce your threat by 5")
	assert_eq(game.state.players[0].threat, threat - 5)
	game.advance_to_phase(GameState.Phase.QUEST)
	assert_eq(gandalf.zone, GameState.Zone.HAND)

func test_gandalf_leaves_at_the_end_of_the_round() -> void:
	var gandalf := game.put_in_play("Gandalf")
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_eq(gandalf.zone, GameState.Zone.DISCARD)

func test_eowyn_discards_for_willpower() -> void:
	var eowyn := game.hero("Éowyn")
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	assert_eq(_activate(eowyn, "discard"), "")
	game.answer([game.state.zone(GameState.Zone.HAND, 0)[0]])
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand - 1)
	assert_eq(game.engine.stat(eowyn, &"willpower"), 5)
	var actions := game.engine.legal_actions(0).filter(func(o): return o.get("card", -1) == eowyn.id)
	assert_eq(actions.size(), 0)

func test_caught_in_a_web_keeps_its_hero_exhausted_unless_paid() -> void:
	var beravor := game.hero("Beravor")
	var web := game.put_encounter("Caught in a Web", GameState.Zone.SET_ASIDE)
	game.engine.attach(web, beravor)
	game.engine.exhaust(beravor)
	game.engine.add_resources(beravor, -beravor.resources)
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_true(beravor.exhausted)
	game.engine.add_resources(beravor, 2)
	game.advance_to_decision(&"caught_in_a_web")
	game.answer("Pay 2 resources")
	assert_false(beravor.exhausted)

func test_daughter_of_the_nimrodel_heals_a_hero() -> void:
	var daughter := game.put_in_play("Daughter of the Nimrodel")
	var beravor := game.hero("Beravor")
	game.engine.deal_damage(beravor, 3)
	game.reopen_action_window()
	assert_eq(_activate(daughter, "heal"), "")
	assert_eq(beravor.damage, 1)

func test_northern_tracker_puts_progress_on_staging_locations() -> void:
	game.put_in_play("Northern Tracker")
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	game.answer({"type": "pass"})
	game.advance_to_decision(&"commit")
	var tracker := game.card_named("Northern Tracker", GameState.Zone.PLAY_AREA, 0)
	game.answer([tracker.id])
	assert_eq(road.progress, 1)
