@tool
class_name PlayArea
extends MeshInstance3D

# The gap between cards in the row, as a share of a card's width. Heroes keep a wide one,
# so two exhausted neighbors don't touch, and so do engaged enemies: their shadow cards
# peek out to the right
@export var spacing: float = 0.2
# The row grows from the middle of the area to both sides, instead of from its left edge
@export var centered := false
# Cards in a row sit this high so the attachments and shadows tucked under them
# (Card.UNDER_DEPTH each) stay above the board, which is at y = -0.01
const BASE_HEIGHT := 0.15
# How far a card committed to the quest stands out of its row, toward the quest
const COMMIT_ADVANCE := 1.2
# How far an enemy in the attack being decided stands out of its row, toward the heroes
const FIGHT_ADVANCE := 1.2

@export var show_in_game: bool
# Shown in game only after the player toggles them (A)
static var regions_visible := false
@export var size: Vector2 = Vector2(20, 20)
@export var color: Color
var height: float = 0.0

var cards: Array[Card]

func _ready():
	mesh = ImmediateMesh.new()
	mesh.clear_surfaces()
	update_material()
	
func _process(_delta):
	if show_in_game and (regions_visible or Engine.is_editor_hint()):
		update_mesh()
	elif mesh.get_surface_count() > 0:
		mesh.clear_surfaces()

func update_material():
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.flags_transparent = true
	material_override = mat

func update_mesh():
	mesh.clear_surfaces()

	var verts = [
		Vector3(0, height, 0),
		Vector3(size.x, height, 0),
		Vector3(0, height, size.y),
		Vector3(size.x, height, size.y),
	]

	# Filled transparent plane
	mesh.surface_begin(Mesh.PrimitiveType.PRIMITIVE_TRIANGLE_STRIP)
	for v in verts:
		mesh.surface_add_vertex(v)
	mesh.surface_end()

	update_material()

func add_card(card: Card):
	if card.get_parent():
		card.reparent(self, true)
	else:
		add_child(card)

	card.zone = Card.Zone.BATTLEFIELD
	card.state = Card.State.REST

	cards.append(card)
	reposition_cards()

func remove_card(card: Card):
	cards.erase(card)
	reposition_cards()

func reposition_cards():
	if cards.is_empty():
		return

	var card_width: float = cards[0].width
	var card_height: float = cards[0].height
	var step: float = card_width * (1 + spacing)
	# Squeeze the row when it would not fit in the area
	if cards.size() > 1 and card_width + step * (cards.size() - 1) > size.x:
		step = maxf((size.x - card_width) / (cards.size() - 1), card_width * 0.3)
	var left := maxf((size.x - card_width - step * (cards.size() - 1)) / 2, 0.0) if centered else 0.0
	for i in cards.size():
		var card: Card = cards[i]

		var pos: Vector3 = Vector3(
			left + card_width/2 + i * step,
			BASE_HEIGHT + 0.01 * i,
			card_height/2)
		card.anchor_coins(to_global(pos), 0.3)
		if card.committed:
			pos.z -= COMMIT_ADVANCE
		if card.fighting:
			pos += Vector3(0, 0.4, FIGHT_ADVANCE)
		card.move_to(pos, Vector3(0, card.rest_rotation_y(), 0), 0.3)
