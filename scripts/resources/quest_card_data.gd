class_name QuestCardData
extends CardData

# Quest points needed to defeat the stage come from CardData.quest_points (side B)
@export var stage: int
@export var text_a: String
@export var text_b: String

# Setup effects of the scene-based logic
@export var effects_a: Array[QuestEffectData]
