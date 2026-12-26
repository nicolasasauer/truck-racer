class_name QR
extends RefCounted
## Kleiner QR-Code (Version 1-M, 21x21, feste Maske) zum Verbinden zweier Geräte.
## Erzeugt den Code und liest ihn aus einem Kamerabild in Graustufen.

const N := 21
const CHARS := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:"
static var _exp := PackedInt32Array()
static var _log := PackedInt32Array()

static func _gf() -> void:
	if _exp.size() > 0:
		return
	_exp.resize(512)
	_log.resize(256)
	var x := 1
	for i in 255:
		_exp[i] = x
		_log[x] = i
		x <<= 1
		if x & 256:
			x ^= 285
	for i in range(255, 512):
		_exp[i] = _exp[i - 255]

static func _ecc(data: PackedInt32Array) -> PackedInt32Array:
	_gf()
	var g := PackedInt32Array([1])
	for i in 10:
		var n := PackedInt32Array()
		n.resize(g.size() + 1)
		for j in g.size():
			n[j] ^= g[j]
			n[j + 1] ^= _exp[_log[g[j]] + i]
		g = n
	var r := data.duplicate()
	r.resize(data.size() + 10)
	for i in data.size():
		var c := r[i]
		if c != 0:
			for j in g.size():
				if g[j] != 0:
					r[i + j] ^= _exp[_log[g[j]] + _log[c]]
	return r.slice(data.size())

static func _mul(a: int, b: int) -> int:
	return 0 if a == 0 or b == 0 else _exp[_log[a] + _log[b]]

## Reed-Solomon: bis zu 4 falsche Bytes reparieren (Berlekamp-Massey, Chien, Forney)
static func _repair(cw: PackedInt32Array) -> bool:
	_gf()
	var n := cw.size()
	var syn := PackedInt32Array()
	var clean := true
	for i in 10:
		var v := 0
		for c in cw:
			v = _mul(v, _exp[i]) ^ c
		syn.append(v)
		clean = clean and v == 0
	if clean:
		return true
	var loc := PackedInt32Array([1])   # aufsteigend nach Potenzen
	var old := PackedInt32Array([1])
	var l := 0
	var m := 1
	var bb := 1
	for k in 10:
		var d := syn[k]
		for i in range(1, mini(l, loc.size() - 1) + 1):
			d ^= _mul(loc[i], syn[k - i])
		if d == 0:
			m += 1
			continue
		var t := loc.duplicate()
		var f := _exp[(_log[d] - _log[bb] + 255) % 255]
		if loc.size() < old.size() + m:
			loc.resize(old.size() + m)
		for i in old.size():
			loc[i + m] ^= _mul(f, old[i])
		if 2 * l <= k:
			l = k + 1 - l
			old = t
			bb = d
			m = 1
		else:
			m += 1
	if l > 4:
		return false
	var omega := PackedInt32Array()
	for i in l:
		var v := 0
		for j in i + 1:
			if j < loc.size():
				v ^= _mul(loc[j], syn[i - j])
		omega.append(v)
	var hits := 0
	for q in n:
		var xi := _exp[(255 - q) % 255]   # Kehrwert der Fehlerstelle
		var v := 0
		var der := 0
		var pw := 1
		for i in loc.size():
			v ^= _mul(loc[i], pw)
			if i % 2 == 1:
				der ^= _mul(loc[i], _exp[(_log[pw] - _log[xi] + 255) % 255])
			pw = _mul(pw, xi)
		if v != 0:
			continue
		if der == 0:
			return false
		var o := 0
		pw = 1
		for i in omega.size():
			o ^= _mul(omega[i], pw)
			pw = _mul(pw, xi)
		hits += 1
		if o != 0:
			cw[n - 1 - q] ^= _mul(_exp[q], _exp[(_log[o] - _log[der] + 255) % 255])
	return hits == l

static func _reserved(x: int, y: int) -> bool:
	return (x < 9 and y < 9) or (x > 12 and y < 9) or (x < 9 and y > 12) or x == 6 or y == 6

