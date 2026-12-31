class_name NetClient
extends RefCounted

# A client's side of a network game. Keeps a copy of the host's game: built from
# the host's save when the game starts (or when joining late, reconnecting, after
# an undo), then moved forward by replaying each answer the host accepted. The
# engine is deterministic, so the copy stays the same game; the hash the host sends
# with each answer proves it, and a copy that drifted asks the host for its save.
#
# The client never decides anything on its own: its answers go to the host, and
# only come back into the copy when the host sends them to everyone.

signal seats_changed
# The engine was replaced (game started, undo, redo, reconnect, resync): rebuild the table
signal game_ready(label: String)
signal note(text: String)
# The host turned down an answer; `fatal` when it turned the client away (name taken, full table)
signal refused(reason: String, fatal: bool)

# (message: Dictionary)
var send: Callable
var player_name: String
var deck: String
var ready := false
var seat := -1
var seats: Array = []
var engine: GameEngine
# How many times the copy drifted from the host's game (tests read it)
var desyncs := 0
# Whether the host has undone answers to bring back
var can_redo := false
# The fingerprint of this machine's rules, sent in the hello (tests change it)
var rules := RulesVersion.fingerprint()
var _resyncing := false
# The decision whose answer is on its way to the host, -1 when none is. It stays open in this
# copy until the answer comes back, and must not be answered again meanwhile
var awaiting := -1

func _init(client_name: String, client_deck: String) -> void:
	player_name = client_name
	deck = client_deck

func is_awaiting(decision: Decision) -> bool:
	return decision != null and decision.id == awaiting

var in_game: bool:
	get: return engine != null

# The connection is up: introduce yourself. Also after a reconnect
func connected() -> void:
	awaiting = -1
	send.call({"t": "hello", "name": player_name, "deck": deck, "protocol": NetHost.PROTOCOL, "rules": rules})
	if ready and not in_game:
		send.call({"t": "ready", "ready": true})

func set_deck(path: String) -> void:
	deck = path
	send.call({"t": "deck", "deck": path})

func set_ready(on: bool) -> void:
	ready = on
	send.call({"t": "ready", "ready": on})

# Sends an answer to the host. It reaches this copy of the game only when the host
# sends it back to everyone
func submit(player: int, answer: Variant, auto: bool = false) -> String:
	if not in_game:
		return "no game"
	var open := engine.pending_for(player)
	if player != seat or open == null:
		return "no decision of player %d is open" % player
	awaiting = open.id
	send.call({"t": "answer", "answer": answer, "auto": auto, "decision": open.id})
	return ""

func request_undo(what: String) -> void:
	send.call({"t": "undo", "what": what})

func request_new_game() -> void:
	send.call({"t": "new_game"})

func receive(message: Dictionary) -> void:
	match message.get("t", ""):
		"seats":
			seats = message["seats"]
			seat = int(message["you"])
			seats_changed.emit()
		"game":
			_rebuild(message)
		"answer":
			_apply(message)
		"refused":
			if int(message.get("decision", -1)) == awaiting:
				awaiting = -1
			refused.emit(str(message["reason"]), bool(message.get("fatal", false)))
		"note":
			note.emit(str(message["text"]))

func _rebuild(message: Dictionary) -> void:
	_resyncing = false
	awaiting = -1
	seats = message["seats"]
	for i in seats.size():
		if str(seats[i]["name"]).to_lower() == player_name.to_lower():
			seat = i
	engine = GameEngine.from_save(message["save"])
	can_redo = bool(message.get("redo", false))
	var label := str(message["label"])
	var here := engine.state.snapshot_hash()
	if here != int(message["hash"]):
		desyncs += 1
		label += " — but the rebuilt game differs from the host's (hash %d here, %d on the host): different game versions?" % [here, int(message["hash"])]
	seats_changed.emit()
	game_ready.emit(label)

func _apply(message: Dictionary) -> void:
	if _resyncing or not in_game:
		return
	var index := int(message["index"])
	if index != engine.history.size():
		_resync("answer %d arrived when this game has %d" % [index, engine.history.size()])
		return
	var entry: Dictionary = message["entry"]
	can_redo = bool(message.get("redo", false))
	var error := engine.submit(int(entry["player"]), entry["answer"], bool(entry.get("auto", false)))
	if error != "":
		_resync("the host's answer %d was refused here: %s" % [index, error])
		return
	var here := engine.state.snapshot_hash()
	if here != int(message["hash"]):
		_resync("after answer %d the state hash is %d here and %d on the host" % [index, here, int(message["hash"])])

# The copy drifted: say so clearly and ask the host for the game
func _resync(why: String) -> void:
	desyncs += 1
	_resyncing = true
	var text := "Desync (round %d, %s): %s. Asking the host for the game" % [engine.state.round_number,
		GameState.Phase.keys()[engine.state.phase].capitalize(), why]
	note.emit(text)
	send.call({"t": "resync"})
