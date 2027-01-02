extends SceneTree
## Duell: Brenner ist fest, lässt sich anrempeln und aufhalten, aber nicht für immer.
## Dazu Kampagnenseite und Pfützen. godot --headless --fixed-fps 60 -s tests/duell.gd   (Exitcode = Zahl der Fehler)
var g
var bad := 0
func check(n: String, c: bool, info := "") -> void:
	if not c: bad += 1
	print("%s %s  %s" % ["OK    " if c else "FEHLER", n, info])
func _initialize() -> void:
	g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred()
func frames(n: int) -> void:
	for i in n: await physics_frame
func start(i: int) -> void:
	g._args = {}; g.stage = -1; g._begin(i)
	while g.state != 3: await physics_frame
	await frames(300)   # Brenner ist unterwegs
## Stellt mich ahead Meter vor (oder hinter) Brenner und side Meter neben seine Spur
func put(ahead: float, side: float, v: float, turn := 0.0) -> void:
	var b: TruckSim = g.foe.sim; var f := Vector2.from_angle(b.a1); var sm: TruckSim = g.me.sim
	sm.place(b.p1 + f * ahead + Vector2(-f.y, f.x) * side, b.a1 + turn)
	sm.v1 = Vector2.from_angle(sm.a1) * v; sm.v2 = sm.v1; sm.speed = v
	g._clear = false
## Lage quer zur Fahrbahn, rechts positiv
func quer(p: Vector2) -> float:
	var l: Vector2 = g.track.locate(p); var d: Vector2 = g.track.dir_at(l.x)
	return (p - g.track.point_at(l.x)).dot(Vector2(-d.y, d.x))
