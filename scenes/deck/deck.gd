class_name Deck
extends Node3D

# A face-down pile. Its cards are only data in the GameState: the pile shows how
# many there are, and a card node exists only while it flies out of or into it.

const CARD_SIZE := Vector2(5, 7)
const CARD_THICKNESS := 0.02
# Same corners as the card mesh (assets/models/LOTR Card.glb)
const CORNER_RADIUS := 0.385
const CORNER_SEGMENTS := 6
# One repeat of the side texture: world units around the pile, and cards up it
const SIDE_TILE_WIDTH := 4.0
const SIDE_TILE_CARDS := 32
const RETURN_DURATION := 0.3
const RETURN_FROM_HAND_DURATION := 0.5

@export var back_texture: Texture2D
@export var side_texture: Texture2D

var count := 0

var _body := MeshInstance3D.new()
var _top_material := StandardMaterial3D.new()
var _side_material := StandardMaterial3D.new()

func _ready():
	_top_material.albedo_texture = back_texture
	_top_material.roughness = 1.0
	_side_material.albedo_texture = side_texture
	_side_material.roughness = 0.8
	_body.name = "Body"
	add_child(_body)
	_rebuild()

func set_count(value: int):
	count = maxi(value, 0)
	_rebuild()

func height() -> float:
	return count * CARD_THICKNESS

# Whether a ray (from the camera, in world space) falls on the pile's top. The pile has
# no collision shape: a click on it is found by this test, so it never stands in the
# way of the cards' own picking
func is_hit(from: Vector3, direction: Vector3) -> bool:
	var to_local := global_transform.affine_inverse()
	var origin := to_local * from
	var along := to_local.basis * direction
	if is_zero_approx(along.y):
		return false
	var t := (height() - origin.y) / along.y
	if t < 0:
		return false
	var point := origin + along * t
	return absf(point.x) <= CARD_SIZE.x * 0.5 and absf(point.z) <= CARD_SIZE.y * 0.5

# A card node for the top card, face down where the card was in the pile
func take(card: Card):
	set_count(count - 1)
	add_child(card)
	card.zone = Card.Zone.DECK
	card.position = Vector3(0, height() + CARD_THICKNESS * 0.5, 0)
	card.rotation_degrees = Vector3(0, card.rotation_at_rest, 180)

# The card flies onto the pile and is freed: from then on it is only data again
func put(card: Card):
	set_count(count + 1)
	if card.zone != Card.Zone.DISCARD:
		_land(card)
		return
	# A discard pile shuffled back leaves all at once, one card on another
	var pile_height := card.position.y - CARD_THICKNESS
	_lay_off(card)
	card.fly_with_pile(_top, pile_height, Vector3(0, card.rotation_at_rest, 180), RETURN_FROM_HAND_DURATION) \
		.finished.connect(card.queue_free)

# From the hand, seen by the camera at `eye` (in world space)
func put_from_hand(card: Card, eye: Vector3):
	set_count(count + 1)
	_lay_off(card)
	card.fly_to_deck(_top, Vector3(0, card.rotation_at_rest, 180), to_local(eye), RETURN_FROM_HAND_DURATION) \
		.finished.connect(card.queue_free)

# Whether a card is still flying to the pile
func is_receiving() -> bool:
	return get_children().any(func(node: Node): return node is Card and node.is_moving())

# A look at the top card (Henamarth Riversong): a node for it comes off the pile and
# goes back onto it, while the card itself never leaves the deck, so the count stays
func show_top(card: Card):
	add_child(card)
	card.zone = Card.Zone.DECK
	card.position = Vector3(0, height() + CARD_THICKNESS * 0.5, 0)
	card.rotation_degrees = Vector3(0, card.rotation_at_rest, 180)

func hide_top(card: Card):
	_land(card)

func _land(card: Card):
	_lay_off(card)
	card.move_to(_top(), Vector3(0, card.rotation_at_rest, 180), RETURN_DURATION).finished.connect(card.queue_free)

# Where a card lies as the top one, just over the pile's own top so it shows
func _top() -> Vector3:
	return Vector3(0, height() - CARD_THICKNESS * 0.5 + 0.002, 0)

func _lay_off(card: Card):
	if card.state == Card.State.HIGHLIGHT:
		card.leave_highlight()
	card.state = Card.State.REST
	card.zone = Card.Zone.DECK
	if card.get_parent():
		card.reparent(self, true)
	else:
		add_child(card)

func shuffle():
	var tween := create_tween()
	tween.tween_property(_body, "rotation_degrees:y", 5.0, 0.08)
	tween.tween_property(_body, "rotation_degrees:y", -5.0, 0.12)
	tween.tween_property(_body, "rotation_degrees:y", 0.0, 0.08)

# ---------------------------------------------------------------- Mesh

# A rounded box as tall as the pile: the card back on top, sheet edges around
func _rebuild():
	_body.visible = count > 0
	if count == 0:
		return
	var h := height()
	var outline := _outline()

	var top := SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	top.set_normal(Vector3.UP)
	for i in outline.size():
		for point in [Vector2.ZERO, outline[i], outline[(i + 1) % outline.size()]]:
			top.set_uv(Vector2(point.x / CARD_SIZE.x + 0.5, point.y / CARD_SIZE.y + 0.5))
			top.add_vertex(Vector3(point.x, h, point.y))

	var sides := SurfaceTool.new()
	sides.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tile_height := SIDE_TILE_CARDS * CARD_THICKNESS
	var around := 0.0
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var u0 := around / SIDE_TILE_WIDTH
		around += a.distance_to(b)
		var u1 := around / SIDE_TILE_WIDTH
		var quad := [
			[a, u0, h], [b, u1, 0.0], [b, u1, h],
			[a, u0, h], [a, u0, 0.0], [b, u1, 0.0],
		]
		for corner in quad:
			var point: Vector2 = corner[0]
			var y: float = corner[2]
			sides.set_normal(_outward(point))
			sides.set_uv(Vector2(corner[1], (h - y) / tile_height))
			sides.add_vertex(Vector3(point.x, y, point.y))

	var mesh := top.commit()
	sides.commit(mesh)
	mesh.surface_set_material(0, _top_material)
	mesh.surface_set_material(1, _side_material)
	_body.mesh = mesh

# The rounded rectangle of a card, in x/z
func _outline() -> PackedVector2Array:
	var points := PackedVector2Array()
	var inner := CARD_SIZE * 0.5 - Vector2.ONE * CORNER_RADIUS
	var centers := [Vector2(inner.x, inner.y), Vector2(-inner.x, inner.y), Vector2(-inner.x, -inner.y), Vector2(inner.x, -inner.y)]
	for c in 4:
		for s in CORNER_SEGMENTS + 1:
			var angle := PI * 0.5 * (c + float(s) / CORNER_SEGMENTS)
			points.append(centers[c] + Vector2(cos(angle), sin(angle)) * CORNER_RADIUS)
	return points

# Corners curve out, straight edges face their side
func _outward(point: Vector2) -> Vector3:
	var inner := CARD_SIZE * 0.5 - Vector2.ONE * CORNER_RADIUS
	var direction := point - point.clamp(-inner, inner)
	return Vector3(direction.x, 0, direction.y).normalized()
