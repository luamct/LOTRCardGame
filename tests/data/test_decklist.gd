extends TestCase

# Reading a RingsDB list and checking it against the deckbuilding rules

const DECKS := "res://assets/resources/decks/"
const HEROES := "Beravor (Core Set)\nÉowyn (Core Set)\nThéodred (Core Set)\n"

func _entry(amount: int, card_name: String) -> String:
	return "%dx  %s (Core Set)\n" % [amount, card_name]

# 51 cards, 3 copies of each
func _cards() -> String:
	var text := ""
	var names := []
	for card: CardData in CardDatabase.cards:
		if card.type in DeckList.DECK_TYPES and names.size() < 17:
			names.append(card.name)
			text += _entry(3, card.name)
	return text

func _deck(heroes: String, cards: String) -> DeckList:
	return DeckList.from_text("Test\n\n" + heroes + "\n" + cards)

func _assert_problem(list: DeckList, part: String) -> void:
	var problems := list.problems()
	assert_eq(problems.size(), 1, str(problems))
	assert_true(problems.any(func(p: String): return part in p), str(problems))

func test_a_legal_deck_has_no_problems() -> void:
	var list := _deck(HEROES, _cards())
	assert_eq(list.name, "Test")
	assert_eq(list.heroes.size(), 3)
	assert_eq(list.cards.size(), 51)
	assert_eq(list.problems(), [] as Array[String])

func test_one_or_two_heroes_are_legal() -> void:
	var list := _deck("Beravor (Core Set)\n", _cards())
	assert_eq(list.heroes.size(), 1)
	assert_eq(list.cards.size(), 51, "no card line is taken for a hero")
	assert_eq(list.problems(), [] as Array[String])

func test_section_titles_are_ignored() -> void:
	var list := _deck("Hero (3)\n" + HEROES + "Ally (51)\n", _cards())
	assert_eq(list.heroes.size(), 3)
	assert_eq(list.problems(), [] as Array[String])

func test_wrong_number_of_heroes() -> void:
	_assert_problem(_deck("", _cards()), "0 heroes")
	_assert_problem(_deck(HEROES + "Glóin (Core Set)\n", _cards()), "4 heroes")

func test_repeated_hero() -> void:
	_assert_problem(_deck("Beravor (Core Set)\nBeravor (Core Set)\n", _cards()), "Beravor is repeated")

func test_ally_among_the_heroes() -> void:
	_assert_problem(_deck("Beravor (Core Set)\nGandalf (Core Set)\n", _cards()), "Gandalf is not a hero")

func test_fewer_than_fifty_cards() -> void:
	_assert_problem(_deck(HEROES, _entry(3, "Gandalf")), "3 cards")

func test_exactly_fifty_cards_are_enough() -> void:
	var text := _cards().replace(_entry(3, "Faramir"), _entry(2, "Faramir"))
	var list := _deck(HEROES, text)
	assert_eq(list.cards.size(), 50)
	assert_eq(list.problems(), [] as Array[String])

func test_more_than_three_copies_even_on_separate_lines() -> void:
	_assert_problem(_deck(HEROES, _cards() + _entry(1, "Faramir")), "4 copies of Faramir")

func test_cards_that_are_not_for_a_player_deck() -> void:
	_assert_problem(_deck(HEROES, _cards() + _entry(1, "Forest Spider")), "Forest Spider can't be")
	_assert_problem(_deck(HEROES, _cards() + _entry(1, "Aragorn")), "Aragorn can't be")

func test_unknown_card_is_reported_and_left_out() -> void:
	var list := _deck(HEROES, _cards() + _entry(2, "Tom Bombadil"))
	assert_eq(list.cards.size(), 51)
	_assert_problem(list, "Tom Bombadil")

# The two Leadership decks are short on purpose: every seat of a game needs its own heroes
func test_the_decks_that_come_with_the_game() -> void:
	for file in DirAccess.get_files_at(DECKS):
		var list: DeckList = load(DECKS + file.trim_suffix(".remap"))
		var problems := list.problems()
		if file.begins_with("leadership"):
			assert_eq(problems.size(), 1, "%s: %s" % [file, problems])
			assert_true("16 cards" in problems[0])
		else:
			assert_eq(problems, [] as Array[String], file)

func test_every_card_of_the_core_set_is_implemented() -> void:
	for card: CardData in CardDatabase.cards:
		assert_true(CardScripts.is_implemented(card), "%s would be left out of its deck" % card.name)
