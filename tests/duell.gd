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
func run() -> void:
	RenderingServer.render_loop_enabled = false
	await physics_frame
	# Seitlich hineinlenken
	await start(5)
	put(1.0, 4.2, g.foe.sim.speed); await frames(2)
	check("Brenner ist fest", g.foe.solid)
	var side := 0.0; var gap := 9.0
	for i in 90:
		var f := Vector2.from_angle(g.foe.sim.a1); var q := Vector2(-f.y, f.x)
		g.me.sim.v1 -= q * 0.25; g.me.sim.v2 -= q * 0.25
		await physics_frame
		side = maxf(side, absf(g.foe_side)); gap = minf(gap, g.foe.sim.gap_to(g.me.sim))
	check("Rempler schiebt ihn zur Seite", side > 0.2, "%.2f m" % side)
	check("Nicht durch ihn hindurch", gap > -0.9, "%.2f m" % gap)
	put(-60.0, 0.0, 0.0); await frames(420)
	check("Findet auf seine Linie zurück", absf(g.foe_side) < 0.15 and g.foe_rate > 0.99, "%.2f m, Tempo %.2f" % [g.foe_side, g.foe_rate])
	# Quer vor ihm stehen
	var t0: float = g.t_race - g.foe_t; var slow := 1.0; var away := 0.0
	var pos := Vector2.ZERO
	put(26.0, 0.0, 0.0, PI / 2); g.hud.brake = true
	for i in 1200:
		g.me.sim.v1 = Vector2.ZERO; g.me.sim.v2 = Vector2.ZERO
		await physics_frame
		slow = minf(slow, g.foe_rate)
		if g.foe.sim.p1.distance_to(g.me.sim.p1) < 20.0: pos = g.foe.sim.p1
	away = g.foe.sim.p1.distance_to(g.me.sim.p1); g.hud.brake = false
	check("Im Weg stehen hält ihn auf", slow < 0.3 and g.t_race - g.foe_t - t0 > 1.0, "Tempo %.2f, %.1f s später" % [slow, g.t_race - g.foe_t - t0])
	check("Aber nicht für immer", away > 40.0, "%.0f m weiter" % away)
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
	quit(bad)
