class_name XedatsModulePolicy
extends RefCounted

## Logical module policy for a project overlay.
##
## This is advisory only. It never loads, unloads, or deletes Xedats code.
## `XedatsModuleLoader` remains the physical-presence probe.

var _flags: Dictionary = {}


func _init(p_flags: Dictionary = {}) -> void:
	_flags = p_flags.duplicate(true)


## True unless the profile explicitly disables the module id.
func is_enabled(p_module_id: StringName) -> bool:
	return bool(_flags.get(str(p_module_id), true))


## A copy of the declared flags.
func flags() -> Dictionary:
	return _flags.duplicate(true)


## Machine-readable summary.
func to_dict() -> Dictionary:
	return {"flags": flags()}
