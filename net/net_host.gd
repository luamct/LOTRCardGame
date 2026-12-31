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

# 4: undo takes "cancel". 3: the hello carries the rules' fingerprint. A host of 2 doesn't compare it, so it
# has to turn a client of 3 away by the number
const PROTOCOL := 4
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
# The fingerprint of the host's rules: a client with another one would replay the same
# answers into a different game (tests change it)
var rules := RulesVersion.fingerprint()
var _redo := UndoStack.new()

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
	return not in_game and seats.all(func(seat: Dictionary): return seat["ready"] and seat["peer"] != 0) \
		and shared_heroes().is_empty()

# The unique heroes in more than one seat's deck: the game waits until someone picks
# another deck, since only the first seat's copy could enter play
func shared_heroes() -> Array[String]:
	return GameSetup.shared_heroes(seats.map(func(seat: Dictionary): return load(seat["deck"])))

func start_game(seed: int) -> void:
	var decklists: Array[DeckList] = []
	for seat in seats:
		decklists.append(load(seat["deck"]))
	engine = GameEngine.new()
	engine.start(GameSetup.new(seed, load(SCENARIO), decklists))
	_redo.clear()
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
			var open := engine.pending_for(seat)
			if open == null or open.id != int(message["decision"]):
				send.call(peer, {"t": "refused", "reason": "the game moved on before that answer arrived", "decision": int(message["decision"])})
				return
			var error := _submit(seat, message["answer"], bool(message.get("auto", false)))
			if error != "":
				send.call(peer, {"t": "refused", "reason": error, "decision": open.id})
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
	var theirs := str(message.get("rules", ""))
	if theirs != rules:
		_turn_away(peer, "different game version (rules %s, host has %s): update both to the same commit" % [theirs, rules])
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
	_redo.forget_if_diverged(engine.history)
	_broadcast({"t": "answer", "index": index, "entry": engine.history[index], "hash": engine.state.snapshot_hash(),
		"redo": can_redo()})
	return ""

# ---------------------------------------------------------------- Undo
# The same as undo at a solo table (UndoHistory), done here for everyone: the host
# rebuilds the game with fewer answers and sends the save to every table

func request_undo(what: String, player: int) -> void:
	var name: String = seats[player]["name"]
	match what:
		"undo":
			var save := engine.undo_save(player)
			if save.is_empty():
				return
			_rewind(GameEngine.from_save(save, true), "Undo by %s" % name)
		"cancel":
			var save := engine.cancel_save(player)
			if save.is_empty():
				return
			_rewind(GameEngine.from_save(save, true), "%s canceled a play" % name)
		"phase":
			var count := engine.phase_start_point(player)
			if count < 0:
				return
			_rewind(engine.rewound(count), "%s went back to the start of the phase" % name)
		"redo":
			var history := _redo.pop(engine.history)
			if history.is_empty():
				return
			_replace_engine(GameEngine.from_save({"setup": engine.setup.to_dict(), "history": history}), "Redo by %s" % name)

func can_redo() -> bool:
	return in_game and _redo.can_redo(engine.history)

func _rewind(rebuilt: GameEngine, label: String) -> void:
	_redo.push(engine.history, rebuilt.history)
	_replace_engine(rebuilt, label)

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
