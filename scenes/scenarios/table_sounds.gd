class_name TableSounds
extends Node

# The table's short sound effects (assets/audio, made by tools/generate_sounds.py).
# TableView plays them as it shows each event. M turns them on and off, kept on disk.

const SETTINGS_PATH := "user://settings.cfg"
const NAMES: Array[StringName] = [&"card", &"reveal", &"hit", &"block", &"destroyed", &"threat", &"progress", &"victory", &"defeat"]
const VOICES := 8
const VOLUME_DB := -9.0
# The same sound again this soon (six cards dealt, a blow to everyone) would only get louder
const REPEAT_GAP := 0.07

static var muted := false
static var _settings_read := false

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last_played: Dictionary = {}

func _ready():
	name = "TableSounds"
	if not _settings_read:
		_settings_read = true
		var settings := ConfigFile.new()
		if settings.load(SETTINGS_PATH) == OK:
			muted = settings.get_value("sound", "muted", false)
	for sound in NAMES:
		_streams[sound] = load("res://assets/audio/%s.wav" % sound)
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.volume_db = VOLUME_DB
		add_child(voice)
		_players.append(voice)

# A sound still playing when the scene goes would keep its stream alive
func _exit_tree():
	for voice in _players:
		voice.stop()

func play(sound: StringName):
	var now := Time.get_ticks_msec() / 1000.0
	if muted or now - _last_played.get(sound, -1.0) < REPEAT_GAP:
		return
	_last_played[sound] = now
	var voice := _players[_next]
	_next = (_next + 1) % VOICES
	voice.stream = _streams[sound]
	# A little off each time, so repeated cards don't sound like a machine
	voice.pitch_scale = randf_range(0.95, 1.05)
	voice.play()

static func toggle_muted():
	muted = not muted
	var settings := ConfigFile.new()
	settings.load(SETTINGS_PATH)
	settings.set_value("sound", "muted", muted)
	settings.save(SETTINGS_PATH)
