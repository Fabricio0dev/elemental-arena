extends Node
## Multiplayer Wi-Fi local sem servidores externos:
##  * Descoberta automática por broadcast UDP (porta 42777) + conexão direta por IP.
##  * Convite/aceite com reenvio (handshake confiável sobre UDP).
##  * Sessão ENet (porta 42778): quem convida é o Host autoritativo, quem aceita é o Client.

signal peers_updated
signal invite_received(invite: Dictionary)
signal invite_closed(invite_id: String, reason: String)
signal invite_answered(accepted: bool, reason: String)
signal session_started(as_host: bool)
signal session_failed(reason: String)
signal session_ended(reason: String)
signal message_received(kind: String, data: Dictionary)
signal input_received(frame: int, dir: Vector2i, buttons: int)
signal snapshot_received(snapshot: Array)
signal game_event_received(kind: String, data: Array)

enum Status { IDLE, DISCOVERING, INVITING, INVITED, CONNECTING, CONNECTED }

var status: Status = Status.IDLE
## id -> {id, name, ip, status, port, last_seen}
var peers: Dictionary = {}
## Último valor recebido de cada tipo de mensagem (permite que telas recém-carregadas leiam o estado).
var lobby_state: Dictionary = {}
var remote_name: String = ""
var is_host: bool = false
var last_error: String = ""
var local_addresses: PackedStringArray = PackedStringArray()

var _udp: PacketPeerUDP
var _announce_timer: float = 0.0
var _broadcast_targets: PackedStringArray = PackedStringArray()
var _enet: ENetMultiplayerPeer
var _outgoing: Dictionary = {}
var _incoming: Dictionary = {}
var _connect_timeout: float = 0.0
var _handled_invites: Dictionary = {}
var _signals_connected: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)


func local_id() -> String:
	return SettingsManager.player_id()


func local_name() -> String:
	return SettingsManager.player_name()


func is_session_active() -> bool:
	return status == Status.CONNECTED


func is_discovering() -> bool:
	return _udp != null


# ---------------------------------------------------------------------------------------------
# Descoberta
# ---------------------------------------------------------------------------------------------
func start_discovery() -> bool:
	if _udp != null:
		return true
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	var err := _udp.bind(LanProtocol.DISCOVERY_PORT, "0.0.0.0")
	if err != OK:
		last_error = "Não foi possível abrir a porta UDP %d (%s)." % [LanProtocol.DISCOVERY_PORT, error_string(err)]
		_udp = null
		return false
	refresh_interfaces()
	if status == Status.IDLE:
		status = Status.DISCOVERING
	_announce_timer = 0.0
	return true


func stop_discovery() -> void:
	if _udp != null:
		_udp.close()
		_udp = null
	peers.clear()
	if status == Status.DISCOVERING:
		status = Status.IDLE
	peers_updated.emit()


func refresh_interfaces() -> void:
	local_addresses = LanProtocol.local_ipv4_addresses()
	_broadcast_targets = LanProtocol.broadcast_addresses(local_addresses)


func _send_udp(ip: String, port: int, bytes: PackedByteArray) -> void:
	if _udp == null:
		return
	_udp.set_dest_address(ip, port)
	_udp.put_packet(bytes)


func _announce() -> void:
	var st := LanProtocol.STATUS_IN_MATCH if status in [Status.CONNECTED, Status.CONNECTING] else LanProtocol.STATUS_AVAILABLE
	var pkt := LanProtocol.make_announce(local_id(), local_name(), st, LanProtocol.GAME_PORT)
	for target in _broadcast_targets:
		_send_udp(target, LanProtocol.DISCOVERY_PORT, pkt)


func _process(delta: float) -> void:
	if _udp != null:
		_poll_udp()
		_announce_timer -= delta
		if _announce_timer <= 0.0:
			_announce_timer = LanProtocol.ANNOUNCE_INTERVAL
			if Engine.get_process_frames() % 10 == 0:
				refresh_interfaces()
			_announce()
		_prune_peers()
	_update_invites(delta)


