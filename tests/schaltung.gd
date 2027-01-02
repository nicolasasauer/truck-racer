extends SceneTree
## Getriebe (Automatik schont den Motor, von Hand geht mehr) und geplatzte Tankkammern beim Mitspieler.
## godot --headless --fixed-fps 60 -s tests/schaltung.gd      (Exitcode = Zahl der Fehler)
var bad := 0
var tr := Track.new()
func check(n: String, c: bool, info := "") -> void:
	if not c: bad += 1
	print("%s %s  %s" % ["OK    " if c else "FEHLER", n, info])
func _initialize() -> void:
	root.add_child(tr); tr.build(Catalog.MAPS[0]); tr.solids.clear()
	run.call_deferred()
func sim(manual: bool) -> TruckSim:
	var s := TruckSim.new(); s.track = tr; s.configure(Catalog.TRUCKS[0]); s.manual = manual
	s.place(tr.point_at(0.0), tr.dir_at(0.0).angle())
	return s
## Getriebe allein, Tempo steigt gleichmäßig: [Gang, Drehzahl, Kraft]
func ramp(s: TruckSim, v: float) -> Array:
	var f := 0.0
	while s.speed < v:
		s.speed += 0.02
		if s.manual and s.speed > TruckSim.TOPS[s.gear - 1] * 0.97: s.shift(1)
		f = s._gearbox(1 / 60.0, 1.0)
	return [s.gear, s.rpm, f]
func run() -> void:
	var a := ramp(sim(false), 12.0); var m := ramp(sim(true), 12.0)
	check("Automatik ist früher im höheren Gang", a[0] > m[0] and a[1] < 0.65, "Gang %d statt %d, Drehzahl %.2f statt %.2f" % [a[0], m[0], a[1], m[1]])
	check("Von Hand ist mehr Kraft drin", m[2] > a[2] * 1.15, "%.2f statt %.2f" % [m[2], a[2]])
	# Am Berg: Tempo fällt trotz Vollgas
	var s := sim(false); ramp(s, 12.0); var g0 := s.gear; var f := 0.0; var shifts := 0
	for i in 60:
		s.speed -= 0.01; f = s._gearbox(1 / 60.0, 1.0)
	check("Kickdown am Berg", s.gear < g0 and f == 1.0, "Gang %d -> %d" % [g0, s.gear])
	for i in 600:
		var g1 := s.gear
		f = s._gearbox(1 / 60.0, 1.0); shifts += int(s.gear != g1)
	check("Schaltet dort nicht hin und her", shifts <= 1, "%d×" % shifts)
	for i in 240: f = s._gearbox(1 / 60.0, 0.3)
	check("Danach wieder sparsam", f < 1.0 and s.rpm <= TruckSim.AUTO_UP)
	# Tankzug: Beim Mitspieler platzen dieselben Kammern
	var here := tank(false); var there := tank(true)
	here.sim.place(tr.point_at(0.0), 0.0)
	for z in [-9.0, 9.0, 9.0]:
		here.sim.hit_z = z; here.lose(1)
	var st := here.state()
	check("Ladung bleibt für ältere Versionen lesbar", int(st[7]) == here.load_left and st.size() == 9)
	play(there, st)
	check("Dieselben Kammern geplatzt", there._holes() == here._holes() and here._holes() != 0, "%s und %s" % [String.num_int64(here._holes(), 2), String.num_int64(there._holes(), 2)])
	there.refill(); there.load_left = 2; play(there, st)
	check("Auch nach einem Abriss", there._holes() == here._holes() and there.load_left == here.load_left)
	there.refill(); st[7] = 7.0; play(there, st)
	check("Alte Version: Zahl stimmt", there.load_left == 7 and String.num_int64(there._holes(), 2).count("1") == 3)
	quit(bad)
func tank(remote: bool) -> Truck:
	var t := Truck.new(); root.add_child(t); t.remote = remote
	t.set_track(tr); t.set_model(1, 0); t.refill()
	return t
func play(t: Truck, st: PackedFloat32Array) -> void:
	t.forget()
	for i in 3:
		st[0] = i * 0.05 + 1.0; t.push_state(st)
	t._play_remote(1 / 60.0)
