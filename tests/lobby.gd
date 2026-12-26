extends SceneTree
## Bilder: Lobby verbunden, Rennen mit Strafe, Ergebnis
var g
func shot(n: String) -> void:
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/l_%s.png" % n)
func _initialize() -> void:
	g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred()
func run() -> void:
	await process_frame
	g.hud.keys = false
	g._host(); g._rival_profile(1, 2, 0, true); g.hud.show_lobby(true, true, false); g.orbit = g.me.sim.a1 + 0.8; g.state = 1
	g.hud.lobby_t.text = "Verbunden"; g.hud.qr_card.hide()
	await shot("lobby")
	g.state = 0; g._begin(); g.state = 3; g._reset_truck(); await shot("rennen")
	g.penalty = 8.0; g.resets = 2; g.t_race = 150.0; g._finish(); g.hud.show_session(true); await shot("ergebnis")
	quit()
