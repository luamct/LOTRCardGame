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
	game.answer("Use Gandalf")
	assert_eq(game.pending_kind(), &"gandalf")
	game.answer("Reduce your threat by 5")
	assert_eq(game.state.players[0].threat, threat - 5)
	game.advance_to_phase(GameState.Phase.QUEST)
	assert_eq(gandalf.zone, GameState.Zone.HAND)

# The quest phase opens with an action window before anyone commits (Rules Reference,
# 3.1): an ally Sneak Attack puts into play there can quest, and goes back to the hand
# at the end of the quest phase
func test_sneak_attack_gandalf_at_the_start_of_the_quest_phase_can_quest() -> void:
	var sneak := game.put_in_hand("Sneak Attack")
	var gandalf := game.put_in_hand("Gandalf")
	game.engine.add_resources(game.hero("Théodred"), 1)
	assert_true(game.advance_until(func(): return game.pending_kind() == &"action_window" \
		and game.state.phase == GameState.Phase.QUEST))
	assert_eq(game.engine.pending.context["step"], &"quest_start", "the first window of the quest phase")
	assert_eq(_play(sneak), "")
	if game.pending_kind() == &"sneak_attack":
		game.answer_cards(["Gandalf"])
	game.answer("Use Gandalf")
	game.answer("Reduce your threat by 5")
	assert_eq(gandalf.zone, GameState.Zone.PLAY_AREA)
	assert_eq(game.answer({"type": "pass"}), "")
	assert_eq(game.pending_kind(), &"commit")
	assert_eq(game.answer([gandalf.id]), "")
	assert_true(gandalf.committed, "Gandalf quests")
	assert_true(game.advance_to_phase(GameState.Phase.TRAVEL))
	var resolved := game.events_of(&"quest_resolved")
	assert_eq(resolved[-1]["willpower"], 4, "his willpower counted")
	assert_eq(gandalf.zone, GameState.Zone.HAND, "back to the hand at the end of the quest phase")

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
	game.answer("Use Northern Tracker")
	assert_eq(road.progress, 1)

func test_any_player_may_trigger_eowyn_once_a_round_from_their_own_hand() -> void:
	var two := GameFixture.multi(2)
	assert_true(two.advance_until(func(): return two.state.phase == GameState.Phase.PLANNING and two.engine.pending_for(1) != null))
	var eowyn := two.card_named("Éowyn", GameState.Zone.PLAY_AREA, 0)
	var theirs := {"type": "activate", "card": eowyn.id, "action": "discard"}
	assert_true(theirs in two.engine.pending_for(1).options, "the other player may use Éowyn's action")
	var hands := [two.state.zone(GameState.Zone.HAND, 0).size(), two.state.zone(GameState.Zone.HAND, 1).size()]
	var willpower := two.engine.stat(eowyn, &"willpower")
	assert_eq(two.engine.submit(1, theirs), "")
	var discard := two.engine.pending_for(1)
	assert_eq(discard.kind, &"discard")
	assert_eq(two.engine.submit(1, [discard.options[0]]), "")
	assert_eq(two.engine.stat(eowyn, &"willpower"), willpower + 1)
	assert_eq(two.state.zone(GameState.Zone.HAND, 1).size(), hands[1] - 1, "the card comes from the hand of who triggered it")
	assert_eq(two.state.zone(GameState.Zone.HAND, 0).size(), hands[0])
	assert_false(theirs in two.engine.pending_for(1).options, "once a round for each player")
	assert_true(theirs in two.engine.pending_for(0).options, "her controller still may")
