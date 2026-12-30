class_name CoachBubble
extends CanvasLayer

# What the coach looks like: a note beside what it is about, with the rest of the screen
# darkened. Talking, it covers the table, and a click anywhere turns the page. Asking for
# something, it is only a note: the table under it works as usual, and it fades while the
# player reads or carries a card.

signal next_pressed
signal back_pressed
signal quiet_pressed

const WIDTH := 340.0
const GAP := 18.0
const MARGIN := 12.0
const PADDING := 4.0
# What the shader holds
const MAX_OUTLINES := 8
const MAX_POINTS := 8
const TALK_DIM := 0.62
const ASK_DIM := 0.3
const READING_ALPHA := 0.2
const CORRECTION_TIME := 3.5
# A click meant for the table, just before the note came up, doesn't turn the page
const CLICK_DELAY := 0.25
const PICTURE_SIZE := Vector2(286, 400)
const GOLD := "#f0c465"
const STAT_ICONS := {
	"Willpower": preload("res://assets/icons/stats/willpower.svg"),
	"Threat": preload("res://assets/icons/stats/threat.svg"),
}
const GOOD := Color("#8fd88a")
const BAD := Color("#ff8a7a")
const SHADE := preload("res://scenes/tutorial/coach_shade.gdshader")

var _root := Control.new()
var _shade := ColorRect.new()
var _picture := TextureRect.new()
var _panel := PanelContainer.new()
var _title := Label.new()
var _text := RichTextLabel.new()
var _outcomes := VBoxContainer.new()
var _correction := Label.new()
var _count := Label.new()
var _quiet: Button
var _next: Button
var _back: Button
var _material := ShaderMaterial.new()

var _talking := false
var _open := false
var _since := 0.0
var _corrected_until := 0.0
var _clock := 0.0
var _spot := Rect2()
var _dim := 0.0
# Temporary, with _add_copy_button and _to_copy
var _copy: Button
var _said := {}
var _emphasis := RegEx.create_from_string("\\*(.+?)\\*")

func _init() -> void:
	name = "CoachBubble"
	# Above the table's own interface
	layer = 2

func _ready() -> void:
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.gui_input.connect(_on_click)
	add_child(_root)
	_material.shader = SHADE
	_shade.material = _material
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shade)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.size = PICTURE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Under the shade, which leaves the picture lit and draws the circle on it
	_picture.show_behind_parent = true
	_shade.add_child(_picture)
	_build_panel()
	_root.visible = false

func _build_panel() -> void:
	var style := ScenarioUI._panel_style()
	style.bg_color = Color(0.07, 0.06, 0.05, 0.97)
	style.border_color = MenuStyle.GOLD.darkened(0.15)
	style.set_content_margin_all(16)
	style.content_margin_bottom = 12
	style.shadow_color = Color(0, 0, 0, 0.6)
	style.shadow_size = 10
	_panel.add_theme_stylebox_override("panel", style)
	_panel.custom_minimum_size.x = WIDTH
	_root.add_child(_panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 8)
	_panel.add_child(box)
	_title.add_theme_font_override("font", ScenarioUI.ACTION_FONT)
	_title.add_theme_font_size_override("font_size", 20)
	_title.add_theme_color_override("font_color", MenuStyle.GOLD)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	_add_copy_button(top)
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size.x = WIDTH - 32
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.add_theme_font_size_override("normal_font_size", 16)
	_text.add_theme_color_override("default_color", Color(0.93, 0.9, 0.84))
	_text.add_theme_constant_override("line_separation", 3)
	box.add_child(_text)
	_outcomes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outcomes.add_theme_constant_override("separation", 8)
	box.add_child(_outcomes)
	_correction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_correction.custom_minimum_size.x = WIDTH - 32
	_correction.add_theme_font_size_override("font_size", 15)
	_correction.add_theme_color_override("font_color", MenuStyle.PROBLEM)
	box.add_child(_correction)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	_quiet = MenuStyle.link(row, "", func(): quiet_pressed.emit())
	_quiet.focus_mode = Control.FOCUS_NONE
	_quiet.add_theme_font_size_override("font_size", 13)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_count.add_theme_font_size_override("font_size", 13)
	_count.add_theme_color_override("font_color", Color(MenuStyle.TEXT, 0.6))
	row.add_child(_count)
	_back = _button(row, "Back", MenuStyle.QUIET, func(): back_pressed.emit())
	_back.icon = _arrow(false)
	_next = _button(row, "", MenuStyle.GOLD, func(): next_pressed.emit())
	_next.icon = _arrow(true)
	_next.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT

