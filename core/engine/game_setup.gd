class_name GameSetup
extends RefCounted

# Everything needed to start a game. Together with the list of answers it is
# enough to rebuild any game state (see GameEngine.to_save()).

var seed: int
var scenario: ScenarioData
var decklists: Array[DeckList] = []
# The cards on top of the decks, in a guided game; null in any other
var opening: OpeningData

func _init(game_seed: int = 0, game_scenario: ScenarioData = null, game_decklists: Array[DeckList] = [], game_opening: OpeningData = null) -> void:
	seed = game_seed
	scenario = game_scenario
	decklists = game_decklists
	opening = game_opening

# Decks whose heroes are all different, for games of several seats in tests and tools:
# a unique hero can't be in play twice, even at different players (rules, Unique Cards)
const SEAT_DECKS := [
	"res://assets/resources/decks/decklist_1.tres",
	"res://assets/resources/decks/mirkwood_tatico.tres",
	"res://assets/resources/decks/leadership_denethor.tres",
	"res://assets/resources/decks/mirkwood_batedores.tres",
]

# The unique heroes found in more than one of the decks. Only the first seat's copy
# would enter play, so a game is not started with them (NetHost.can_start)
static func shared_heroes(lists: Array) -> Array[String]:
	var seen := {}
	var shared: Array[String] = []
	for decklist: DeckList in lists:
		decklist.load()
		var names := {}
		for hero: CardData in decklist.heroes:
			if hero.is_unique:
				names[hero.name] = true
		for hero_name: String in names:
			if seen.has(hero_name) and hero_name not in shared:
				shared.append(hero_name)
			seen[hero_name] = true
	return shared

# Decks for `count` seats: the first one given, then the others from SEAT_DECKS that
# share no hero with the ones already chosen
static func seat_decks(first: String, count: int) -> Array[DeckList]:
	var lists: Array[DeckList] = [load(first)]
	for path: String in SEAT_DECKS:
		if lists.size() >= count:
			break
		var candidate: DeckList = load(path)
		if candidate not in lists and shared_heroes(lists + [candidate]).is_empty():
			lists.append(candidate)
	assert(lists.size() >= count, "no decks left without a shared hero for %d seats" % count)
	return lists

func to_dict() -> Dictionary:
	var data := {
		"seed": seed,
		"scenario": scenario.resource_path,
		"decklists": decklists.map(func(d: DeckList): return d.resource_path),
	}
	if opening != null:
		data["opening"] = opening.resource_path
	return data

static func from_dict(data: Dictionary) -> GameSetup:
	var lists: Array[DeckList] = []
	for path: String in data["decklists"]:
		lists.append(load(path))
	return GameSetup.new(int(data["seed"]), load(data["scenario"]), lists, load(data["opening"]) if data.has("opening") else null)
