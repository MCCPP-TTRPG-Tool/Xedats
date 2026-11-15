class_name XedatsInertExtension
extends RefCounted

## Lifecycle-only extension fixture for XE1 registry validation.
##
## It publishes no behavior kinds. It exists to prove registration, ordering,
## wire, and unwire without changing audio behavior.

var wired: bool = false


func on_wire(_p_host: Object) -> Dictionary:
	wired = true
	return {"ok": true, "message": "Inert extension wired."}


func on_unwire() -> void:
	wired = false


func describe() -> Dictionary:
	return {"kind": "inert", "wired": wired}
