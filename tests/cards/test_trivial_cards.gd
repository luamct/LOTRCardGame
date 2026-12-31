extends TestCase

# The player cards marked trivial in cards/catalog.json

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func _play(card: CardState) -> String:
	return game.answer({"type": "play", "card": card.id})

func _playable(card: CardState) -> bool:
	return game.engine.legal_actions(0).any(func(o: Dictionary): return o["type"] == "play" and o["card"] == card.id)

func _pay(hero_name: String, amount: int) -> void:
	game.engine.add_resources(game.hero(hero_name), amount)
	game.reopen_action_window()

func test_gimli_gets_attack_for_each_damage() -> void:
	var gimli := game.create("Gimli", GameState.Zone.PLAY_AREA)
	assert_eq(game.engine.stat(gimli, &"attack"), 2)
	game.engine.deal_damage(gimli, 3)
	assert_eq(game.engine.stat(gimli, &"attack"), 5)

func test_longbeard_orc_slayer_damages_only_orcs() -> void:
	var orcs := game.put_encounter("Dol Guldur Orcs", GameState.Zone.STAGING_AREA)
	var spider := game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	var slayer := game.create("Longbeard Orc Slayer")
	_pay("Théodred", 4)
	assert_eq(_play(slayer), "")
	game.answer("Use Longbeard Orc Slayer")
	assert_eq(slayer.zone, GameState.Zone.PLAY_AREA)
	assert_eq(orcs.damage, 1)
	assert_eq(spider.damage, 0)

func test_ever_vigilant_readies_an_exhausted_ally() -> void:
	var ally := game.create("Gléowine", GameState.Zone.PLAY_AREA)
	var vigilant := game.create("Ever Vigilant")
	_pay("Théodred", 1)
	assert_false(_playable(vigilant), "nothing to ready")
	game.engine.exhaust(ally)
	game.reopen_action_window()
	assert_eq(_play(vigilant), "")
	game.answer([ally.id])
	assert_false(ally.exhausted)
	assert_eq(vigilant.zone, GameState.Zone.DISCARD)

func test_grim_resolve_readies_every_character() -> void:
	var ally := game.create("Gléowine", GameState.Zone.PLAY_AREA)
	var beravor := game.hero("Beravor")
	game.engine.exhaust(ally)
	game.engine.exhaust(beravor)
	var resolve := game.create("Grim Resolve")
	_pay("Théodred", 5)
	assert_eq(_play(resolve), "")
	assert_false(ally.exhausted)
	assert_false(beravor.exhausted)

