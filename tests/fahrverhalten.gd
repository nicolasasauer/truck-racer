extends SceneTree
class Flat extends Track:
	func locate(_p): return Vector2(0,0)
func _initialize():
	var t=Flat.new(); root.add_child(t)
	var t0=Time.get_ticks_msec(); t.build(Catalog.MAPS[0]); print("Aufbau ms ",Time.get_ticks_msec()-t0)
	t.solids.clear(); t.grid_h.fill(0); TruckSim.new()
	for c in [["Vollgas gerade",0,1,0,12],["70 km/h Vollbremsung",70,0,1,5],["60 Kurve voll Gas",60,1,0,5,1.0],["60 Kurve bremsen",60,0,1,4,1.0],["60 Kurve halb Gas",60,.5,0,5,0.5],["60 Kurve rollen",60,0,0,5,1.0],["80 Slalom",80,.5,0,6,2.0],["30 enge Kurve",30,.4,0,8,1.0],["rueckwaerts gerade",0,0,1,8],["rueckwaerts Lenkung",0,0,1,10,0.3]]:
		var s=TruckSim.new(); s.track=t; s.place(Vector2(-60,221),0.0)
		s.v1=Vector2(c[1]/3.6,0); s.v2=s.v1
		var mf=0.0; var ms=0.0; var mv=0.0; var gap=0.0
		for i in int(c[4]*60):
			var st=c[5] if c.size()>5 else 0.0
			if st==2.0: st=signf(sin(i*0.06))
			pass
			s.step(1/60.0,c[2],c[3],st)
			mf=maxf(mf,absf(s.fold())); ms=maxf(ms,s.slip); mv=maxf(mv,absf(s.speed)); gap=maxf(gap,s.p2.distance_to(s.trailer_pos()))
		print(c[0],": Ende %.0f km/h max %.0f, Weg %.0f m, Drehung %.0f grad, max Knick %.0f, slip %.2f, Zapfenfehler %.3f" % [s.speed*3.6,mv*3.6,s.p1.distance_to(Vector2(-60,221)),rad_to_deg(s.a1),rad_to_deg(mf),ms,gap])
	var s=TruckSim.new(); s.track=t; s.place(Vector2.ZERO,0); var q=Time.get_ticks_usec()
	for i in 600: s.step(1/60.0,1,0,.2)
	print("us/Schritt ",(Time.get_ticks_usec()-q)/600.0)
	quit()
