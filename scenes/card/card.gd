class_name Card
extends Node3D

signal dragging_state_changed(on: bool, card: Card)

static var card_scene_path: String = "res://scenes/card/card.tscn"

const TWEEN_DURATION = 0.1

@export var highlight_height_boost: float
@export var highlight_scale_boost: float
@export var default_card_z: float = 1
@export_flags_3d_physics var dragging_surface_layer: int

@onready var mesh: MeshInstance3D = $Mesh
@onready var width: float = 5
@onready var height: float = 7

@onready var highlight_mesh: MeshInstance3D = $HighlightMesh
@onready var collision_shape: CollisionShape3D = $Area3D/CollisionShape3D
@onready var reading_viewport: ReadingViewport = get_tree().get_first_node_in_group("reading_viewport")
@onready var scenario: Scenario = get_tree().get_first_node_in_group("scenario")

var data: CardData
var player: Player
var camera: Camera3D
var front_material: StandardMaterial3D
var back_material: StandardMaterial3D

# Stats
var cost: int
var willpower: int
var attack: int
var defense: int
var health: int

var active_side: String # Only for quest cards

var ongoing_effects: Array[AbilityEffectData]

var base_scale: Vector3
var base_rotation: Vector3
var base_position: Vector3
var transform_at_hand: Transform3D
var rotation_at_rest: int = 0

var dragging_offset: Vector3
var inside_drop_area: bool = false
var selected_for_questing: bool = false
var is_mouse_hovering: bool = false

# Refers to any effects applicable to the card
enum State {
	REST,
	HIGHLIGHT,
	DRAGGING,
	BATTLEFIELD,
	GRAVEYARD
}
var state: State

# Refers to game mechanics only
enum Zone {
	DECK = 0,
	HAND = 1,
	BATTLEFIELD = 2,
	DISCARD = 3
}
var zone: Zone

var exausted: bool

static func create(
	_data: CardData, 
	_zone: Zone,
	_scenario: Scenario,
	_player: Player = null
) -> Card:
	var card: Card = load(card_scene_path).instantiate()
	card.data = _data
	card.player = _player
	#card.camera = _player.camera
	card.zone = _zone
	card.state = State.REST
	card.exausted = false

	card.cost = _data.cost
	card.willpower = _data.willpower
	card.attack = _data.attack
	card.defense = _data.defense
	card.health = _data.hit_points
	card.active_side = "A"

	var side = "A" if _data.type == "Quest" else ""
	card.front_material = StandardMaterial3D.new()
	card.front_material.albedo_texture = get_card_art_texture(_data, side)
	var _mesh = card.get_node("Mesh")
	_mesh.set_surface_override_material(2, card.front_material)
	
	# Set back art only if its a quest card
	if  _data.type == "Quest":
		side = "B"
		card.back_material = StandardMaterial3D.new()
		card.back_material.albedo_texture = get_card_art_texture(_data, side)
		card.rotation_at_rest = -90
		_mesh.set_surface_override_material(1, card.back_material)

		card.rotation_degrees.y = card.rotation_at_rest

	_scenario.end_of_phase.connect(card.on_end_of_phase)
	_scenario.end_of_round.connect(card.on_end_of_round)
	
	return card

static func get_card_art_texture(card: CardData, side: String = ""):
	return load("res://assets/database/scans/final/%s/%d%s.png" % [card.set_, card.id, side])
	
func _ready():
	camera = get_viewport().get_camera_3d()

func _on_area_3d_mouse_entered():
	is_mouse_hovering = true

func _on_area_3d_mouse_exited():
	is_mouse_hovering = false
	if state == State.HIGHLIGHT:
		leave_highlight()
		enter_hand()

func enter_highlight():
	state = State.HIGHLIGHT

	base_scale = mesh.scale
	base_position = mesh.position
	base_rotation = mesh.rotation_degrees

	if zone == Zone.HAND:
		reading_viewport.highlight_hand_card(self)
		
	elif zone == Zone.BATTLEFIELD:
		reading_viewport.show_card(self)


func leave_highlight():
	mesh.scale = base_scale
	mesh.position = base_position
	mesh.rotation_degrees = base_rotation
	
	reading_viewport.hide_card()

func enter_hand():
	state = State.REST

func enter_dragging(mouse_position: Vector3, _camera: Camera3D):
	camera = _camera
	state = State.DRAGGING
	dragging_offset = mouse_position - position
	transform_at_hand = transform

	position.z += height * highlight_height_boost
	position.y += 1
	rotation_degrees.y = 0

	player.dragging(true)

func leave_dragging():
	transform = transform_at_hand
	player.dragging(false)

func _on_area_3d_input_event(_camera, event, world_position, _normal, _shape_idx):
	match state:
		# Highlight the card upon mouse hovering by scaling
		State.REST:
			enter_highlight()