## Reihenfolge der Datenmodule im Zickzack von rechts unten
static func _path() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var x := 20
	var up := true
	while x > 0:
		if x == 6:
			x -= 1
		for k in N:
			var y := N - 1 - k if up else k
			for dx in 2:
				if not _reserved(x - dx, y):
					out.append(Vector2i(x - dx, y))
		up = not up
		x -= 2
	return out

## Text aus CHARS, höchstens 20 Zeichen -> 441 Module (1 = dunkel)
static func encode(text: String) -> PackedByteArray:
	var bits := PackedInt32Array()
	var put := func(v: int, n: int) -> void:
		for i in range(n - 1, -1, -1):
			bits.append((v >> i) & 1)
	put.call(2, 4)
	put.call(text.length(), 9)
	for i in range(0, text.length(), 2):
		if i + 1 < text.length():
			put.call(CHARS.find(text[i]) * 45 + CHARS.find(text[i + 1]), 11)
		else:
			put.call(CHARS.find(text[i]), 6)
	put.call(0, mini(4, 128 - bits.size()))
	while bits.size() % 8:
		bits.append(0)
	var data := PackedInt32Array()
	for i in range(0, bits.size(), 8):
		var b := 0
		for k in 8:
			b = b * 2 + bits[i + k]
		data.append(b)
	var pad := 236
	while data.size() < 16:
		data.append(pad)
		pad = 17 if pad == 236 else 236
	data.append_array(_ecc(data))
	var m := PackedByteArray()
	m.resize(N * N)
	for f: Vector2i in [Vector2i(0, 0), Vector2i(14, 0), Vector2i(0, 14)]:
		for y in 7:
			for x in 7:
				var r := maxi(absi(x - 3), absi(y - 3))
				m[(f.y + y) * N + f.x + x] = 1 if r != 2 else 0
	for i in range(8, 13):
		m[6 * N + i] = 1 - i % 2
		m[i * N + 6] = 1 - i % 2
	m[13 * N + 8] = 1
	# Formatinfo: Stufe M, Maske 0
	var fmt := 0b101010000010010
	for i in 15:
		var b := (fmt >> (14 - i)) & 1
		var a: Vector2i = [Vector2i(0, 8), Vector2i(1, 8), Vector2i(2, 8), Vector2i(3, 8), Vector2i(4, 8), Vector2i(5, 8), Vector2i(7, 8), Vector2i(8, 8), Vector2i(8, 7), Vector2i(8, 5), Vector2i(8, 4), Vector2i(8, 3), Vector2i(8, 2), Vector2i(8, 1), Vector2i(8, 0)][i]
		m[a.y * N + a.x] = b
		if i < 7:
			m[(20 - i) * N + 8] = b
		else:
			m[8 * N + 13 + i - 7] = b
	var p := _path()
	for i in p.size():
		var b := (data[i / 8] >> (7 - i % 8)) & 1
		m[p[i].y * N + p[i].x] = b ^ (1 if (p[i].x + p[i].y) % 2 == 0 else 0)
	return m

static func _text(m: PackedByteArray) -> String:
	var p := _path()
	var cw := PackedInt32Array()
	cw.resize(26)
	for i in p.size():
		var b := m[p[i].y * N + p[i].x] ^ (1 if (p[i].x + p[i].y) % 2 == 0 else 0)
		cw[i / 8] |= b << (7 - i % 8)
	if not _repair(cw):
		return ""
	var data := cw.slice(0, 16)
	var pos := [0]
	var take := func(n: int) -> int:
		var v := 0
		for i in n:
			var k: int = pos[0]
			v = v * 2 + ((data[k >> 3] >> (7 - (k & 7))) & 1)
			pos[0] = k + 1
		return v
	if take.call(4) != 2:
		return ""
	var n: int = take.call(9)
	if n > 20:
		return ""
	var s := ""
	while s.length() < n:
		if n - s.length() >= 2:
			var v: int = take.call(11)
			if v >= 2025:
				return ""
			s += CHARS[v / 45] + CHARS[v % 45]
		else:
			s += CHARS[mini(take.call(6), 44)]
	return s

