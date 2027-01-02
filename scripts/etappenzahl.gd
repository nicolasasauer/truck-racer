class_name Etappenzahl
extends Node
## Sagt dem anderen, wie viele Kampagnenetappen diese Version kennt. Ältere Versionen melden sich
## nicht und kennen nur die ersten 15. Eigener Knoten aus demselben Grund wie Rufname.

const OLD := 15

var theirs := OLD

func send() -> void:
	_count.rpc(Campaign.count())

@rpc("any_peer", "call_remote", "reliable")
func _count(n: int) -> void:
	theirs = n
