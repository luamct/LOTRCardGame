class_name NetHost
extends RefCounted

# The host's side of a network game. The host's GameEngine is the game: it seats
# the players in the lobby, starts the game, accepts each answer (from its own
# table or from a client) and sends every accepted answer to all clients, with the
# hash of the state it led to. Clients replay those answers on a copy of the
# engine (NetClient) and compare hashes, so a client that drifts away is caught
# and rebuilt from the host's save.
#
# Joining late, reconnecting, undo, redo and a new game are all the same message:
# the save (seed, decks and answers), from which a client rebuilds the game and
# the table.
#
# Knows nothing about sockets: messages go out through `send`, and come in
# through receive(). NetSession wires them to ENet; tests wire two of these
# objects directly.

signal seats_changed
# The engine was replaced (game started, undo, redo, new game): rebuild the table
signal game_ready(label: String)
# A line for the game log (who joined, who left, who undid)
signal note(text: String)

const PROTOCOL := 1
# The host's own peer id, as ENet numbers the server
const LOCAL := 1
const MAX_SEATS := 4
const SCENARIO := "res://assets/resources/scenarios/Passage Through Mirkwood.tres"

# (peer: int, message: Dictionary)
var send: Callable
# (peer: int): drops a connection; optional
var drop: Callable
# One per player, in seat order: {"name", "deck", "ready", "peer"}; peer 0 = disconnected
var seats: Array[Dictionary] = []
var engine: GameEngine
# Answers undone, kept for redo while play repeats them
var _future: Array = []

func _init(host_name: String, deck: String) -> void:
	seats.append({"name": host_name, "deck": deck, "ready": true, "peer": LOCAL})

var in_game: bool:
	get: return engine != null

func seat_of_peer(peer: int) -> int:
	for i in seats.size():
		if seats[i]["peer"] == peer:
			return i
	return -1

# ---------------------------------------------------------------- Lobby

func set_deck(deck: String) -> void:
	_set_seat(LOCAL, "deck", deck)

func can_start() -> bool:
	return not in_game and seats.all(func(seat: Dictionary): return seat["ready"] and seat["peer"] != 0)

func start_game(seed: int) -> void:
	var decklists: Array[DeckList] = []
	for seat in seats:
		decklists.append(load(seat["deck"]))
	engine = GameEngine.new()
	engine.start(GameSetup.new(seed, load(SCENARIO), decklists))
	_future.clear()
	_replace_engine(engine, "Game started: %s" % ", ".join(seats.map(func(s: Dictionary): return s["name"])))

# A fresh game for the same seats and decks
func new_game(seed: int) -> void:
	start_game(seed)

# ---------------------------------------------------------------- Messages

func receive(peer: int, message: Dictionary) -> void:
	var seat := seat_of_peer(peer)
	match message.get("t", ""):
		"hello":
			_hello(peer, message)
		"deck":
			if not in_game:
				_set_seat(peer, "deck", str(message["deck"]))
		"ready":
			if not in_game:
				_set_seat(peer, "ready", bool(message["ready"]))
		"answer":
			if seat < 0 or not in_game:
				return
			if int(message["at"]) != engine.history.size():
				send.call(peer, {"t": "refused", "reason": "the game moved on before that answer arrived"})
				return
			var error := _submit(seat, message["answer"], bool(message.get("auto", false)))
			if error != "":
				send.call(peer, {"t": "refused", "reason": error})
		"undo":
			if seat >= 0 and in_game:
				request_undo(str(message["what"]), seat)
		"resync":
			if seat >= 0 and in_game:
				send.call(peer, _game_message("Resynced with the host"))
		"new_game":
			if seat >= 0 and in_game and engine.state.game_over:
				new_game(randi())

func peer_left(peer: int) -> void:
	var seat := seat_of_peer(peer)
	if seat < 0:
		return
	if in_game:
		seats[seat]["peer"] = 0
		note.emit("%s disconnected" % seats[seat]["name"])
		_broadcast({"t": "note", "text": "%s disconnected" % seats[seat]["name"]})
	else:
		seats.remove_at(seat)
	_seats_changed()

