extends SceneTree
## Bilder eines Unfalls mit dem Tankzug: -s tests/unfall_bild.gd -- praefix
func shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + n + ".png")
	RenderingServer.render_loop_enabled = false
func _initialize() -> void:
	var g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred(g)
func run(g) -> void:
	RenderingServer.render_loop_enabled = false
	await process_frame
	g.hud.keys = false
	g.truck_i = 1; g.paint_i = 1; g._show_choice(); g._line_up(0.0, -22.0); g.orbit = g.me.sim.a1 + 1.9
	await shot("_heil")
	g._begin(); g.state = 3; g.hud.big_l.text = ""
	var s = g.me.sim
	# Drift ohne jede Berührung
	var at := 352.0
	var d: Vector2 = g.track.dir_at(at)
	s.place(g.track.point_at(at), d.angle()); g.last_s = at; g.progress = at
	s.v1 = d * 21.0; s.v2 = s.v1; s.speed = 21.0; g._camera(1.0)
	g._args = {"--bot": "", "--grip": "7", "--drift": ""}
	var most := 0.0
	for i in 300:
		await physics_frame
		if absf(s.swing) > 8.0 and i > 20: most += 1
		if most > 25: break
	await shot("_drift")
	g._args = {}
	# seitlich gegen den nächsten Baum am Straßenrand
	g._begin(); g.state = 3; g.hud.big_l.text = ""
	var tree := Vector3.ZERO; var near := 99.0
	for l in g.track.solids.values():
		for q: Vector3 in l:
			var loc: Vector2 = g.track.locate(Vector2(q.x, q.y))
			if q.z > 0.4 and q.z < 0.7 and loc.x > 300.0 and loc.x < 2300.0 and loc.y < near: near = loc.y; tree = q
	var c := Vector2(tree.x, tree.y)
	at = g.track.locate(c).x; d = g.track.dir_at(at)
	var away: Vector2 = (g.track.point_at(at) - c).normalized()
	s.place(c + away * 2.6 + d * 5.2, d.angle()); g.last_s = at; g.progress = at
	s.v1 = d * 7.0 - away * 13.0; s.v2 = s.v1; s.speed = 7.0
	g._camera(1.0)
	for i in 14: await physics_frame
	await shot("_knall")
	for i in 110: await physics_frame
	await shot("_danach")
	quit()
