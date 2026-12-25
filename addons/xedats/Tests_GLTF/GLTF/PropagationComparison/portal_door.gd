extends Node3D

signal open_state_changed(is_door_open: bool)

var is_open: bool = false


func set_open_state(value: bool) -> void:
	if is_open == value:
		return
	is_open = value
	rotation_degrees.y = -90.0 if is_open else 0.0
	open_state_changed.emit(is_open)