func test_blade_mastery_lasts_until_the_end_of_the_phase() -> void:
	var gimli := game.create("Gimli", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(gimli, 1)
	var mastery := game.create("Blade Mastery")
	game.reopen_action_window()
	var beravor := game.hero("Beravor")
	assert_eq(_play(mastery), "")
	game.answer([beravor.id])
	assert_eq(game.engine.stat(beravor, &"attack"), 3)
	assert_eq(game.engine.stat(beravor, &"defense"), 3)
	game.answer({"type": "pass"})
	game.advance_to_phase(GameState.Phase.QUEST)
	assert_eq(game.engine.stat(beravor, &"attack"), 2)
	assert_eq(game.engine.stat(beravor, &"defense"), 2)

func test_citadel_plate_adds_four_hit_points() -> void:
	var beravor := game.hero("Beravor")
	game.engine.attach(game.create("Citadel Plate"), beravor, 0)
	assert_eq(game.engine.stat(beravor, &"hit_points"), 8)
	game.engine.deal_damage(beravor, 6)
	assert_eq(beravor.zone, GameState.Zone.PLAY_AREA)

func test_dwarven_axe_gives_more_attack_to_dwarves() -> void:
	var beravor := game.hero("Beravor")
	var gimli := game.create("Gimli", GameState.Zone.PLAY_AREA)
	game.engine.attach(game.create("Dwarven Axe"), beravor, 0)
	game.engine.attach(game.create("Dwarven Axe"), gimli, 0)
	assert_eq(game.engine.stat(beravor, &"attack"), 2 + 1)
	assert_eq(game.engine.stat(gimli, &"attack"), 2 + 2)

func test_restricted_attachments_cannot_go_on_a_hero_with_two() -> void:
	var beravor := game.hero("Beravor")
	game.engine.attach(game.create("Citadel Plate"), beravor, 0)
	game.engine.attach(game.create("Dwarven Axe"), beravor, 0)
	var axe := game.create("Dwarven Axe")
	var targets := game.engine.script_of(axe).attach_targets(game.engine, axe)
	assert_false(beravor in targets)
	assert_true(game.hero("Éowyn") in targets)

func test_lorien_guide_puts_progress_on_the_active_location() -> void:
	game.create("Lórien Guide", GameState.Zone.PLAY_AREA)
	var road := game.put_encounter("Old Forest Road", GameState.Zone.ACTIVE_LOCATION)
	game.answer({"type": "pass"})
	game.advance_to_decision(&"commit")
	var guide := game.card_named("Lórien Guide", GameState.Zone.PLAY_AREA, 0)
	game.answer([guide.id])
	game.answer("Use Lórien Guide")
	assert_eq(road.progress, 1)

func test_favor_of_the_lady_adds_willpower() -> void:
	var eowyn := game.hero("Éowyn")
	var favor := game.create("The Favor of the Lady")
	_pay("Éowyn", 2)
	assert_eq(_play(favor), "")
	game.answer([eowyn.id])
	assert_eq(favor.attached_to, eowyn.id)
	assert_eq(game.engine.stat(eowyn, &"willpower"), 4 + 1)

func test_power_in_the_earth_lowers_a_location_threat() -> void:
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	var printed := game.engine.stat(road, &"threat")
	var staging := game.engine.staging_threat()
	var power := game.create("Power in the Earth")
	_pay("Éowyn", 1)
	assert_eq(_play(power), "")
	if game.pending_kind() == &"attach_target":
		game.answer([road.id])
	assert_eq(power.attached_to, road.id)
	assert_eq(game.engine.stat(road, &"threat"), printed - 1)
	assert_eq(game.engine.staging_threat(), staging - 1)

func test_lore_of_imladris_heals_all_damage() -> void:
	var beravor := game.hero("Beravor")
	var lore := game.create("Lore of Imladris")
	_pay("Beravor", 2)
	assert_false(_playable(lore), "nobody is damaged")
	game.engine.deal_damage(beravor, 3)
	game.reopen_action_window()
	assert_eq(_play(lore), "")
	game.answer([beravor.id])
	assert_eq(beravor.damage, 0)

func test_loriens_wealth_draws_three() -> void:
	var wealth := game.create("Lórien's Wealth")
	_pay("Beravor", 3)
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	assert_eq(_play(wealth), "")
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand - 1 + 3)

func test_beorns_hospitality_heals_every_hero_of_a_player() -> void:
	var beravor := game.hero("Beravor")
	var eowyn := game.hero("Éowyn")
	game.engine.deal_damage(beravor, 2)
	game.engine.deal_damage(eowyn, 1)
	var hospitality := game.create("Beorn's Hospitality")
	_pay("Beravor", 5)
	assert_eq(_play(hospitality), "")
	assert_eq(beravor.damage, 0)
	assert_eq(eowyn.damage, 0)

func test_self_preservation_heals_two_on_its_host() -> void:
	var beravor := game.hero("Beravor")
	var preservation := game.create("Self Preservation")
	game.engine.attach(preservation, beravor, 0)
	game.reopen_action_window()
	assert_false(game.engine.script_of(preservation).get_actions(game.engine, preservation).has("heal"), "host is not damaged")
	game.engine.deal_damage(beravor, 3)
	game.reopen_action_window()
	assert_eq(game.answer({"type": "activate", "card": preservation.id, "action": "heal"}), "")
	assert_eq(beravor.damage, 1)
	assert_true(preservation.exhausted)
