class_name NetTable
extends RefCounted

# A host and its clients wired together in memory, for tests. Messages wait in a
# queue until pump(), and each goes through var_to_bytes / bytes_to_var on the way,
# as it would through ENet. Bots answer for every seat, each one reading the copy of
# the game on its own machine.

const DECK := "res://assets/resources/decks/decklist_1.tres"

var host: NetHost
# Peer id -> NetClient
var clients: Dictionary = {}
var _queue: Array = []
var _next_peer := 2
var _bots: Dictionary = {}
var randomness := 0.0

func _init(host_name: String = "Ana") -> void:
	host = NetHost.new(host_name, DECK)
	host.send = func(peer: int, message: Dictionary): _queue.append([peer, _wire(message)])

# A new machine joining: returns its peer id
# deck: by default the next of GameSetup.SEAT_DECKS, so no two seats share a hero
func join(client_name: String, deck: String = "") -> int:
	if deck == "":
		deck = GameSetup.SEAT_DECKS[(_next_peer - 1) % GameSetup.SEAT_DECKS.size()]
	var peer := _next_peer
	_next_peer += 1
	var client := NetClient.new(client_name, deck)
	client.send = func(message: Dictionary): _queue.append([-peer, _wire(message)])
	clients[peer] = client
	client.connected()
	pump()
	return peer

# The machine lost its connection (the host notices; the client object is dropped)
func drop(peer: int) -> void:
	clients.erase(peer)
	_queue = _queue.filter(func(item: Array): return absi(item[0]) != peer)
	host.peer_left(peer)

func client_at(seat: int) -> NetClient:
	for client: NetClient in clients.values():
		if client.seat == seat:
			return client
	return null

# Delivers queued messages until none are left. Positive keys go to clients, negative to the host
func pump() -> void:
	while not _queue.is_empty():
		var item: Array = _queue.pop_front()
		var peer: int = item[0]
		if peer > 0:
			if clients.has(peer):
				clients[peer].receive(item[1])
		else:
			host.receive(-peer, item[1])

func start(seed: int) -> void:
	for client: NetClient in clients.values():
		client.set_ready(true)
	pump()
	assert(host.can_start())
	host.start_game(seed)
	pump()

# The engine on the machine where `seat` plays
func engine_of(seat: int) -> GameEngine:
	return host.engine if seat == 0 else client_at(seat).engine

# One answer by the bot of whoever must decide, sent from their machine
func step() -> String:
	var decision := host.engine.pending
	if decision == null:
		return "no decision pending"
	var seat := decision.player
	var engine := engine_of(seat)
	var answer: Variant = _bot(seat, engine).answer(engine.pending_for(seat))
	var error := ""
	if seat == 0:
		error = host.submit(0, answer)
	else:
		error = client_at(seat).submit(seat, answer)
	pump()
	return error

# Every machine whose player has a decision open answers it before any message
# arrives, as when players choose at the same time. Answers to a decision that
# changed meanwhile are refused, which is fine; returns how many were accepted
func step_together() -> int:
	var before := host.engine.history.size()
	for seat in seats_count():
		var engine := engine_of(seat)
		var open := engine.pending_for(seat)
		if open == null:
			continue
		var answer: Variant = _bot(seat, engine).answer(open)
		if seat == 0:
			host.submit(0, answer)
		else:
			client_at(seat).submit(seat, answer)
	pump()
	return host.engine.history.size() - before

func seats_count() -> int:
	return host.seats.size()

func play(max_answers: int) -> String:
	for i in max_answers:
		if host.engine.state.game_over:
			return ""
		var error := step()
		if error != "":
			return error
	return ""

func hashes() -> Array:
	var result := [host.engine.state.snapshot_hash()]
	for client: NetClient in clients.values():
		result.append(client.engine.state.snapshot_hash())
	return result

func _bot(seat: int, engine: GameEngine) -> BotPlayer:
	if not _bots.has(seat) or _bots[seat].engine != engine:
		_bots[seat] = BotPlayer.new(engine, seat, randomness, 100 + seat)
	return _bots[seat]

static func _wire(message: Dictionary) -> Dictionary:
	return bytes_to_var(var_to_bytes(message))
