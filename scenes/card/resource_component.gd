class_name ResourceComponent
extends Node3D

# Resource chips beside a card. The component is top level and follows only the
# card's position, so the chips stay put when the card exhausts and turns.

@export var resource_token_scene: PackedScene

var resource_tokens: Array

# Coins lie side by side in rows of ROW_SIZE below the card, so the count reads at a
# glance from the camera (a stack would look like a single coin from above)
const ROW_SIZE := 5
const SPACING := 1.05
const FIRST_Z := 4.35
const DROP_HEIGHT := 0.3

func _ready():
	top_level = true
	_follow()

func _process(_delta):
	_follow()

func _follow():
	var target: Vector3 = get_parent().global_position
	if not global_position.is_equal_approx(target):
		global_position = target

# Coins keep their place: a new one drops into the first free slot, and a payment takes
# the coins marked for it before the last ones
func set_resources(amount: int):
	while resource_tokens.size() < amount:
		var index := _free_slot()
		var resource_token: ResourceToken = resource_token_scene.instantiate()
		resource_token.slot = index
		resource_token.position = Vector3(
			(index % ROW_SIZE - (ROW_SIZE - 1) / 2.0) * SPACING,
			DROP_HEIGHT,
			FIRST_Z + (index / ROW_SIZE) * SPACING)
		resource_token.rotation.y = index * 0.7
		resource_tokens.append(resource_token)
		add_child(resource_token)
	while resource_tokens.size() > amount:
		var leaving: ResourceToken = resource_tokens.back()
		for token: ResourceToken in resource_tokens:
			if token.spending:
				leaving = token
				break
		resource_tokens.erase(leaving)
		leaving.queue_free()
	for token: ResourceToken in resource_tokens:
		token.spending = false

func _free_slot() -> int:
	var taken := resource_tokens.map(func(token: ResourceToken): return token.slot)
	var slot := 0
	while slot in taken:
		slot += 1
	return slot

# The coins a payment of `amount` would take, the picked ones first, then from the last
func tokens_to_spend(amount: int, picked: Array) -> Array:
	var chosen := []
	for token in picked:
		if token in resource_tokens and chosen.size() < amount:
			chosen.append(token)
	var by_slot := resource_tokens.duplicate()
	by_slot.sort_custom(func(a: ResourceToken, b: ResourceToken): return a.slot > b.slot)
	for token in by_slot:
		if chosen.size() >= amount:
			break
		if token not in chosen:
			chosen.append(token)
	return chosen
