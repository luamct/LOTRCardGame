class_name DeckCatalog
extends RefCounted

# The decks a player chooses from (DeckPicker), and what the screen says of each. Four, no
# two with a hero in common: each teaches another way to play, and a table of four can
# take one each. The other decks of assets/resources/decks/ are for tests, tools and
# `-- deck=<name>`. The words live here and not in the deck files, which count for the
# version of the rules (RulesVersion): a better sentence must not keep two machines apart.

const DIR := "res://assets/resources/decks/"
const LEVELS := ["", "Easy to play", "Some planning", "Many decisions"]

# In the order of the list; the first is the one already chosen
const DECKS: Array[Dictionary] = [
	{
		"file": "solo_revised_core", "name": "Questers", "tagline": "Push the quest, draw a lot",
		"plan": "Éowyn and your allies go on the quest while Beravor draws 2 cards a round. Put Steward of Gondor on a hero early: it pays for everything else.",
		"watch": "Your heroes defend poorly. Keep an ally back to block.",
		"level": 1, "why": "The best one to start with. The tutorial is played with this deck.",
		"card": "Steward of Gondor", "with_others": false,
	},
	{
		"file": "captains", "name": "Captains", "tagline": "Lead an army of allies",
		"plan": "Play allies every round and let them do the work. Faramir makes all of them better at questing, and Forest Snare stops the worst enemy.",
		"watch": "You start at 29 threat, so enemies come for you early.",
		"level": 2, "why": "You decide which allies quest and which stay back to fight.",
		"card": "Faramir", "with_others": false,
	},
	{
		"file": "mirkwood_tatico", "name": "Warriors", "tagline": "Hit first, hit hard",
		"plan": "Legolas, Gimli and Thalin kill whatever the quest reveals. Give them weapons and attack every round.",
		"watch": "Only 4 willpower between the heroes. Alone, the quest is very hard.",
		"level": 1, "why": "You attack, and your cards help you attack.",
		"card": "Blade of Gondolin", "with_others": true,
	},
	{
		"file": "mirkwood_batedores", "name": "Scouts", "tagline": "Strike before they reach you",
		"plan": "Dúnhere attacks enemies that are still in the staging area, while Northern Tracker and Lórien Guide clear the locations.",
		"watch": "Nothing in it gives extra resources. Choose well what to pay for.",
		"level": 3, "why": "Dúnhere has to attack alone, and many cards wait for the right moment.",
		"card": "Northern Tracker", "with_others": true,
	},
]

static func path(entry: Dictionary) -> String:
	return DIR + entry["file"] + ".tres"

static func default_deck() -> String:
	return path(DECKS[0])

# {} for a deck that is not on the list
static func entry_of(deck_path: String) -> Dictionary:
	for entry in DECKS:
		if path(entry) == deck_path:
			return entry
	return {}

# A deck off the list goes by its file: "mirkwood_muralha" is "Mirkwood Muralha"
static func title(deck_path: String) -> String:
	var entry := entry_of(deck_path)
	return entry["name"] if not entry.is_empty() else deck_path.get_file().get_basename().capitalize()

# The spheres of the deck's heroes, each once, in the order of the heroes
static func spheres(deck: DeckList) -> Array[String]:
	deck.load()
	var found: Array[String] = []
	for hero in deck.heroes:
		if hero.sphere not in found:
			found.append(hero.sphere)
	return found

static func sphere_icon(sphere: String) -> Texture2D:
	return load("res://assets/icons/spheres/%s.webp" % sphere.to_lower())
