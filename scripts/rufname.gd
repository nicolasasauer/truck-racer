class_name Rufname
extends Node
## Tauscht beim Verbinden die freiwilligen Spielernamen aus. Eigener Knoten statt eines RPC in
## net.gd: Ältere Versionen kennen ihn nicht, können so aber weiterhin mitfahren.

signal arrived(who: String)

const LONGEST := 12

var mine := ""

func send() -> void:
	if mine != "":
		_name.rpc(mine)

## Gilt für die eigene Eingabe und für alles, was vom anderen kommt: kurz, eine Zeile und nur
## Zeichen, die in der Schrift vorkommen.
static func clean(t: String) -> String:
	var r := ""
	for x in t.left(100):
		var u := x.unicode_at(0)
		if x in " -_." or (x >= "0" and x <= "9") or (x >= "A" and x <= "Z") or (x >= "a" and x <= "z") \
				or (u >= 0xC0 and u <= 0xFF and u != 0xD7 and u != 0xF7):
			if x != " " or not (r == "" or r.ends_with(" ")):
				r += x
	return r.left(LONGEST).strip_edges()

@rpc("any_peer", "call_remote", "reliable")
func _name(t: String) -> void:
	arrived.emit(clean(t))
