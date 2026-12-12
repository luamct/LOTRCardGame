extends SceneTree

# Regenerates the card resources from the scraped JSON plus the curated extras.
# Usage: Godot --headless --path . -s tools/generate_cards.gd
# Existing resource UIDs and the old-model abilities are preserved.

const SET_NAME := "Revised Core Set"
const SOURCE := "res://assets/database/jsons/Revised Core Set.json"
const EXTRAS := "res://assets/database/jsons/Revised Core Set - extras.json"
const OUT_DIR := "res://assets/resources/cards/Revised Core Set/"
const SCENARIO := "res://assets/resources/scenarios/Passage Through Mirkwood.tres"
const KEYWORDS := ["sentinel", "ranged", "surge", "doomed", "restricted", "guarded"]

func _initialize() -> void:
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string(SOURCE))
	var extras: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EXTRAS))

	var count := 0
	for entry: Dictionary in entries:
		save_card(build_card(entry, extras["victory_points"]))
		count += 1

	var quest_ids: Array[int] = []
	for quest: Dictionary in extras["quests"]:
		save_card(build_quest(quest))
		quest_ids.append(int(quest["id"]))
		count += 1

	update_scenario(quest_ids)
	print("Generated %d cards" % count)
	quit()

func build_card(entry: Dictionary, victory_points: Dictionary) -> CardData:
	var card := CardData.new()
	var type: String = entry["type"]
	var text := clean_text(entry.get("text", ""))

	card.name = entry["name"]
	card.set_ = SET_NAME
	card.id = int(entry["id"])
	card.type = type
	card.quantity = int(entry.get("quantity", 1))
	card.encounter_set = entry.get("encounter_set", "")
	card.sphere = entry.get("sphere_name", "") if entry.get("sphere_name") != null else ""
	card.traits = parse_traits(entry.get("traits", ""))
	card.is_unique = entry.get("is_unique", false) == true
	card.keywords = parse_keywords(text)
	card.text = text
	card.shadow = clean_text(entry.get("shadow", ""))
	card.victory_points = int(victory_points.get(card.name, 0))

	card.willpower = to_int(entry.get("willpower"))
	card.attack = to_int(entry.get("attack"))
	card.defense = to_int(entry.get("defense"))

	match type:
		"Hero":
			card.threat_cost = to_int(entry.get("threat"))
			card.hit_points = to_int(entry.get("health"))
		"Ally":
			card.cost = parse_cost(entry.get("cost"))
			card.hit_points = to_int(entry.get("health"))
		"Event", "Attachment":
			card.cost = parse_cost(entry.get("cost"))
		"Enemy":
			card.threat = to_int(entry.get("threat"))
			card.engagement_cost = to_int(entry.get("threat_cost"))
			card.hit_points = to_int(entry.get("hitpoints"))
		"Location":
			card.threat = to_int(entry.get("threat"))
			card.quest_points = to_int(entry.get("quest_points"))
		_:
			card.threat = to_int(entry.get("threat"))

	return card

func build_quest(quest: Dictionary) -> QuestCardData:
	var card := QuestCardData.new()
	card.name = quest["name"]
	card.set_ = SET_NAME
	card.id = int(quest["id"])
	card.type = "Quest"
	card.encounter_set = quest["encounter_set"]
	card.stage = int(quest["stage"])
	card.quest_points = int(quest["quest_points"])
	card.text_a = quest["text_a"]
	card.text_b = quest["text_b"]

	for card_name: String in quest.get("setup_search", []):
		var effect := QuestEffectData.new()
		effect.effect_type = QuestEffectData.EffectType.SEARCH_AND_ADD_TO_STAGING
		effect.card_name = card_name
		card.effects_a.append(effect)

	return card

func save_card(card: CardData) -> void:
	var path := OUT_DIR + "%d.tres" % card.id
	var old_uid := ResourceUID.INVALID_ID
	if FileAccess.file_exists(path):
		old_uid = ResourceLoader.get_resource_uid(path)
		var old: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if old is CardData and not old.abilities.is_empty():
			card.abilities = old.abilities

	var err := ResourceSaver.save(card, path)
	if err != OK:
		push_error("Could not save %s: %s" % [path, error_string(err)])
		return
	if old_uid != ResourceUID.INVALID_ID:
		ResourceSaver.set_uid(path, old_uid)

func update_scenario(quest_ids: Array[int]) -> void:
	var uid := ResourceLoader.get_resource_uid(SCENARIO)
	var scenario: ScenarioData = load(SCENARIO)
	scenario.quest_cards.clear()
	for id in quest_ids:
		scenario.quest_cards.append(load(OUT_DIR + "%d.tres" % id))
	ResourceSaver.save(scenario, SCENARIO)
	if uid != ResourceUID.INVALID_ID:
		ResourceSaver.set_uid(SCENARIO, uid)

func clean_text(value: Variant) -> String:
	if value == null:
		return ""
	return str(value).replace("\r\n", "\n").strip_edges()

func strip_tags(text: String) -> String:
	var regex := RegEx.create_from_string("<[^>]+>")
	return regex.sub(text, "", true)

func parse_traits(value: Variant) -> PackedStringArray:
	var traits := PackedStringArray()
	if value == null:
		return traits
	for part in str(value).split("."):
		var trait_name := part.strip_edges()
		if trait_name != "":
			traits.append(trait_name)
	return traits

# Keywords lead the card text, e.g. "Doomed 1. Surge." or "Sentinel.\n<b>Response:</b>..."
func parse_keywords(text: String) -> Dictionary:
	var keywords := {}
	var first_line := strip_tags(text).split("\n")[0]
	for sentence in first_line.split("."):
		var words := sentence.strip_edges().split(" ")
		var keyword := words[0].to_lower()
		if keyword not in KEYWORDS:
			break
		keywords[keyword] = int(words[1]) if words.size() > 1 and words[1].is_valid_int() else true
	return keywords

func parse_cost(value: Variant) -> int:
	if value == null:
		return 0
	if str(value) == "X":
		return -1
	return int(str(value))

func to_int(value: Variant) -> int:
	return 0 if value == null else int(value)
