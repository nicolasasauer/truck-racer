extends SceneTree
## Demovideo: godot --write-movie video.avi --fixed-fps 30 -s tests/video.gd
var g
func _initialize() -> void:
	g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred()
func sec(t: float) -> void:
	for i in int(t * 30): await process_frame
func ride(st: int, paint: int, s: float, v: float, dur: float) -> void:
	g.paint_i = paint; g._args = {}
	g._begin(st); g.state = 3; g.hud.big_l.text = ""
	var d: Vector2 = g.track.dir_at(s)
	var sm = g.me.sim
	sm.place(g.track.point_at(s), d.angle()); sm.v1 = d * v; sm.v2 = d * v; sm.speed = v
	g.last_s = fposmod(s, g.track.length); g.progress = s; g.t_race = s / 17.5
	g._args = {"--bot": "", "--grip": "6.0", "--drift": ""}
	g._camera(1.0)
	for i in int(dur * 60):
		await physics_frame
		var b: Vector3 = g._bot()
		g.hud.steer = b.z; g.hud.drift = sm.drift; g.hud.gas = b.x > 0.2; g.hud.brake = b.y > 0.1
	g._args = {}
func run() -> void:
	g.hud.keys = false
	g.stars = [3, 2, 1, 2, 3, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	g._menu(); g.orbit = 0.5; await sec(1.6)
	g._campaign(); await sec(1.8)
	g._brief(6); await sec(2.0)
	await ride(6, 2, 330.0, 21.0, 8.0)
	await ride(12, 0, 560.0, 18.0, 8.0)
	await ride(10, 1, 300.0, 19.0, 8.0)
	await ride(5, 3, 0.0, 12.0, 5.0)
	await ride(8, 4, 380.0, 18.0, 6.0)
	quit()
