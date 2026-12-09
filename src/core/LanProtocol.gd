class_name LanProtocol
extends RefCounted
## Protocolo de descoberta/convite via UDP na rede local (JSON compacto).

const MAGIC := "EA_LAN_V1"
const DISCOVERY_PORT := 42777
const GAME_PORT := 42778
const ANNOUNCE_INTERVAL := 1.0
const PEER_TIMEOUT := 4.0
const INVITE_TIMEOUT := 20.0
const INVITE_RESEND := 0.5

const TYPE_ANNOUNCE := "ANNOUNCE"
const TYPE_INVITE := "MATCH_INVITE"
const TYPE_INVITE_RESPONSE := "INVITE_RESPONSE"
const TYPE_INVITE_CANCEL := "INVITE_CANCEL"

const STATUS_AVAILABLE := "AVAILABLE"
const STATUS_IN_MATCH := "IN_MATCH"
const MAX_NAME_LENGTH := 16


static func encode(msg: Dictionary) -> PackedByteArray:
	var m := msg.duplicate()
	m["magic"] = MAGIC
	return JSON.stringify(m).to_utf8_buffer()


static func make_announce(id: String, player_name: String, status: String, port: int = GAME_PORT) -> PackedByteArray:
	return encode({"type": TYPE_ANNOUNCE, "id": id, "name": player_name, "status": status, "port": port})


static func make_invite(from_id: String, from_name: String, invite_id: String, port: int = GAME_PORT) -> PackedByteArray:
	return encode({"type": TYPE_INVITE, "id": from_id, "name": from_name, "invite_id": invite_id, "port": port})


static func make_invite_response(from_id: String, invite_id: String, accepted: bool) -> PackedByteArray:
	return encode({"type": TYPE_INVITE_RESPONSE, "id": from_id, "invite_id": invite_id, "accepted": accepted})


static func make_invite_cancel(from_id: String, invite_id: String) -> PackedByteArray:
	return encode({"type": TYPE_INVITE_CANCEL, "id": from_id, "invite_id": invite_id})


## Retorna {} se o pacote for inválido (JSON quebrado, magic errado ou campos ausentes).
static func parse(bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty() or bytes.size() > 2048:
		return {}
	var text := bytes.get_string_from_utf8()
	# JSON.new().parse() não polui o log com erros quando chega lixo pela rede
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	if String(d.get("magic", "")) != MAGIC:
		return {}
	if not d.has("type"):
		d["type"] = TYPE_ANNOUNCE
	var t := String(d["type"])
	if not d.has("id") or String(d["id"]).is_empty():
		return {}
	match t:
		TYPE_ANNOUNCE:
			if not d.has("name") or not d.has("status"):
				return {}
			d["name"] = sanitize_name(String(d["name"]))
			d["port"] = int(d.get("port", GAME_PORT))
		TYPE_INVITE:
			if not d.has("invite_id"):
				return {}
			d["name"] = sanitize_name(String(d.get("name", "Jogador")))
			d["port"] = int(d.get("port", GAME_PORT))
		TYPE_INVITE_RESPONSE:
			if not d.has("invite_id") or not d.has("accepted"):
				return {}
			d["accepted"] = bool(d["accepted"])
		TYPE_INVITE_CANCEL:
			if not d.has("invite_id"):
				return {}
		_:
			return {}
	return d


static func sanitize_name(n: String) -> String:
	var s := n.strip_edges().replace("\n", " ").replace("\t", " ")
	if s.length() > MAX_NAME_LENGTH:
		s = s.substr(0, MAX_NAME_LENGTH)
	if s.is_empty():
		s = "Jogador"
	return s


## Endereços de broadcast: global + /24 de cada IPv4 privado local
## (IP.get_local_interfaces() não expõe a máscara; /24 cobre roteadores domésticos e hotspots Android).
static func broadcast_addresses(local_addresses: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray(["255.255.255.255"])
	for addr in local_addresses:
		if not is_private_ipv4(addr):
			continue
		var parts := addr.split(".")
		var b := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
		if not out.has(b):
			out.append(b)
	return out


static func is_private_ipv4(addr: String) -> bool:
	var parts := addr.split(".")
	if parts.size() != 4:
		return false
	for p in parts:
		if not p.is_valid_int():
			return false
	var a := int(parts[0])
	var b := int(parts[1])
	if a == 10:
		return true
	if a == 172 and b >= 16 and b <= 31:
		return true
	if a == 192 and b == 168:
		return true
	return false


static func is_valid_ipv4(addr: String) -> bool:
	var parts := addr.strip_edges().split(".")
	if parts.size() != 4:
		return false
	for p in parts:
		if not p.is_valid_int():
			return false
		var v := int(p)
		if v < 0 or v > 255:
			return false
	return true


static func local_ipv4_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for iface in IP.get_local_interfaces():
		var addrs: Array = iface.get("addresses", [])
		for a in addrs:
			var s := String(a)
			if is_private_ipv4(s) and not out.has(s):
				out.append(s)
	return out


static func generate_uuid() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var hex := "0123456789abcdef"
	var s := ""
	for i in 32:
		if i == 8 or i == 12 or i == 16 or i == 20:
			s += "-"
		s += hex[rng.randi_range(0, 15)]
	return s