func _poll_udp() -> void:
	var guard := 0
	while _udp != null and _udp.get_available_packet_count() > 0 and guard < 64:
		guard += 1
		var pkt := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var msg := LanProtocol.parse(pkt)
		if msg.is_empty():
			continue
		if String(msg["id"]) == local_id():
			continue
		_handle_packet(msg, ip)


func _handle_packet(msg: Dictionary, ip: String) -> void:
	match String(msg["type"]):
		LanProtocol.TYPE_ANNOUNCE:
			var pid := String(msg["id"])
			var is_new := not peers.has(pid)
			var prev_status := "" if is_new else String(peers[pid].get("status", ""))
			var prev_name := "" if is_new else String(peers[pid].get("name", ""))
			peers[pid] = {
				"id": pid, "name": String(msg["name"]), "ip": ip, "status": String(msg["status"]),
				"port": int(msg["port"]), "last_seen": Time.get_ticks_msec(),
			}
			if is_new or prev_status != String(msg["status"]) or prev_name != String(msg["name"]):
				peers_updated.emit()
		LanProtocol.TYPE_INVITE:
			_on_invite_packet(msg, ip)
		LanProtocol.TYPE_INVITE_RESPONSE:
			_on_invite_response(msg)
		LanProtocol.TYPE_INVITE_CANCEL:
			if not _incoming.is_empty() and String(_incoming["invite_id"]) == String(msg["invite_id"]):
				var iid := String(_incoming["invite_id"])
				_incoming = {}
				if status == Status.INVITED:
					status = Status.DISCOVERING
				invite_closed.emit(iid, "O convite foi cancelado.")


func _prune_peers() -> void:
	var now := Time.get_ticks_msec()
	var removed := false
	for pid in peers.keys():
		if now - int(peers[pid]["last_seen"]) > int(LanProtocol.PEER_TIMEOUT * 1000.0):
			peers.erase(pid)
			removed = true
	if removed:
		peers_updated.emit()


func get_peer_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid in peers.keys():
		out.append(peers[pid])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["name"]) < String(b["name"]))
	return out


# ---------------------------------------------------------------------------------------------
# Convites
# ---------------------------------------------------------------------------------------------
func send_invite(peer_id: String) -> bool:
	if not peers.has(peer_id):
		last_error = "Jogador não está mais disponível."
		return false
	var p: Dictionary = peers[peer_id]
	if String(p["status"]) != LanProtocol.STATUS_AVAILABLE:
		last_error = "%s já está em uma partida." % String(p["name"])
		return false
	return _send_invite_to(String(p["ip"]), String(p["name"]))


func send_invite_to_ip(ip: String) -> bool:
	var clean := ip.strip_edges()
	if not LanProtocol.is_valid_ipv4(clean):
		last_error = "Endereço IP inválido."
		return false
	if not start_discovery():
		return false
	return _send_invite_to(clean, clean)


func _send_invite_to(ip: String, label: String) -> bool:
	if status in [Status.INVITING, Status.CONNECTING, Status.CONNECTED]:
		last_error = "Já existe um convite ou partida em andamento."
		return false
	_close_enet()
	_enet = ENetMultiplayerPeer.new()
	var err := _enet.create_server(LanProtocol.GAME_PORT, 1)
	if err != OK:
		last_error = "Não foi possível abrir a porta de jogo %d (%s)." % [LanProtocol.GAME_PORT, error_string(err)]
		_enet = null
		return false
	multiplayer.multiplayer_peer = _enet
	_connect_multiplayer_signals()
	is_host = true
	remote_name = label
	_outgoing = {
		"invite_id": LanProtocol.generate_uuid(), "ip": ip, "label": label,
		"time_left": LanProtocol.INVITE_TIMEOUT, "resend": 0.0,
	}
	status = Status.INVITING
	return true


func cancel_invite() -> void:
	if _outgoing.is_empty():
		return
	var pkt := LanProtocol.make_invite_cancel(local_id(), String(_outgoing["invite_id"]))
	for i in 3:
		_send_udp(String(_outgoing["ip"]), LanProtocol.DISCOVERY_PORT, pkt)
	_outgoing = {}
	_close_enet()
	status = Status.DISCOVERING if _udp != null else Status.IDLE