# "Willpower > Threat", and under it what that brings, in a frame of its color
func _outcome(outcome: Dictionary) -> Control:
	var color := GOOD if outcome["good"] else BAD
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color, 0.1)
	style.border_color = Color(color, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	frame.add_theme_stylebox_override("panel", style)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation", 4)
	frame.add_child(lines)
	var compared := _centered_row(lines)
	_add_stat(compared, outcome["more"])
	# The game's font draws quotation marks in the place of ">"
	var greater := _add_words(compared, ">", 26, MenuStyle.GOLD)
	greater.add_theme_font_override("font", ThemeDB.fallback_font)
	_add_stat(compared, outcome["less"])
	var result := _centered_row(lines)
	_add_icon(result, _arrow(true), 14, color)
	_add_words(result, outcome["then"], 18, color)
	return frame

func _centered_row(lines: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	lines.add_child(row)
	return row

func _add_stat(row: Control, stat: String) -> void:
	var pair := HBoxContainer.new()
	pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pair.add_theme_constant_override("separation", 6)
	row.add_child(pair)
	_add_icon(pair, STAT_ICONS[stat], 22, MenuStyle.TEXT)
	_add_words(pair, stat, 17, MenuStyle.TEXT)

func _add_icon(row: Control, texture: Texture2D, side: float, color: Color) -> void:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(side, side)
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.modulate = color
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)

func _add_words(row: Control, words: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_override("font", ScenarioUI.ACTION_FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	row.add_child(label)
	return label

# Temporary, while the texts are being revised: puts all the note says in the clipboard
func _add_copy_button(row: Control) -> void:
	_copy = MenuStyle.link(row, "Copy", func():
		DisplayServer.clipboard_set(_to_copy(_said))
		_copy.text = "Copied")
	_copy.focus_mode = Control.FOCUS_NONE
	_copy.size_flags_horizontal = Control.SIZE_SHRINK_END
	_copy.add_theme_font_size_override("font_size", 13)

# Its address in the script, the title, the text and what is said to a wrong answer
static func _to_copy(said: Dictionary) -> String:
	var lines: Array[String] = []
	for lesson: Lesson in TutorialLessons.all() + FirstTips.all():
		if lesson.task.get("text", "") == said["text"]:
			lines.append("[%s, task]" % lesson.id)
		for i in lesson.pages.size():
			if lesson.pages[i]["text"] == said["text"]:
				lines.append("[%s, page %d of %d]" % [lesson.id, i + 1, lesson.pages.size()])
	if said.has("title"):
		lines.append(said["title"])
	lines.append(said["text"].replace("*", ""))
	for outcome: Dictionary in said.get("outcomes", []):
		lines.append("%s > %s => %s" % [outcome["more"], outcome["less"], outcome["then"]])
	if said.has("why"):
		lines.append("Wrong answer: " + said["why"])
	return "\n".join(lines)

# The arrow keys do the same as the buttons. Drawn here: the fonts have no arrows
static func _arrow(right: bool) -> ImageTexture:
	var path := "M1 6H11M7 2L11 6L7 10" if right else "M11 6H1M5 2L1 6L5 10"
	var image := Image.new()
	image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="12" height="12"><path d="%s" fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>' % path, 4.0)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _button(row: Control, text: String, accent: Color, action: Callable) -> Button:
	var made := Button.new()
	made.text = text
	made.focus_mode = Control.FOCUS_NONE
	made.custom_minimum_size = Vector2(84, 30)
	ScenarioUI._style_button(made, accent)
	made.add_theme_constant_override("icon_max_width", 12)
	made.add_theme_constant_override("h_separation", 6)
	made.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		made.add_theme_color_override("icon_%s_color" % state, Color(0.08, 0.06, 0.04))
	made.pressed.connect(action)
	row.add_child(made)
	return made

# ---------------------------------------------------------------- What it says

# A page to read. `left` more come right after it, and `has_back` tells whether there is
# one before it
func talk(page: Dictionary, left: int, in_tutorial: bool, has_back: bool) -> void:
	_talking = true
	_write(page)
	_quiet.text = "Skip the tutorial" if in_tutorial else "No more tips"
	_count.text = "%d more" % left if left > 0 else ""
	_next.text = "Next" if left > 0 else ("Continue" if in_tutorial else "Got it")
	_next.visible = true
	_back.visible = has_back
	_show()

# Something to do, or to consider while deciding
func ask(task: Dictionary, in_tutorial: bool, has_back: bool) -> void:
	_talking = false
	_write(task)
	_quiet.text = "Skip the tutorial" if in_tutorial else "No more tips"
	_count.text = ""
	_next.visible = false
	_back.visible = has_back
	_show()

# Why what the player tried isn't what comes now
func correct(why: String) -> void:
	_correction.text = why
	_correction.visible = true
	_corrected_until = _clock + CORRECTION_TIME

func close() -> void:
	_open = false
	_root.visible = false

func is_open() -> bool:
	return _open

func _write(said: Dictionary) -> void:
	_title.text = said.get("title", "")
	_said = said
	_copy.text = "Copy"
	_text.text = _emphasis.sub(said["text"], "[color=%s]$1[/color]" % GOLD, true)
	for old in _outcomes.get_children():
		_outcomes.remove_child(old)
		old.queue_free()
	for outcome: Dictionary in said.get("outcomes", []):
		_outcomes.add_child(_outcome(outcome))
	_outcomes.visible = said.has("outcomes")
	_correction.visible = false
	_corrected_until = 0.0
	var definition: CardData = CardDatabase.card_by_name(said["picture"]) if said.has("picture") else null
	_picture.visible = definition != null
	if definition != null:
		_picture.texture = Card.get_card_art_texture(definition)
	_spot = said.get("spot", Rect2())

func _show() -> void:
	var was_open := _open
	_open = true
	_since = _clock
	_root.visible = true
	_root.mouse_filter = Control.MOUSE_FILTER_STOP if _talking else Control.MOUSE_FILTER_IGNORE
	_panel.mouse_filter = Control.MOUSE_FILTER_PASS if _talking else Control.MOUSE_FILTER_IGNORE
	if not was_open:
		_dim = 0.0
		_root.modulate.a = 0.0

func _on_click(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if _talking and click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and _clock - _since > CLICK_DELAY:
		next_pressed.emit()

# ---------------------------------------------------------------- Where it is

func _process(delta: float) -> void:
	_clock += delta
	if _correction.visible and _clock > _corrected_until:
		_correction.visible = false

# Lights the `outlines` and puts the note beside them, off the `obstacles`. Called every
# frame it is open: cards may still be settling
func point_at(outlines: Array[PackedVector2Array], obstacles: Array[Rect2], reading: bool) -> void:
	var screen := _root.get_viewport_rect().size
	var ring := Vector4.ZERO
	if _picture.visible:
		_picture.position = Vector2(screen.x * 0.5 - PICTURE_SIZE.x - GAP, (screen.y - PICTURE_SIZE.y) * 0.5)
		outlines = [corners(Rect2(_picture.position, PICTURE_SIZE).grow(-PADDING))]
		var at := _picture.position + _spot.position * PICTURE_SIZE
		ring = Vector4(at.x, at.y, _spot.size.x * PICTURE_SIZE.x, _spot.size.y * PICTURE_SIZE.y)
	var targets: Array[Rect2] = []
	for outline in outlines:
		targets.append(bounds(outline).grow(PADDING).intersection(Rect2(Vector2.ZERO, screen)))
	var fades := reading and not _talking and not _correction.visible
	var weight := 0.18
	_dim = lerpf(_dim, TALK_DIM if _talking else (0.0 if fades else ASK_DIM), weight)
	_root.modulate.a = lerpf(_root.modulate.a, READING_ALPHA if fades else 1.0, weight)
	var points := PackedVector2Array()
	points.resize(MAX_OUTLINES * MAX_POINTS)
	var counts := PackedInt32Array()
	counts.resize(MAX_OUTLINES)
	for i in mini(outlines.size(), MAX_OUTLINES):
		counts[i] = mini(outlines[i].size(), MAX_POINTS)
		for j in counts[i]:
			points[i * MAX_POINTS + j] = outlines[i][j]
	_material.set_shader_parameter("points", points)
	_material.set_shader_parameter("counts", counts)
	_material.set_shader_parameter("outline_count", mini(outlines.size(), MAX_OUTLINES))
	_material.set_shader_parameter("padding", PADDING)
	_material.set_shader_parameter("ring", ring)
	_material.set_shader_parameter("screen", screen)
	_material.set_shader_parameter("dim", _dim)
	_panel.reset_size()
	_panel.position = place(_panel.size, targets, obstacles, screen)

static func corners(rect: Rect2) -> PackedVector2Array:
	return [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]

static func bounds(outline: PackedVector2Array) -> Rect2:
	var rect := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		rect = rect.expand(point)
	return rect

# The spot for a note of this size beside the targets that covers the least of them and
# of the obstacles; near the middle of the screen when it is about nothing in particular
static func place(size: Vector2, targets: Array[Rect2], obstacles: Array[Rect2], screen: Vector2) -> Vector2:
	var most := screen - size - Vector2.ONE * MARGIN
	var around := Rect2(screen * 0.5, Vector2.ZERO)
	if not targets.is_empty():
		around = targets[0]
	for target in targets:
		around = around.merge(target)
	# Beside the whole panel a button is in, not on it
	for obstacle in obstacles:
		if not targets.is_empty() and obstacle.encloses(around):
			around = obstacle
	var middle := around.get_center() - size * 0.5
	var best := Vector2.ZERO
	var best_cost := INF
	var spots: Array[Vector2] = [
		Vector2(around.end.x + GAP, middle.y), Vector2(around.position.x - size.x - GAP, middle.y),
		Vector2(middle.x, around.position.y - size.y - GAP), Vector2(middle.x, around.end.y + GAP),
	]
	if targets.is_empty():
		spots = []
	# Anywhere else, the nearer the better, when beside it there's no room
	var sides := spots.size()
	for column in 7:
		for row in 7:
			spots.append(Vector2.ONE * MARGIN + (most - Vector2.ONE * MARGIN) * Vector2(column, row) / 6.0)
	for i in spots.size():
		var at := spots[i].clamp(Vector2.ONE * MARGIN, most)
		var note := Rect2(at, size)
		var cost := at.distance_to(spots[i]) * 0.01 if i < sides else 100.0 + at.distance_to(middle) * 10.0
		for rect: Rect2 in targets + obstacles:
			cost += note.intersection(rect.grow(PADDING)).get_area()
		if cost < best_cost:
			best_cost = cost
			best = at
	return best
