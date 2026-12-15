class_name PlayersPanel
extends PanelContainer

# With more than one player: a line per player with name, threat, cards in hand
# and in the deck. The first player has a star, the player the game is waiting on
# is lit, and a player who lost the connection or was eliminated is dimmed.

const WAITING_COLOR := Color(1.0, 0.85, 0.45)
const IDLE_COLOR := Color(0.85, 0.82, 0.75)
const GONE_COLOR := Color(0.5, 0.5, 0.5)

# A click on a player's line: show their board
signal player_clicked(index: int)

var _rows: VBoxContainer
var _labels: Array[RichTextLabel] = []

func _init() -> void:
	name = "PlayersPanel"
	add_theme_stylebox_override("panel", ScenarioUI._panel_style())
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	add_child(_rows)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

# Under the phases panel, at least as wide and with the same right edge, wherever
# the layout puts that
func _ready() -> void:
	var phases: Control = (get_parent() as ScenarioUI).phases_panel
	phases.item_rect_changed.connect(_follow.bind(phases))
	resized.connect(_follow.bind(phases))
	_follow.call_deferred(phases)

func _follow(phases: Control) -> void:
	custom_minimum_size.x = phases.size.x
	global_position = phases.global_position + Vector2(phases.size.x - size.x, phases.size.y + 10)

# `connected[i]` false for a player whose machine is not connected
func refresh(state: GameState, names: Array, deciding: Array, connected: Array) -> void:
	while _labels.size() < state.players.size():
		var label := RichTextLabel.new()
		label.bbcode_enabled = true
		label.fit_content = true
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.add_theme_font_size_override("normal_font_size", 13)
		label.add_theme_font_size_override("bold_font_size", 15)
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var index := _labels.size()
		label.gui_input.connect(func(event: InputEvent):
			var click := event as InputEventMouseButton
			if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
				player_clicked.emit(index))
		_rows.add_child(label)
		_labels.append(label)
	for player: PlayerState in state.players:
		var i := player.index
		var gone: bool = player.eliminated or (i < connected.size() and not connected[i])
		var color := GONE_COLOR if gone else (WAITING_COLOR if i in deciding else IDLE_COLOR)
		var marker := "★ " if i == state.first_player else "   "
		var status := ""
		if player.eliminated:
			status = "  (out)"
		elif gone:
			status = "  (offline)"
		elif i in deciding:
			status = "  ◀"
		_labels[i].text = "[color=#%s]%s[b]%s[/b]%s\n     threat %d · hand %d · deck %d[/color]" % [
			color.to_html(false), marker, names[i] if i < names.size() else "Player %d" % (i + 1), status,
			player.threat, state.zone(GameState.Zone.HAND, i).size(), state.zone(GameState.Zone.DECK, i).size()]