func _on_invite_packet(msg: Dictionary, ip: String) -> void:
	var iid := String(msg["invite_id"])
	if _handled_invites.has(iid):
		return
	if not _incoming.is_empty() and String(_incoming["invite_id"]) == iid:
		return
	if status in [Status.INVITING, Status.INVITED, Status.CONNECTING, Status.CONNECTED]:
		# ocupado: recusa automaticamente
		_send_udp(ip, LanProtocol.DISCOVERY_PORT, LanProtocol.make_invite_response(local_id(), iid, false))
		return
	_incoming = {
		"invite_id": iid, "from_id": String(msg["id"]), "name": String(msg["name"]), "ip": ip,
		"port": int(msg["port"]), "time_left": LanProtocol.INVITE_TIMEOUT,
	}
	status = Status.INVITED
	AudioManager.play_sfx(&"invite")
	invite_received.emit(_incoming.duplicate())


func respond_invite(accept: bool) -> void:
	if _incoming.is_empty():
		return
	var iid := String(_incoming["invite_id"])
	var ip := String(_incoming["ip"])
	_handled_invites[iid] = true
	var pkt := LanProtocol.make_invite_response(local_id(), iid, accept)
	for i in 3:
		_send_udp(ip, LanProtocol.DISCOVERY_PORT, pkt)
	if accept:
		_close_enet()
		_enet = ENetMultiplayerPeer.new()
		var err := _enet.create_client(ip, int(_incoming["port"]))
		if err != OK:
			_enet = null
			status = Status.DISCOVERING
			_incoming = {}
			session_failed.emit("Falha ao conectar ao host (%s)." % error_string(err))
			return
		multiplayer.multiplayer_peer = _enet
		_connect_multiplayer_signals()
		is_host = false
		remote_name = String(_incoming["name"])
		status = Status.CONNECTING
		_connect_timeout = 10.0
	else:
		status = Status.DISCOVERING if _udp != null else Status.IDLE
	_incoming = {}


func _on_invite_response(msg: Dictionary) -> void:
	if _outgoing.is_empty() or String(_outgoing["invite_id"]) != String(msg["invite_id"]):
		return
	if status != Status.INVITING:
		return
	if bool(msg["accepted"]):
		status = Status.CONNECTING
		_connect_timeout = 10.0
		_outgoing["accepted"] = true
	else:
		var label := String(_outgoing["label"])
		_outgoing = {}
		_close_enet()
		status = Status.DISCOVERING if _udp != null else Status.IDLE
		invite_answered.emit(false, "%s recusou o convite." % label)


func _update_invites(delta: float) -> void:
	if status == Status.INVITING and not _outgoing.is_empty():
		_outgoing["time_left"] = float(_outgoing["time_left"]) - delta
		_outgoing["resend"] = float(_outgoing["resend"]) - delta
		if float(_outgoing["resend"]) <= 0.0:
			_outgoing["resend"] = LanProtocol.INVITE_RESEND
			_send_udp(String(_outgoing["ip"]), LanProtocol.DISCOVERY_PORT,
					LanProtocol.make_invite(local_id(), local_name(), String(_outgoing["invite_id"]), LanProtocol.GAME_PORT))
		if float(_outgoing["time_left"]) <= 0.0:
			var label := String(_outgoing["label"])
			cancel_invite()
			invite_answered.emit(false, "%s não respondeu (convite expirou)." % label)
	if status == Status.INVITED and not _incoming.is_empty():
		_incoming["time_left"] = float(_incoming["time_left"]) - delta
		if float(_incoming["time_left"]) <= 0.0:
			var iid := String(_incoming["invite_id"])
			respond_invite(false)
			invite_closed.emit(iid, "O convite expirou.")
	if status == Status.CONNECTING:
		_connect_timeout -= delta
		if _connect_timeout <= 0.0:
			_outgoing = {}
			_close_enet()
			status = Status.DISCOVERING if _udp != null else Status.IDLE
			session_failed.emit("Tempo esgotado ao estabelecer a conexão.")


