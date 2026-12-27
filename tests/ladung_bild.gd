extends SceneTree
## Bilder zur verlorenen Ladung: -s tests/ladung_bild.gd -- praefix
func shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + n + ".png")
	RenderingServer.render_loop_enabled = false
func drift(g, gone: int, n: String) -> void:
	g._begin(); g.state = 3; g.hud.big_l.text = ""; g.t_race = 41.3
	var s = g.me.sim; var at := 352.0; var d: Vector2 = g.track.dir_at(at)
	s.place(g.track.point_at(at), d.angle()); g.last_s = at; g.progress = at
	s.v1 = d * 21.0; s.v2 = s.v1; s.speed = 21.0; g._camera(1.0)
	g._args = {"--bot": "", "--grip": "7", "--drift": ""}
	g.me.lose(gone); var most := 0.0; var k := 0
	for i in 200:
		await physics_frame
		most = maxf(most, absf(s.swing))
		if absf(s.swing) > 7.0: k += 1
		if k == 30: break
	g.cargo.clear()
	await shot(n); g._args = {}
	print(n, " größter Ausschlag %.1f m/s" % most)
	if gone > 0:
		g.progress = g.track.length + 1.0; g.t_race = 143.2
		for i in 5: await physics_frame
		await shot("_ergebnis")
func _initialize() -> void:
	var g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred(g)
func run(g) -> void:
	RenderingServer.render_loop_enabled = false
	await process_frame
	g.hud.keys = false; g.truck_i = 0; g.paint_i = 0; g._show_choice()
	await drift(g, 0, "_voll"); await drift(g, 9, "_wenig")
	quit()
