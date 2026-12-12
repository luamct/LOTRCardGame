class_name GameSetup
extends RefCounted

# Everything needed to start a game. Together with the list of answers it is
# enough to rebuild any game state (see GameEngine.to_save()).

var seed: int
var scenario: ScenarioData
var decklists: Array[DeckList] = []

func _init(game_seed: int = 0, game_scenario: ScenarioData = null, game_decklists: Array[DeckList] = []) -> void:
	seed = game_seed
	scenario = game_scenario
	decklists = game_decklists

func to_dict() -> Dictionary:
	return {
		"seed": seed,
		"scenario": scenario.resource_path,
		"decklists": decklists.map(func(d: DeckList): return d.resource_path),
	}

static func from_dict(data: Dictionary) -> GameSetup:
	var lists: Array[DeckList] = []
	for path: String in data["decklists"]:
		lists.append(load(path))
	return GameSetup.new(int(data["seed"]), load(data["scenario"]), lists)
