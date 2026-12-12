extends TestCase

func card(card_name: String) -> CardData:
	return CardDatabase.card_by_name(card_name)

func test_all_cards_loaded() -> void:
	assert_eq(CardDatabase.cards.size(), 122)

func test_enemies_have_hit_points_and_engagement() -> void:
	for data: CardData in CardDatabase.cards:
		if data.type == "Enemy":
			assert_true(data.hit_points > 0, "%s has no hit points" % data.name)
			assert_true(data.engagement_cost > 0, "%s has no engagement cost" % data.name)

func test_forest_spider() -> void:
	var spider := card("Forest Spider")
	assert_eq(spider.hit_points, 4)
	assert_eq(spider.engagement_cost, 25)
	assert_eq(spider.threat, 2)
	assert_eq(spider.traits, PackedStringArray(["Creature", "Spider"]))

func test_hero_threat_cost() -> void:
	assert_eq(card("Aragorn").threat_cost, 12)
	assert_eq(card("Aragorn").threat, 0)
	assert_true(card("Aragorn").is_unique)

func test_keywords() -> void:
	assert_true(card("Legolas").has_keyword("ranged"))
	assert_true(card("Gimli").has_keyword("sentinel") == false)
	var doomed: Array = CardDatabase.cards.filter(func(c): return c.has_keyword("doomed"))
	assert_true(doomed.size() > 0)
	assert_eq(doomed[0].keywords["doomed"], 1)

func test_victory_points() -> void:
	assert_eq(card("Hummerhorns").victory_points, 5)
	assert_eq(card("Forest Spider").victory_points, 0)

func test_x_cost() -> void:
	assert_eq(card("Stand and Fight").cost, -1)

func test_locations_have_quest_points() -> void:
	assert_eq(card("Old Forest Road").quest_points, 3)

func test_passage_through_mirkwood_quest_deck() -> void:
	var scenario: ScenarioData = load("res://assets/resources/scenarios/Passage Through Mirkwood.tres")
	var stages: Array = scenario.quest_cards.map(func(q): return q.stage)
	assert_eq(stages, [1, 2, 3, 3])
	assert_eq(scenario.quest_cards[0].quest_points, 8)
	assert_eq(scenario.quest_cards[3].name, "Beorn's Path")