func handle_quest_selection(event: InputEvent):
	if not event.is_action_pressed("left_click"):
		return

	# Only heroes and allies can go questing
	if is_character():
		if not selected_for_questing:
			select_for_questing()
		else:
			unselect_for_questing()

func select_for_questing():
	selected_for_questing = true
	player.add_to_questing(self)
	highlight_mesh.visible = true

func unselect_for_questing():
	selected_for_questing = false
	player.remove_from_questing(self)
	highlight_mesh.visible = false

func get_activated_ability(abilities: Array[AbilityData]):
	return abilities \
		.filter(func (a): return a.type == AbilityData.AbilityType.ACTIVATED) \
		.pop_back()

func get_3d_mouse_position(screen_position: Vector2) -> Vector3:
	var mouse_position = screen_position

	var ray_from = camera.project_ray_origin(mouse_position)
	var ray_direction = camera.project_ray_normal(mouse_position)
	var query = PhysicsRayQueryParameters3D.create(
		ray_from, 
		ray_from + 100 * ray_direction, 
		dragging_surface_layer
	)
	query.collide_with_areas = true
	var result = get_world_3d().direct_space_state.intersect_ray(query)
	return result.get("position", Vector3.ZERO)

func _input(event: InputEvent):
	if not is_mouse_hovering or not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return

	if player and player.in_quest_selection and zone == Zone.BATTLEFIELD:
		handle_quest_selection(event)
		return

	match state:
		State.DRAGGING:
			if event.is_action_released("left_click"):
				leave_dragging()

				if inside_drop_area:
					player.try_to_play(self)

				enter_hand()
			else:
				var mouse_position = get_3d_mouse_position(event.position)
				if mouse_position == null:
					return

				global_position = mouse_position
				inside_drop_area = (global_position.z < player.drop_to_play_marker.global_position.z)

		# Left click while highlighted, so we start dragging the card
		State.HIGHLIGHT:
			if event.is_action_pressed("left_click"):
				if zone == Zone.HAND:
					leave_highlight()
					var mouse_position = get_3d_mouse_position(event.position)
					enter_dragging(mouse_position, camera)
					
				elif zone == Zone.BATTLEFIELD:
					var activated_ability = get_activated_ability(data.abilities)
					
					if activated_ability != null:
						scenario.resolve_ability(activated_ability, self, player)

func _notification(what):
	match what:
		NOTIFICATION_WM_MOUSE_EXIT:
			if state == State.DRAGGING:
				leave_dragging()
				enter_hand()

func add_resources(amount: int):
	$ResourceComponent.add_resources(amount)

func remove_resources(amount: int):
	$ResourceComponent.remove_resources(amount)

func get_resources():
	return $ResourceComponent.resources

func exaust():
	exausted = true
	create_tween().tween_property(self, "rotation_degrees:y", -90, TWEEN_DURATION)

func ready():
	exausted = false
	create_tween().tween_property(self, "rotation_degrees:y", 0, TWEEN_DURATION)

func apply_stats_effect(effect: AbilityEffectData):
	match effect.effect_type:
		AbilityEffectData.EffectType.COST_STAT: pass
		AbilityEffectData.EffectType.QUEST_STAT: 
			willpower += effect.amount

		AbilityEffectData.EffectType.ATTACK_STAT: pass
		AbilityEffectData.EffectType.DEFENSE_STAT: pass
		AbilityEffectData.EffectType.HEALTH_STAT: pass
		AbilityEffectData.EffectType.THREAT_STAT: pass

	ongoing_effects.append(effect)

func unapply_stats_effect(effect: AbilityEffectData):
	match effect.effect_type:
		AbilityEffectData.EffectType.COST_STAT: pass
		AbilityEffectData.EffectType.QUEST_STAT: 
			willpower -= effect.amount

		AbilityEffectData.EffectType.ATTACK_STAT: pass
		AbilityEffectData.EffectType.DEFENSE_STAT: pass
		AbilityEffectData.EffectType.HEALTH_STAT: pass
		AbilityEffectData.EffectType.THREAT_STAT: pass

func on_end_of_round():
	for i in range(ongoing_effects.size() - 1, -1, -1):
		if ongoing_effects[i].duration == AbilityEffectData.EffectDuration.END_OF_ROUND:
			unapply_stats_effect(ongoing_effects[i])
			ongoing_effects.remove_at(i)

func on_end_of_phase():
	for i in range(ongoing_effects.size() - 1, -1, -1):
		if ongoing_effects[i].duration == AbilityEffectData.EffectDuration.END_OF_PHASE:
			unapply_stats_effect(ongoing_effects[i])
			ongoing_effects.remove_at(i)

func get_texture() -> CompressedTexture2D:
	return front_material.albedo_texture

func is_character():
	return data.type == "Hero" or data.type == "Ally"

# Just for debugging
var _global_position: Vector3
func _process(delta):
	_global_position = global_position