## Graustufenbild (1 Byte je Pixel) nach dem Code absuchen; "" = nichts gefunden
static func decode(px: PackedByteArray, w: int, h: int) -> String:
	# Örtliche Schwelle aus Blockmittelwerten, hilft bei Spiegelungen
	var bs := 16
	var bw := w / bs
	var bh := h / bs
	var mean := PackedFloat32Array()
	mean.resize(bw * bh)
	for by in bh:
		for bx in bw:
			var lo := 255
			var hi := 0
			for y in range(by * bs, by * bs + bs, 3):
				for x in range(bx * bs, bx * bs + bs, 3):
					var v := px[y * w + x]
					lo = mini(lo, v)
					hi = maxi(hi, v)
			mean[by * bw + bx] = (lo + hi) * 0.5 if hi - lo > 40 else -1.0
	var thr := PackedByteArray()
	thr.resize(bw * bh)
	var all := 0.0
	var cnt := 0
	for v in mean:
		if v >= 0.0:
			all += v
			cnt += 1
	if cnt == 0:
		return ""
	all /= cnt
	for by in bh:
		for bx in bw:
			var s := 0.0
			var c := 0
			for y in range(maxi(by - 2, 0), mini(by + 3, bh)):
				for x in range(maxi(bx - 2, 0), mini(bx + 3, bw)):
					if mean[y * bw + x] >= 0.0:
						s += mean[y * bw + x]
						c += 1
			thr[by * bw + bx] = int(s / c if c > 0 else all)
	var dark := PackedByteArray()
	dark.resize(w * h)
	for y in h:
		var ty := mini(y / bs, bh - 1) * bw
		for x in w:
			if px[y * w + x] < thr[ty + mini(x / bs, bw - 1)]:
				dark[y * w + x] = 1
	# Suchmuster 1:1:3:1:1
	var found: Array = []   # [x, y, Modulgröße, Treffer]
	for y in range(0, h, 2):
		var runs := PackedInt32Array([0, 0, 0, 0, 0])
		var col := 0
		var len := 0
		for x in w + 1:
			var d := dark[y * w + x] if x < w else 2
			if d == col:
				len += 1
				continue
			runs = PackedInt32Array([runs[1], runs[2], runs[3], runs[4], len])
			if col == 1 and _ratio(runs):
				var cx := x - runs[4] - runs[3] - runs[2] * 0.5
				var v := _cross(dark, w, h, int(cx), y)
				if v.y > 0.0:
					var unit := (runs[0] + runs[1] + runs[2] + runs[3] + runs[4]) / 7.0
					var hit := false
					for f in found:
						if absf(f[0] - cx) < unit * 2.0 and absf(f[1] - v.x) < unit * 2.0:
							f[0] = (f[0] * f[3] + cx) / (f[3] + 1)
							f[1] = (f[1] * f[3] + v.x) / (f[3] + 1)
							f[2] = (f[2] * f[3] + unit) / (f[3] + 1)
							f[3] += 1
							hit = true
							break
					if not hit:
						found.append([cx, v.x, unit, 1])
			col = d
			len = 1
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[3] > b[3])
	found = found.slice(0, 6)
	for i in found.size():
		for j in range(i + 1, found.size()):
			for k in range(j + 1, found.size()):
				var s := _try(dark, w, h, [found[i], found[j], found[k]])
				if s != "":
					return s
	return ""

static func _ratio(r: PackedInt32Array) -> bool:
	var t := r[0] + r[1] + r[2] + r[3] + r[4]
	if t < 14 or r[0] == 0:
		return false
	var u := t / 7.0
	var e := u * 0.6
	return absf(r[0] - u) < e and absf(r[1] - u) < e and absf(r[2] - 3 * u) < 3 * e and absf(r[3] - u) < e and absf(r[4] - u) < e

