extends Node

## Client TCP du serveur de course.
## Protocole : un objet JSON par ligne. Synchronise l'horloge locale sur celle du serveur
## (ping/pong, on garde l'échantillon au plus faible aller-retour).

signal connected
signal disconnected
signal message_received(msg: Dictionary)

const RECONNECT_DELAY := 3.0
const CONNECT_TIMEOUT := 5.0
const PING_INTERVAL_SYNCING := 0.2
const PING_INTERVAL_SYNCED := 2.0
const CLOCK_SAMPLES := 15
const MIN_SAMPLES_FOR_SYNC := 5

var host := ""
var port := 24680
## Vrai dès qu'une synchro d'horloge a réussi (reste vrai après une déconnexion).
var clock_synced := false

var _peer: StreamPeerTCP = null
var _buffer := PackedByteArray()
var _was_connected := false
var _reconnect_timer := 0.0
var _connect_timer := 0.0
var _ping_timer := 0.0
var _samples: Array = []  # [rtt_ms, offset_ms]
var _clock_offset := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func is_online() -> bool:
	return _was_connected


static func local_ms() -> float:
	return Time.get_ticks_usec() / 1000.0


func server_now_ms() -> float:
	return local_ms() + _clock_offset


func send(msg: Dictionary) -> void:
	if not _was_connected:
		return
	var err := _peer.put_data((JSON.stringify(msg) + "\n").to_utf8_buffer())
	if err != OK:
		_drop()


func _process(delta: float) -> void:
	if host.is_empty():
		return

	if _peer == null:
		_reconnect_timer -= delta
		if _reconnect_timer <= 0.0:
			_open()
		return

	_peer.poll()
	match _peer.get_status():
		StreamPeerTCP.STATUS_CONNECTING:
			_connect_timer -= delta
			if _connect_timer <= 0.0:
				_drop()
		StreamPeerTCP.STATUS_CONNECTED:
			if not _was_connected:
				_was_connected = true
				_samples.clear()
				_ping_timer = 0.0
				connected.emit()
			_read()
			if _peer == null:
				return
			_ping_timer -= delta
			if _ping_timer <= 0.0:
				_ping_timer = PING_INTERVAL_SYNCED if _samples.size() >= MIN_SAMPLES_FOR_SYNC else PING_INTERVAL_SYNCING
				send({"t": "ping", "c": local_ms()})
		_:
			_drop()


func _open() -> void:
	_peer = StreamPeerTCP.new()
	_connect_timer = CONNECT_TIMEOUT
	if _peer.connect_to_host(host, port) != OK:
		_drop()
		return
	_peer.set_no_delay(true)


func _drop() -> void:
	if _peer:
		_peer.disconnect_from_host()
	_peer = null
	_buffer.clear()
	_reconnect_timer = RECONNECT_DELAY
	if _was_connected:
		_was_connected = false
		disconnected.emit()


func _read() -> void:
	var available := _peer.get_available_bytes()
	if available <= 0:
		return
	var result: Array = _peer.get_partial_data(available)
	if result[0] != OK:
		_drop()
		return
	_buffer.append_array(result[1])

	var newline := _buffer.find(10)
	while newline >= 0:
		var line := _buffer.slice(0, newline).get_string_from_utf8()
		_buffer = _buffer.slice(newline + 1)
		var msg = JSON.parse_string(line)
		if msg is Dictionary:
			_handle(msg)
		newline = _buffer.find(10)


func _handle(msg: Dictionary) -> void:
	if msg.get("t") != "pong":
		message_received.emit(msg)
		return

	var now := local_ms()
	var sent: float = msg.get("c", now)
	var server_time: float = msg.get("s", 0.0)
	_samples.append([now - sent, server_time - (sent + now) / 2.0])
	if _samples.size() > CLOCK_SAMPLES:
		_samples.pop_front()

	var best: Array = _samples[0]
	for sample in _samples:
		if sample[0] < best[0]:
			best = sample
	_clock_offset = best[1]
	if _samples.size() >= MIN_SAMPLES_FOR_SYNC:
		clock_synced = true