func run() -> void:
	RenderingServer.render_loop_enabled = false
	await physics_frame
	DirAccess.remove_absolute(g.RUN_FILE); g._load_run()
	# Seitlich hineinlenken, nur mit Gas und Lenkrad: Er muss spürbar weichen
	await start(5)
	put(1.0, 3.2, g.foe.sim.speed); await frames(2)
	check("Brenner ist fest und fährt selbst", g.foe.solid and g.foe_free)
	var gap := 9.0
	g.hud.gas = true; g.hud.steer = -0.5
	for i in 120:
		await physics_frame
		gap = minf(gap, g.foe.sim.gap_to(g.me.sim))
	g.hud.steer = 0.0
	check("Lässt sich abdrängen", g.foe_off.length() > 1.5, "%.2f m in 2 s" % g.foe_off.length())
	check("Dabei nicht durchscheinend", g.foe._mat.albedo_color.a == 1.0)
	check("Nicht durch ihn hindurch", gap > -0.9, "%.2f m" % gap)
	g.hud.gas = false; put(-80.0, 0.0, 0.0); await frames(600)
	check("Findet auf seine Linie zurück", not g.foe_free and g.foe_off.length() < 0.15 and g.foe.sim.speed > 8.0, "%.2f m" % g.foe_off.length())
	# Ausrollen neben ihm: Er darf mich nicht mitschieben
	put(1.0, 2.9, 10.0); var from: float = quer(g.me.sim.p1); await frames(180)
	check("Schiebt mich nicht weg", absf(quer(g.me.sim.p1) - from) < 2.0, "%.2f m" % absf(quer(g.me.sim.p1) - from))
	# Langsam auf seiner Linie: Er fährt außen vorbei
	put(60.0, 0.0, 8.0); var hit := 0.0
	for i in 660:
		var b: Vector3 = g._bot(); g.hud.steer = b.z; g.hud.gas = g.me.sim.speed < 8.0
		await physics_frame
		hit = maxf(hit, g.foe.sim.hit)
	g.hud.steer = 0.0; g.hud.gas = false
	var rel: Vector2 = g.foe.sim.p1 - g.me.sim.p1
	check("Überholt, ohne zu rammen", rel.dot(Vector2.from_angle(g.me.sim.a1)) > 5.0 and hit < 2.0, "%.0f m voraus, Stoß %.1f" % [rel.dot(Vector2.from_angle(g.me.sim.a1)), hit])
	# Quer vor ihm stehen
	await start(5)
	var t0: float = g.t_race - g.foe_t; var slow := 99.0
	put(26.0, 0.0, 0.0, PI / 2)
	for i in 1200:
		g.me.sim.v1 = Vector2.ZERO; g.me.sim.v2 = Vector2.ZERO
		await physics_frame
		slow = minf(slow, g.foe.sim.speed)
	var away: float = g.foe.sim.p1.distance_to(g.me.sim.p1)
	check("Im Weg stehen hält ihn auf", slow < 6.0 and g.t_race - g.foe_t - t0 > 1.0, "%.1f m/s, %.1f s später" % [slow, g.t_race - g.foe_t - t0])
	check("Aber nicht für immer", away > 40.0, "%.0f m weiter" % away)
	# Rammen kostet beide Ladung, sie fällt hinten herunter. Anlehnen kostet nichts.
	await start(5); await frames(300)
	for stark in [false, true]:
		g.me.refill(); g.foe.refill(); g.cargo.clear()
		put(1.0, 3.4, g.foe.sim.speed)
		var q := Vector2.from_angle(g.me.sim.a1); q = Vector2(-q.y, q.x) * (6.0 if stark else 1.0)
		g.me.sim.v1 -= q; g.me.sim.v2 -= q
		await frames(60)
		var weg := [g.me.load_max - g.me.load_left, g.foe.load_max - g.foe.load_left]
		if stark: check("Rammen kostet beide Ladung", weg[0] > 0 and weg[1] > 0 and weg[0] <= 4 and g.cargo.items.size() > 0, "%s Teile" % str(weg))
		else: check("Anlehnen kostet nichts", weg == [0, 0], str(weg))
	# 2 Sterne gibt es für „vor Brenner“, auch wenn er später kommt
	var t: Array = Campaign.targets["5"]
	check("2 Sterne vor Brenner", Campaign.stars(5, t[1] + 3.0, 100, 0) == 1 and Campaign.stars(5, t[1] + 3.0, 100, 0, 4.0) == 2)
	check("3 Sterne nur über die Zeit", Campaign.stars(5, t[0] + 1.0, 100, 0, 99.0) == 2)
	# Kampagnenseite bleibt
	g.stars.fill(3); g._campaign(); g.hud.show_campaign(4, g.stars); g._brief(14); g._campaign()
	check("Nach Zurück dieselbe Kampagnenseite", g.hud.chap == 4)
	check("Finale ist eisig", "eisig und rutschig" in g.hud.brief_l.text)
	g._brief(7); check("Landregen ist nass", "nass und rutschig" in g.hud.brief_l.text)
	g._begin(7); check("Landregen hat Pfützen", g.track.puddles.size() > 30 and g.track.in_puddle(g.track.puddles[3].origin), "%d" % g.track.puddles.size())
	g._begin(1); check("Ohne Regen keine", not g.track.in_puddle(g.track.puddles[3].origin) if g.track.puddles.size() else true)
	# Du gegen dich: Die beste Fahrt aus „Alter Rekord“ ist der Gegner
	const A := Campaign.REKORD; const B := Campaign.SELBST
	check("Zwei neue Etappen im letzten Kapitel", Campaign.of(4) == [12, 13, 14, A, B] and Campaign.count() == 18)
	g.stars.fill(3); g.hud.show_campaign(4, g.stars); await frames(3)
	check("Erst nach der ersten offen", g.hud.stage_btns[4].disabled and "erst Etappe 4" in g.hud.stage_btns[4].text, g.hud.stage_btns[4].text)
	RenderingServer.render_loop_enabled = true; await process_frame; await process_frame
	check("Fünf Etappen passen ins Bild", root.get_visible_rect().encloses(g.hud.panels["campaign"].get_global_rect()), str(g.hud.panels["campaign"].get_global_rect()))
	RenderingServer.render_loop_enabled = false
	var lim: Array = Campaign.targets[str(A)]
	await ride(A, lim[1] + 20.0)
	check("Verbummelt zählt nicht", Campaign.record > 0.0 and not Campaign.record_ok())
	await ride(A, lim[1] - 5.0)
	var best: float = Campaign.record; var n: int = g.best_run.size()
	check("Gute Fahrt öffnet die zweite", Campaign.record_ok() and absf(best - lim[1] + 5.0) < 0.1, "%.2f s" % best)
	await ride(A, lim[1] - 2.0)
	check("Langsamere Fahrt ersetzt sie nicht", Campaign.record == best and g.best_run.size() == n)
	g._load_run(); check("Übersteht einen Neustart", absf(Campaign.record - best) < 0.01 and g.best_run.size() == n)
	g.hud.show_campaign(4, g.stars); check("Jetzt offen", not g.hud.stage_btns[4].disabled)
	g._brief(B); check("Auftrag nennt die eigene Zeit", Hud.fmt(best) in g.hud.brief_goal.text, g.hud.brief_goal.text.replace("\n", " | "))
	g._args = {"--bot": ""}; g._begin(B)
	while g.state != 3: await physics_frame
	await frames(240)
	check("Fährt als Geist dieselbe Strecke mit", g.foe != null and g.foe.ghost and not g.foe.solid and g.foe.sim.p1.distance_to(g.me.sim.p1) < 1.5, "%.2f m auseinander" % g.foe.sim.p1.distance_to(g.me.sim.p1))
	check("Sterne gegen sich selbst", Campaign.stars(B, best, 100, 0) == 1 and Campaign.stars(B, best - 0.5, 100, 0) == 2 and Campaign.stars(B, best - 3.01, 100, 0) == 3)
	g.stars[B] = 0; g._args = {}; g.progress = g.track.length + 1.0; g.t_race = best - 3.5; await frames(3)
	check("Ergebnis: 3 Sterne und Abstand", g.stars[B] == 3 and "3,5 s schneller als damals" in g.hud.res_l.text, g.hud.res_l.text.replace("\n", " | "))
	quit(bad)
## Fährt ein Stück und kommt dann mit der gewünschten Zeit ins Ziel
func ride(i: int, time: float) -> void:
	g._args = {"--bot": ""}; g._begin(i)
	while g.state != 3: await physics_frame
	await frames(400)
	g._args = {}; g.progress = g.track.length + 1.0; g.t_race = time
	await frames(2)
