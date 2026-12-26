extends SceneTree
var g
func shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + "/" + n + ".png")
	RenderingServer.render_loop_enabled = false
func _initialize() -> void:
	g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred()
func run() -> void:
	RenderingServer.render_loop_enabled = false
	await physics_frame
	g.hud.keys = false
	await shot("00menu")
	g.stars = [3, 2, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	g._campaign(); await shot("01kampagne")
	g._brief(5); await shot("02brief")
	for st in [[2, 9], [5, 6], [7, 24], [8, 12]]:
		g._args = {"--bot": "", "--grip": "5.5", "--drift": ""}
		g._begin(st[0])
		if st[1] > 0:
			while g.t_race < st[1]: await physics_frame
		else:
			while absf(g.me.sim.swing) < 8.5 or g.cargo.items.size() < 2: await physics_frame
		await shot("1_%02d" % st[0])
	g.manual = true; g.hud.show_gearbox(true)
	g._begin(9); g.progress = 5000.0
	while g.state != 4: await physics_frame
	await shot("9ergebnis")
	quit()