func _hello(peer: int, message: Dictionary) -> void:
	var player_name := str(message.get("name", "")).strip_edges()
	if int(message.get("protocol", 0)) != PROTOCOL:
		_turn_away(peer, "different game version (protocol %s, host has %d)" % [message.get("protocol"), PROTOCOL])
		return
	if player_name == "":
		_turn_away(peer, "a name is needed")
		return
	var seat := _seat_named(player_name)
	if in_game:
		# Only someone who was seated can come back, to the seat they left
		if seat < 0:
			_turn_away(peer, "the game has started without %s" % player_name)
			return
		# Still seated: the old connection is dead but has not timed out yet (the game
		# crashed or was closed and opened again). The new one takes the seat
		var old_peer: int = seats[seat]["peer"]
		if old_peer == LOCAL:
			_turn_away(peer, "%s is the host's name" % player_name)
			return
		if old_peer != 0 and drop.is_valid():
			drop.call(old_peer)
		seats[seat]["peer"] = peer
		_seats_changed()
		note.emit("%s reconnected" % player_name)
		_broadcast({"t": "note", "text": "%s reconnected" % player_name}, peer)
		send.call(peer, _game_message("Joined the game in progress"))
		return
	if seat >= 0:
		_turn_away(peer, "the name %s is taken" % player_name)
		return
	if seats.size() >= MAX_SEATS:
		_turn_away(peer, "the table is full")
		return
	seats.append({"name": player_name, "deck": str(message.get("deck", seats[0]["deck"])), "ready": false, "peer": peer})
	note.emit("%s joined" % player_name)
	_seats_changed()

func _turn_away(peer: int, reason: String) -> void:
	send.call(peer, {"t": "refused", "reason": reason, "fatal": true})

# ---------------------------------------------------------------- Answers

# An answer from the host's own table
func submit(player: int, answer: Variant, auto: bool = false) -> String:
	if not in_game:
		return "no game"
	if player < 0 or player >= seats.size() or seats[player]["peer"] != LOCAL:
		return "player %d is not at this table" % player
	return _submit(player, answer, auto)

func _submit(player: int, answer: Variant, auto: bool) -> String:
	var error := engine.submit(player, answer, auto)
	if error != "":
		return error
	var index := engine.history.size() - 1
	_forget_future_if_diverged()
	_broadcast({"t": "answer", "index": index, "entry": engine.history[index], "hash": engine.state.snapshot_hash(),
		"redo": can_redo()})
	return ""

# ---------------------------------------------------------------- Undo
# The same as undo at a solo table (UndoHistory), done here for everyone: the host
# rebuilds the game with fewer answers and sends the save to every table

func request_undo(what: String, player: int) -> void:
	var count := -1
	match what:
		"undo":
			count = engine.undo_point(player)
		"phase":
			count = engine.phase_start_point(player)
		"redo":
			_redo(player)
			return
	if count < 0:
		return
	if not can_redo():
		_future = engine.history.duplicate(true)
	var label := "Undo by %s" % seats[player]["name"] if what == "undo" else "%s went back to the start of the phase" % seats[player]["name"]
	_replace_engine(engine.rewound(count), label)

func can_redo() -> bool:
	return in_game and _future.size() > engine.history.size()

func _redo(player: int) -> void:
	if not can_redo():
		return
	var target := _future.size()
	for i in range(engine.history.size() + 1, _future.size()):
		if GameEngine._is_choice_of(_future[i], player):
			target = i
			break
	var save := {"setup": engine.setup.to_dict(), "history": _future.slice(0, target).duplicate(true)}
	_replace_engine(GameEngine.from_save(save), "Redo by %s" % seats[player]["name"])

func _forget_future_if_diverged() -> void:
	var last := engine.history.size() - 1
	if last < 0 or last >= _future.size() or var_to_str(_future[last]) != var_to_str(engine.history[last]):
		_future.clear()

# ---------------------------------------------------------------- Sending

func _replace_engine(new_engine: GameEngine, label: String) -> void:
	engine = new_engine
	game_ready.emit(label)
	_broadcast(_game_message(label))

func _game_message(label: String) -> Dictionary:
	return {"t": "game", "save": engine.to_save(), "hash": engine.state.snapshot_hash(), "label": label,
		"seats": _public_seats(), "redo": can_redo()}

func _broadcast(message: Dictionary, except_peer: int = -1) -> void:
	for seat in seats:
		var peer: int = seat["peer"]
		if peer != LOCAL and peer != 0 and peer != except_peer:
			send.call(peer, message)

func _seats_changed() -> void:
	for seat in seats:
		var peer: int = seat["peer"]
		if peer != LOCAL and peer != 0:
			send.call(peer, {"t": "seats", "seats": _public_seats(), "you": seat_of_peer(peer)})
	seats_changed.emit()

func _public_seats() -> Array:
	return seats.map(func(seat: Dictionary): return {"name": seat["name"], "deck": seat["deck"],
		"ready": seat["ready"], "connected": seat["peer"] != 0})

func _set_seat(peer: int, key: String, value: Variant) -> void:
	var seat := seat_of_peer(peer)
	if seat >= 0 and seats[seat][key] != value:
		seats[seat][key] = value
		_seats_changed()

func _seat_named(player_name: String) -> int:
	for i in seats.size():
		if seats[i]["name"].to_lower() == player_name.to_lower():
			return i
	return -1
