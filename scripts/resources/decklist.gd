class_name DeckList
extends Resource

var name: String
var heroes: Array[CardData]
@export var cards: Array[CardData]

@export_multiline var decklist: String

func load():
	if cards.size() == 0:
		parse_decklist()
	
	return cards

func parse_hero(hero_line: String) -> String:
	var regex = RegEx.new()
	regex.compile("(.*?)\\s+\\((.*?)\\)")
	var result = regex.search(hero_line)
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
	var lines = decklist.split("\n")
	name = lines[0]

	for line in lines.slice(2, 5):
		heroes.append(CardDatabase.card_by_name(parse_hero(line)))

	for line in lines.slice(5):
		var entry: Dictionary = parse_card(line)
		if entry.is_empty():
			continue

		var card: CardData = CardDatabase.card_by_name(entry["name"])
		for i in entry["amount"]:
			cards.append(card)
