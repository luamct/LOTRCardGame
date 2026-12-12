class_name CardState
extends RefCounted

# One physical card in a game. Everything that can change during play lives here;
# the printed values stay in `definition`.

var id: int
var definition: CardData
# Player index, or -1 for encounter and quest cards
var owner: int = -1
var zone: GameState.Zone = GameState.Zone.NONE
var exhausted: bool = false
var damage: int = 0
var resources: int = 0
var progress: int = 0
var committed: bool = false
# Per-round flags used by "limit once per round" abilities
var used_this_round: Dictionary = {}

func _init(card_id: int, card_definition: CardData, card_owner: int) -> void:
	id = card_id
	definition = card_definition
	owner = card_owner

func is_type(type: String) -> bool:
	return definition.type == type

func is_character() -> bool:
	return definition.type == "Hero" or definition.type == "Ally"

func _to_string() -> String:
	return "%s#%d" % [definition.name, id]