func incoming_invite_time_left() -> float:
	return float(_incoming.get("time_left", 0.0))


func outgoing_invite_time_left() -> float:
	return float(_outgoing.get("time_left", 0.0))


# ---------------------------------------------------------------------------------------------
# Sessão ENet
# ---------------------------------------------------------------------------------------------
func _connect_multiplayer_signals() -> void:
	if _signals_connected:
		return
	_signals_connected = true
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _on_peer_connected(peer_id: int) -> void:
	if is_host and status in [Status.INVITING, Status.CONNECTING]:
		_outgoing = {}
		_tune_peer(peer_id)
		_session_up()


func _on_connected_to_server() -> void:
	if not is_host and status == Status.CONNECTING:
		_tune_peer(1)
		_session_up()


func _tune_peer(peer_id: int) -> void:
	if _enet == null:
		return
	var pp := _enet.get_peer(peer_id)
	if pp != null:
		pp.set_timeout(32, 4000, 8000)


func _session_up() -> void:
	status = Status.CONNECTED
	lobby_state.clear()
	GameManager.setup_lan(is_host)
	send_msg("hello", {"name": local_name()})
	session_started.emit(is_host)


func _on_connection_failed() -> void:
	_close_enet()
	status = Status.DISCOVERING if _udp != null else Status.IDLE
	session_failed.emit("Não foi possível conectar ao adversário.")


func _on_peer_disconnected(_peer_id: int) -> void:
	if status == Status.CONNECTED:
		end_session("O adversário desconectou.", false)


func _on_server_disconnected() -> void:
	if status == Status.CONNECTED or status == Status.CONNECTING:
		end_session("A conexão com o host foi perdida.", false)


func end_session(reason: String, notify: bool = true) -> void:
	var was_connected := status == Status.CONNECTED
	if was_connected and notify:
		send_msg("leave", {"reason": reason})
		multiplayer.poll()
	_close_enet()
	_outgoing = {}
	lobby_state.clear()
	status = Status.DISCOVERING if _udp != null else Status.IDLE
	if was_connected:
		session_ended.emit(reason)


func _close_enet() -> void:
	if _enet != null:
		_enet.close()
		_enet = null
	multiplayer.multiplayer_peer = null


func _notification(what: int) -> void:
	if status != Status.CONNECTED:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		send_msg("peer_paused", {})
		multiplayer.poll()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		send_msg("peer_resumed", {})


# ---------------------------------------------------------------------------------------------
# Mensagens (RPC)
# ---------------------------------------------------------------------------------------------
func send_msg(kind: String, data: Dictionary = {}) -> void:
	if status != Status.CONNECTED:
		return
	_rpc_msg.rpc(kind, data)


func send_input(frame: int, dir: Vector2i, buttons: int) -> void:
	if status != Status.CONNECTED or is_host:
		return
	_rpc_input.rpc_id(1, frame, dir.x, dir.y, buttons)


func send_snapshot(snapshot: Array) -> void:
	if status != Status.CONNECTED or not is_host:
		return
	_rpc_snapshot.rpc(snapshot)


func send_event(kind: String, data: Array = []) -> void:
	if status != Status.CONNECTED or not is_host:
		return
	_rpc_event.rpc(kind, data)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_msg(kind: String, data: Dictionary) -> void:
	if kind == "hello":
		remote_name = LanProtocol.sanitize_name(String(data.get("name", remote_name)))
	lobby_state[kind] = data
	message_received.emit(kind, data)
	if kind == "leave":
		end_session("%s saiu da partida." % remote_name, false)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _rpc_input(frame: int, dx: int, dy: int, buttons: int) -> void:
	input_received.emit(frame, Vector2i(clampi(dx, -1, 1), clampi(dy, -1, 1)), buttons & 15)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_snapshot(snapshot: Array) -> void:
	snapshot_received.emit(snapshot)


@rpc("authority", "call_remote", "reliable", 3)
func _rpc_event(kind: String, data: Array) -> void:
	game_event_received.emit(kind, data)
