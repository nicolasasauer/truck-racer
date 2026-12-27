extends SceneTree
## Zwei LKWs stoßen in 300 zufälligen Lagen zusammen, jeder rechnet nur sich selbst.
class Flat extends Track:
	func locate(_p): return Vector2(0, 0)
	func height(_p): return 0.0
func _initialize() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 3
	var fl := Flat.new(); var deep := 0; var fast := 0; var nan := 0; var contact := 0; var stuck := 0; var gain := 0.0
	for q in 300:
		var s: Array = []
		for i in 2:
			var t := TruckSim.new(); t.track = fl; t.configure(Catalog.TRUCKS[rng.randi() % 4]); t.set_cargo(rng.randf()); s.append(t)
		var a0 := rng.randf() * TAU
		s[0].place(Vector2.ZERO, 0.0); s[1].place(Vector2.from_angle(a0) * 17.0, a0 + PI + rng.randf_range(-0.5, 0.5))
		if q % 3 == 0: s[1].place(Vector2(-3.0, 3.2), rng.randf_range(-0.12, 0.0))   # Seite an Seite
		for t: TruckSim in s:
			var v := rng.randf_range(5, 22); t.v1 = Vector2.from_angle(t.a1) * v; t.v2 = t.v1; t.speed = v
		var e0: float = s[0].v1.length_squared() + s[1].v1.length_squared()
		var c := false; var d := 0
		for i in 240:
			for t: TruckSim in s: t.step(1 / 60.0, 0.6, 0, 0)
			if s[0].gap_to(s[1]) < 0.0: c = true
			if s[0].gap_to(s[1]) < -1.0: d += 1
			s[0].collide_truck(s[1]); s[1].collide_truck(s[0])
			gain = maxf(gain, maxf(s[0].v1.length(), s[1].v1.length()))
			if not s[0].p1.is_finite() or not s[1].p2.is_finite(): nan += 1
		contact += int(c); deep += int(d > 6)
		if s[0].gap_to(s[1]) < -0.8: stuck += 1
	print("300 Fälle, %d mit Kontakt, %d länger als 0,1 s tief überlappt, %d am Ende verkeilt, %d ungültig, höchstes Tempo %.0f km/h" % [contact, deep, stuck, nan, gain * 3.6])
	quit()
