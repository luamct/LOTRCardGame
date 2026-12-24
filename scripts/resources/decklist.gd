class_name DeckList
extends Resource

# A player's heroes and deck, read from a text list in the RingsDB format: the title, the
# heroes one per line ("Beravor (Core Set)"), then the cards ("3x  Gandalf (Core Set)").
# Other lines (blank ones, section titles such as "Ally (15)") are ignored.

const MAX_HEROES := 3
const MIN_CARDS := 50
const MAX_COPIES := 3
const DECK_TYPES := ["Ally", "Attachment", "Event"]

var name: String
var heroes: Array[CardData]
# Names in the list that no card has; they are left out of the deck
var unknown: Array[String]
@export var cards: Array[CardData]

@export_multiline var decklist: String

static func from_text(text: String) -> DeckList:
	var list := DeckList.new()
	list.decklist = text
	list.load()
	return list

func load():
	if cards.size() == 0:
		parse_decklist()

	return cards

# What makes the deck illegal by the deckbuilding rules, a sentence each; empty when it is
# legal. Heroes shared with another player are the table's matter (GameSetup.shared_heroes)
func problems() -> Array[String]:
	self.load()
	var found: Array[String] = []
	for card_name in unknown:
		found.append("no card is named %s" % card_name)

	if heroes.is_empty() or heroes.size() > MAX_HEROES:
		found.append("it has %d heroes, and a deck has 1 to %d" % [heroes.size(), MAX_HEROES])
	var hero_names := {}
	for hero in heroes:
		if hero.type != "Hero":
			found.append("%s is not a hero" % hero.name)
		elif hero_names.has(hero.name):
			found.append("the hero %s is repeated" % hero.name)
		hero_names[hero.name] = true

	if cards.size() < MIN_CARDS:
		found.append("it has %d cards, and the minimum is %d" % [cards.size(), MIN_CARDS])
	var copies := {}
	for card in cards:
		copies[card] = copies.get(card, 0) + 1
	for card: CardData in copies:
		if card.type not in DECK_TYPES:
			found.append("%s can't be in a player deck (%s)" % [card.name, card.type])
		elif copies[card] > MAX_COPIES:
			found.append("it has %d copies of %s, and the maximum is %d" % [copies[card], card.name, MAX_COPIES])
	return found

# The name in a hero line, or "" when the line is something else
func parse_hero(hero_line: String) -> String:
	var regex = RegEx.new()
	regex.compile("^\\s*(.+?)\\s+\\((.*?)\\)\\s*$")
	var result = regex.search(hero_line)
	if result == null or result.get_string(2).is_valid_int():
		return ""
	return result.get_string(1)

func parse_card(card_line: String) -> Dictionary:
	var regex = RegEx.new()
	regex.compile("(\\d+)x\\s+(.*?)\\s+\\((.*?)\\)")
	var result = regex.search(card_line)
	if result == null:
		return {}

	return {
		"amount": int(result.get_string(1)),
		"name": result.get_string(2)
	}

func parse_decklist():
	heroes.clear()
	unknown.clear()
	var lines = decklist.split("\n")
	name = lines[0]

	var in_deck := false
	for line in lines.slice(1):
		var entry: Dictionary = parse_card(line)
		if not entry.is_empty():
			in_deck = true
			_add(entry["name"], entry["amount"], cards)
		elif not in_deck:
			var hero_name := parse_hero(line)
			if hero_name != "":
				_add(hero_name, 1, heroes)

func _add(card_name: String, amount: int, to: Array[CardData]) -> void:
	var card: CardData = CardDatabase.cards_by_name.get(card_name)
	if card == null:
		unknown.append(card_name)
		return
	for i in amount:
		to.append(card)
