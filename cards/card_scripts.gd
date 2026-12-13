class_name CardScripts
extends RefCounted

const SCRIPTS_DIR := "res://cards/scripts/"
const ACCENTS := {"á": "a", "à": "a", "â": "a", "ä": "a", "é": "e", "ê": "e", "ë": "e",
	"í": "i", "î": "i", "ï": "i", "ó": "o", "ô": "o", "ö": "o", "ú": "u", "û": "u", "ü": "u"}
# Keyword lines the engine handles by itself
const KEYWORD_LINE := "^((Surge|Restricted|Sentinel|Ranged|Guarded|Doomed \\d+|Victory \\d+)\\.\\s*)+$"

static var _cache: Dictionary = {}

# The script for a card, or null when the card has no text to implement
static func for_card(definition: CardData) -> CardScript:
	if _cache.has(definition.name):
		return _cache[definition.name]
	var path := SCRIPTS_DIR + file_name(definition.name)
	var script: CardScript = load(path).new() if ResourceLoader.exists(path) else null
	_cache[definition.name] = script
	return script

# Whether the card's own script defines `method` (not just the empty CardScript default)
static func overrides(definition: CardData, method: StringName) -> bool:
	var script := for_card(definition)
	if script == null:
		return false
	# The method list includes the base class's methods, so an override shows up twice
	var count := 0
	for entry in script.get_script().get_script_method_list():
		if entry["name"] == method:
			count += 1
	return count > 1

# A card is implemented when its script says so, or when it has no text beyond keywords
static func is_implemented(definition: CardData) -> bool:
	var script := for_card(definition)
	if script != null:
		return script.is_implemented()
	if definition.shadow.strip_edges() != "":
		return false
	var keyword_line := RegEx.create_from_string(KEYWORD_LINE)
	for line in definition.text.split("\n", false):
		if keyword_line.search(line.strip_edges()) == null:
			return false
	return true

# "Don't Leave the Path!" -> "dont_leave_the_path.gd", "Éowyn" -> "eowyn.gd"
static func file_name(card_name: String) -> String:
	var name := card_name.to_lower()
	for accented in ACCENTS:
		name = name.replace(accented, ACCENTS[accented])
	name = name.replace("'", "")
	var regex := RegEx.create_from_string("[^a-z0-9]+")
	return regex.sub(name, "_", true).strip_edges().trim_prefix("_").trim_suffix("_") + ".gd"
