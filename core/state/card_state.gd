class_name CardState
extends RefCounted

# One physical card in a game. Everything that can change during play lives here;
# the printed values stay in `definition`.

var id: int
var definition: CardData
# Player index, or -1 for encounter and quest cards
var owner: int = -1
# Player whose zone the card is in (or, for an attachment, who controls it); -1 in shared zones
var controller: int = -1
var zone: GameState.Zone = GameState.Zone.NONE
# Attachments and shadow cards: the card they are attached to
var attached_to: int = -1
var exhausted: bool = false
var damage: int = 0
var resources: int = 0
var progress: int = 0
var committed: bool = false
# Shadow cards stay face down until their attack resolves
var face_down: bool = false
# An objective with Guarded: the encounter card revealed to guard it, -1 when none
var guarded_by: int = -1
# Flags used by "limit once per round/phase" abilities
var used_this_round: Dictionary = {}
var used_this_phase: Dictionary = {}

func _init(card_id: int, card_definition: CardData, card_owner: int) -> void:
	id = card_id
	definition = card_definition
	owner = card_owner
	controller = card_owner

func is_type(type: String) -> bool:
	if is_orc_guard():
		return type == "Enemy"
	return definition.type == type

func is_character() -> bool:
	return not is_orc_guard() and (definition.type == "Hero" or definition.type == "Ally")

# A player card face down in an engaged area acts as an enemy (Tower Gate's Orc Guards)
func is_orc_guard() -> bool:
	return face_down and owner >= 0 and zone == GameState.Zone.ENGAGED

func has_trait(trait_name: String) -> bool:
	return definition.has_trait(trait_name)

func _to_string() -> String:
	return "%s#%d" % [definition.name, id]
