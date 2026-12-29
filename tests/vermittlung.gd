extends SceneTree
## Zwei ENet-Verbindungen über den Vermittlungsserver (server/), der auf 127.0.0.1:47119 läuft.
## Zeigt, wie das Spiel ihn benutzt. Exitcode = Zahl der Fehler
const SERVER := "127.0.0.1"
const PORT := 47119
var bad := 0
func check(n: String, ok: bool) -> void:
	print("OK      " if ok else "FEHLER  ", n)
	if not ok: bad += 1
func tell(p: ENetMultiplayerPeer, t: String) -> void:
	p.host.socket_send(SERVER, PORT, ("HLR1 " + t).rpad(64).to_ascii_buffer())
func ask(u: PacketPeerUDP, t: String) -> PackedStringArray:
	u.put_packet(("HLR1 " + t).rpad(64).to_ascii_buffer())
	for i in 100:
		await create_timer(0.01).timeout
		if u.get_available_packet_count() > 0:
			return u.get_packet().get_string_from_ascii().split(" ")
	return []
func guest(code: String) -> ENetMultiplayerPeer:
	var p := ENetMultiplayerPeer.new()
	p.create_client(SERVER, PORT)
	tell(p, "GAST " + code)   # vor dem ersten poll(), also vor dem Verbindungspaket
	return p
func pump(ps: Array, sec: float, until: Callable) -> bool:
	var end := Time.get_ticks_msec() + int(sec * 1000)
	while Time.get_ticks_msec() < end:
		for p in ps: p.poll()
		if until.call(): return true
		await create_timer(0.005).timeout
	return false
func talk(a: ENetMultiplayerPeer, b: ENetMultiplayerPeer, n: int) -> int:
	var got := 0
	for i in n:
		a.set_target_peer(0); a.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
		a.put_packet(PackedByteArray([i, 1, 2, 3]))
		await pump([a, b], 1.0, func() -> bool: return b.get_available_packet_count() > 0)
		while b.get_available_packet_count() > 0:
			if b.get_packet()[0] == i: got += 1
	return got
func _initialize() -> void: run.call_deferred()
func run() -> void:
	var u := PacketPeerUDP.new(); u.connect_to_host(SERVER, PORT)
	var r := await ask(u, "NEU")
	check("Raum bekommen", r.size() == 4 and r[1] == "RAUM")
	if bad: quit(bad); return
	var code := r[2]
	var h := ENetMultiplayerPeer.new(); h.create_server(47130, 1)
	var seen := [0]
	h.peer_connected.connect(func(_id: int) -> void: seen[0] += 1)
	tell(h, "GASTGEBER %s %s" % [code, r[3]])
	await create_timer(0.05).timeout
	check("Raum ist offen", (await ask(u, "FRAGE " + code))[1] == "OFFEN")
	var g := guest(code)
	check("Gast verbunden", await pump([h, g], 5.0, func() -> bool: return seen[0] == 1 and g.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED))
	check("Pakete hin", await talk(h, g, 50) == 50)
	check("Pakete her", await talk(g, h, 50) == 50)
	check("Raum ist voll", (await ask(u, "FRAGE " + code))[1] == "VOLL")
	# Gast verschwindet ohne Abschied (Funkloch) und kommt mit neuer Adresse wieder
	var still := g
	await pump([h], 5.5, func() -> bool: return false)
	h.host.get_peers()[0].reset()
	var g2 := guest(code)
	check("Neu verbunden nach Abbruch", await pump([h, g2], 6.0, func() -> bool: return seen[0] == 2 and g2.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED))
	check("Pakete nach Abbruch", await talk(h, g2, 20) == 20)
	still = null
	quit(bad)
