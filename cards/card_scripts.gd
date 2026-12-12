class_name CardScripts
extends RefCounted

const SCRIPTS_DIR := "res://cards/scripts/"
const ACCENTS := {"á": "a", "à": "a", "â": "a", "ä": "a", "é": "e", "ê": "e", "ë": "e",
	"í": "i", "î": "i", "ï": "i", "ó": "o", "ô": "o", "ö": "o", "ú": "u", "û": "u", "ü": "u"}

static var _cache: Dictionary = {}

# The script for a card, or null when the card has no text to implement
static func for_card(definition: CardData) -> CardScript:
	if _cache.has(definition.name):
		return _cache[definition.name]
	var path := SCRIPTS_DIR + file_name(definition.name)
	var script: CardScript = load(path).new() if ResourceLoader.exists(path) else null
	_cache[definition.name] = script
	return script

# "Don't Leave the Path!" -> "dont_leave_the_path.gd", "Éowyn" -> "eowyn.gd"
static func file_name(card_name: String) -> String:
	var name := card_name.to_lower()
	for accented in ACCENTS:
		name = name.replace(accented, ACCENTS[accented])
	name = name.replace("'", "")
	var regex := RegEx.create_from_string("[^a-z0-9]+")
	return regex.sub(name, "_", true).strip_edges().trim_prefix("_").trim_suffix("_") + ".gd"
