class_name NetSession
extends Node

# The network game of this machine. Registered as the autoload `Net`, so it outlives
# the scene reloads that rebuild the table (undo, reconnect) and the switch from the
# lobby to the table. Wraps a NetHost or a NetClient, which hold the protocol; this
# node only moves their messages and turns connection events into their calls.
#
# Two ways to reach the others: directly over ENet (host_game / join_game, the host's
# address and port: a LAN, or a VPN like Tailscale), or online through a relay
# (host_online / join_online, a room code: nobody opens a port). The relay
# (net/relay/) only passes messages along; the host still runs the game.
#
# A client that loses the host keeps its copy of the game on screen and tries to
# connect again every `retry_seconds`; the host gives it back its seat by name.
# Online, a host that loses the relay opens the same room again, and its guests wait
# in it meanwhile.

signal seats_changed
signal game_ready(label: String)
signal note(text: String)
signal refused(reason: String)
signal connection_changed(connected: bool)
# Online, the host's room is open: the others join with `code`
signal room_opened(code: String)

const DEFAULT_PORT := 7777
const RELAY_URL := "wss://lotr-relay.fly.dev"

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
# The relay may be asleep and take a few seconds to wake for the first connection
var relay_connect_timeout := 20.0
var _retry_in := -1.0
var _connecting_for := -1.0
# Online games: the relay, and the room (the code the host got, or the one a guest joins)
var relay_url := ""
var room := ""
var _link: RelayLink

var online: bool:
	get: return relay_url != ""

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
	if _link != null:
		_link.poll()
	if _connecting_for >= 0.0:
		_connecting_for += delta
		if _connecting_for > (relay_connect_timeout if online else connect_timeout):
			if online:
				_link.close()
				_on_relay_closed()
			else:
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

# Opens a game online: the relay gives a room code (or the one asked for, to open the
# same room again), which `room_opened` brings
func host_online(player_name: String, deck: String, url: String = RELAY_URL, room_code: String = "") -> Error:
	leave()
	relay_url = url
	room = room_code
	host = NetHost.new(player_name, deck)
	host.send = func(peer_id: int, message: Dictionary):
		if _link != null:
			_link.send(peer_id, message)
	host.drop = func(peer_id: int):
		if _link != null:
			_link.drop(peer_id)
	_relay(host)
	return _connect()

func join_online(player_name: String, deck: String, room_code: String, url: String = RELAY_URL) -> Error:
	leave()
	relay_url = url
	room = RelayServer.normalize_code(room_code)
	client = NetClient.new(player_name, deck)
	client.send = func(message: Dictionary):
		if connected and _link != null:
			_link.send(RelayServer.HOST_ID, message)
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
	relay_url = ""
	if _link != null:
		_link.close()
		_link = null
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
	if online:
		return _open_link()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		_retry_later()
		return error
	multiplayer.multiplayer_peer = peer
	_connecting_for = 0.0
	return OK

func _retry_later() -> void:
	if client != null or (online and host != null):
		_retry_in = retry_seconds

func _open_link() -> Error:
	var link := RelayLink.new()
	_link = link
	var mine := func() -> bool: return _link == link
	link.room_opened.connect(func(code: String):
		if mine.call():
			_on_room_opened(code))
	link.host_reachable.connect(func(on: bool):
		if not mine.call():
			return
		_connecting_for = -1.0
		if on:
			_on_connected()
		elif connected:
			_on_host_gone()
		else:
			note.emit("In room %s, waiting for the host to open it…" % link.code))
	link.peer_joined.connect(func(_id: int): pass)
	link.peer_left.connect(func(id: int):
		if mine.call():
			_on_peer_disconnected(id))
	link.message.connect(func(from: int, message: Dictionary):
		if not mine.call():
			return
		if host != null:
			host.receive(from, message)
		elif client != null:
			client.receive(message))
	link.failed.connect(func(reason: String, fatal: bool):
		if not mine.call():
			return
		refused.emit("the relay said: " + reason)
		if fatal:
			leave())
	link.closed.connect(func():
		if mine.call():
			_on_relay_closed())
	var error := link.open(relay_url, host != null, room)
	if error != OK:
		_link = null
		_retry_later()
		return error
	_connecting_for = 0.0
	return OK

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

# Whether this decision was answered here and the host has not replied yet
func is_awaiting(decision: Decision) -> bool:
	return client != null and client.is_awaiting(decision)

# what: "undo", "cancel", "phase" or "redo"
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
			if online:
				_link.drop(peer)
			else:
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

func _on_room_opened(code: String) -> void:
	_connecting_for = -1.0
	room = code
	var was_connected := connected
	connected = true
	if not was_connected:
		connection_changed.emit(true)
	room_opened.emit(code)

# A guest's host left the room; it may come back, and the guest waits in the room
func _on_host_gone() -> void:
	connected = false
	connection_changed.emit(false)
	note.emit("The host left the room, waiting for it to come back…")

func _on_relay_closed() -> void:
	_link = null
	_connecting_for = -1.0
	var was_connected := connected
	connected = false
	if was_connected:
		connection_changed.emit(false)
		note.emit("Lost the connection to the relay, trying again…")
	if host != null:
		# Its guests wait in the room, and say hello again when it is open again
		for i in range(1, host.seats.size()):
			if host.seats[i]["peer"] != 0:
				host.peer_left(host.seats[i]["peer"])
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
