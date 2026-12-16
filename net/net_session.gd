class_name NetSession
extends Node

# The network game of this machine, over ENet. Registered as the autoload `Net`, so
# it outlives the scene reloads that rebuild the table (undo, reconnect) and the
# switch from the lobby to the table. Wraps a NetHost or a NetClient, which hold
# the protocol; this node only moves their messages through two RPCs and turns
# connection events into their calls.
#
# A client that loses the host keeps its copy of the game on screen and tries to
# connect again every `retry_seconds`; the host gives it back its seat by name.

signal seats_changed
signal game_ready(label: String)
signal note(text: String)
signal refused(reason: String)
signal connection_changed(connected: bool)

const DEFAULT_PORT := 7777

var host: NetHost
var client: NetClient
var address := ""
var port := DEFAULT_PORT
var connected := false
var retry_seconds := 2.0
# An attempt to connect with no answer for this long is dropped for a new one: ENet
# spaces its own tries further and further apart, so a host that opens in the middle
# of an old attempt would wait many seconds for it
var connect_timeout := 3.0
var _retry_in := -1.0
var _connecting_for := -1.0

var active: bool:
	get: return host != null or client != null

var is_host: bool:
	get: return host != null

var in_game: bool:
	get: return engine != null

var engine: GameEngine:
	get:
		if host != null:
			return host.engine
		return client.engine if client != null else null

# The seat this machine plays
var seat: int:
	get: return 0 if host != null else (client.seat if client != null else -1)

# [{"name", "deck", "ready", "connected"}] in seat order
var seats: Array:
	get:
		if host != null:
			return host._public_seats()
		return client.seats if client != null else []

func _ready() -> void:
	# Clients talk only to the host
	if multiplayer is SceneMultiplayer:
		multiplayer.server_relay = false
	multiplayer.peer_connected.connect(func(_id: int): pass)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_lost)
	multiplayer.server_disconnected.connect(_on_connection_lost)

func _process(delta: float) -> void:
	if _connecting_for >= 0.0:
		_connecting_for += delta
		if _connecting_for > connect_timeout:
			multiplayer.multiplayer_peer.close()
			_on_connection_lost()
	if _retry_in < 0.0:
		return
	_retry_in -= delta
	if _retry_in < 0.0:
		_connect()

# ---------------------------------------------------------------- Starting

func host_game(player_name: String, deck: String, listen_port: int = DEFAULT_PORT) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(listen_port, NetHost.MAX_SEATS)
	if error != OK:
		return error
	multiplayer.multiplayer_peer = peer
	port = listen_port
	host = NetHost.new(player_name, deck)
	host.send = func(peer_id: int, message: Dictionary): _to_client.rpc_id(peer_id, message)
	# A connection replaced by a new one from the same player is dead: drop it at once
	host.drop = func(peer_id: int): multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)
	_relay(host)
	connected = true
	return OK

func join_game(player_name: String, deck: String, host_address: String, host_port: int = DEFAULT_PORT) -> Error:
	leave()
	address = host_address
	port = host_port
	client = NetClient.new(player_name, deck)
	client.send = func(message: Dictionary):
		if connected:
			_to_host.rpc_id(1, message)
	_relay(client)
	client.refused.connect(func(reason: String, fatal: bool):
		refused.emit(reason)
		if fatal:
			leave())
	return _connect()

func leave() -> void:
	_retry_in = -1.0
	_connecting_for = -1.0
	connected = false
	if multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	host = null
	client = null

func _relay(side: Object) -> void:
	side.seats_changed.connect(func(): seats_changed.emit())
	side.game_ready.connect(func(label: String): game_ready.emit(label))
	side.note.connect(func(text: String): note.emit(text))

func _connect() -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		_retry_later()
		return error
	multiplayer.multiplayer_peer = peer
	_connecting_for = 0.0
	return OK

func _retry_later() -> void:
	if client != null:
		_retry_in = retry_seconds

# ---------------------------------------------------------------- Playing

func set_deck(deck: String) -> void:
	if host != null:
		host.set_deck(deck)
	elif client != null:
		client.set_deck(deck)

func set_ready(on: bool) -> void:
	if client != null:
		client.set_ready(on)

func start_game(seed: int = 0) -> void:
	if host != null and host.can_start():
		host.start_game(seed if seed != 0 else randi())

func submit(player: int, answer: Variant, auto: bool = false) -> String:
	if host != null:
		return host.submit(player, answer, auto)
	if client != null:
		if not connected:
			return "not connected to the host"
		return client.submit(player, answer, auto)
	return "no network game"

# what: "undo", "phase" or "redo"
func request_undo(what: String) -> void:
	if host != null:
		host.request_undo(what, 0)
	elif client != null:
		client.request_undo(what)

func can_redo() -> bool:
	if host != null:
		return host.can_redo()
	return client != null and client.can_redo

func request_new_game() -> void:
	if host != null:
		if host.engine != null and host.engine.state.game_over:
			host.new_game(randi())
	elif client != null:
		client.request_new_game()

# The host drops a client (tests use it to cut a connection from the host's side)
func kick(seat_index: int) -> void:
	if host != null and seat_index > 0 and seat_index < host.seats.size():
		var peer: int = host.seats[seat_index]["peer"]
		if peer > 1:
			multiplayer.multiplayer_peer.disconnect_peer(peer)

# ---------------------------------------------------------------- Connection events

func _on_connected() -> void:
	_connecting_for = -1.0
	connected = true
	connection_changed.emit(true)
	client.connected()

func _on_connection_lost() -> void:
	if client == null:
		return
	var was_connected := connected
	connected = false
	_connecting_for = -1.0
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if was_connected:
		connection_changed.emit(false)
		note.emit("Lost the connection to the host, trying again…")
	_retry_later()

func _on_peer_disconnected(peer_id: int) -> void:
	if host != null:
		host.peer_left(peer_id)

# ---------------------------------------------------------------- Messages

@rpc("any_peer", "call_remote", "reliable")
func _to_host(message: Dictionary) -> void:
	if host != null:
		host.receive(multiplayer.get_remote_sender_id(), message)

@rpc("authority", "call_remote", "reliable")
func _to_client(message: Dictionary) -> void:
	if client != null:
		client.receive(message)