## Senkrechte Gegenprobe: Vector2(Mitte y, 1) oder (0, 0)
static func _cross(dark: PackedByteArray, w: int, h: int, x: int, y: int) -> Vector2:
	if x < 0 or x >= w or dark[y * w + x] == 0:
		return Vector2.ZERO
	var r := PackedInt32Array([0, 0, 0, 0, 0])
	var u := y
	for k: int in [2, 1, 0]:
		var c := 1 if k != 1 else 0
		while u >= 0 and dark[u * w + x] == c:
			r[k] += 1
			u -= 1
	var d := y + 1
	for k: int in [2, 3, 4]:
		var c := 1 if k != 3 else 0
		while d < h and dark[d * w + x] == c:
			r[k] += 1
			d += 1
	return Vector2(d - r[4] - r[3] - r[2] * 0.5, 1) if _ratio(r) else Vector2.ZERO

static func _try(dark: PackedByteArray, w: int, h: int, f: Array) -> String:
	var p: Array[Vector2] = []
	for q in f:
		p.append(Vector2(q[0], q[1]))
	# Ecke links oben liegt der längsten Seite gegenüber
	var d := [p[1].distance_to(p[2]), p[0].distance_to(p[2]), p[0].distance_to(p[1])]
	var t := d.find(d.max())
	var tl := p[t]
	var a := p[(t + 1) % 3]
	var b := p[(t + 2) % 3]
	if (a - tl).cross(b - tl) < 0.0:
		var c := a
		a = b
		b = c
	var la := (a - tl).length()
	var lb := (b - tl).length()
	if la < 20.0 or la / lb > 1.9 or lb / la > 1.9:
		return ""
	var ux := (a - tl) / 14.0
	var uy := (b - tl) / 14.0
	# Vierte Ecke bei schräger Sicht in kleinen Schritten durchprobieren
	for ring in 4:
		for ox in range(-ring, ring + 1):
			for oy in range(-ring, ring + 1):
				if maxi(absi(ox), absi(oy)) != ring:
					continue
				var br := a + b - tl + ux * ox * 0.9 + uy * oy * 0.9
				var m := _sample(dark, w, h, tl, a, b, br)
				if m.is_empty():
					continue
				var s := _text(m)
				if _valid(s):
					return s
	return ""

static func _sample(dark: PackedByteArray, w: int, h: int, tl: Vector2, tr: Vector2, bl: Vector2, br: Vector2) -> PackedByteArray:
	# Perspektive Einheitsquadrat -> Viereck
	var s := tl - tr + br - bl
	var d1 := tr - br
	var d2 := bl - br
	var det := d1.cross(d2)
	if absf(det) < 1.0:
		return PackedByteArray()
	var g := s.cross(d2) / det
	var i := d1.cross(s) / det
	var ex := tr - tl + tr * g
	var ey := bl - tl + bl * i
	var m := PackedByteArray()
	m.resize(N * N)
	for y in N:
		for x in N:
			var n := 0
			for o: Vector2 in [Vector2(0, 0), Vector2(0.2, 0), Vector2(-0.2, 0), Vector2(0, 0.2), Vector2(0, -0.2)]:
				var u := (x - 3 + o.x) / 14.0
				var v := (y - 3 + o.y) / 14.0
				var q := (ex * u + ey * v + tl) / (g * u + i * v + 1.0)
				var qx := int(q.x)
				var qy := int(q.y)
				if qx < 0 or qy < 0 or qx >= w or qy >= h:
					return PackedByteArray()
				n += dark[qy * w + qx]
			m[y * N + x] = 1 if n >= 3 else 0
	return m

# --- Inhalt: "B" + Kennung (3 Hex) + bis zu zwei IPv4-Adressen als Hex --------

static func pack(id: int, ips: PackedStringArray) -> String:
	var s := "B%03X" % id
	for ip in ips.slice(0, 2):
		for k in 4:
			s += "%02X" % int(ip.get_slice(".", k))
	return s

## [Kennung, Adressen] oder leer
static func unpack(s: String) -> Array:
	if not _valid(s):
		return []
	var out := PackedStringArray()
	for i in range(4, s.length() - 7, 8):
		var part := PackedStringArray()
		for k in 4:
			part.append(str(s.substr(i + k * 2, 2).hex_to_int()))
		out.append(".".join(part))
	return [s.substr(1, 3).hex_to_int(), out]

static func _valid(s: String) -> bool:
	return s.length() in [4, 12, 20] and s[0] == "B" and s.substr(1).is_valid_hex_number()
