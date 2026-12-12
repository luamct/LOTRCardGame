class_name CardData
extends Resource

@export var name: String
@export var set_: String
@export var id: int
@export var type: String
@export var quantity: int = 1
@export var encounter_set: String
@export var sphere: String
@export var traits: PackedStringArray
@export var is_unique: bool
# Lowercase keyword -> value: true for plain keywords, an int for valued ones ({"doomed": 1})
@export var keywords: Dictionary

# Player cards. -1 means a cost of X
@export var cost: int
# Heroes: added to the starting threat level
@export var threat_cost: int
# Encounter cards: threat strength while in the staging area
@export var threat: int
@export var engagement_cost: int
# Locations: progress needed to explore it
@export var quest_points: int

@export var willpower: int
@export var attack: int
@export var defense: int
@export var hit_points: int
@export var victory_points: int

@export var text: String
@export var shadow: String

# Ability model of the scene-based logic
@export var abilities: Array[AbilityData]

func has_keyword(keyword: String) -> bool:
	return keywords.has(keyword)

func has_trait(trait_name: String) -> bool:
	return trait_name in traits
