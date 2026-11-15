class_name XedatsSpatialPolicy
extends RefCounted

## Project-owned spatial data and player application.
##
## Data maps materials, rooms, and portals to public Xedats player properties.
## It never touches private player state or replaces the core spatial path.

const SCHEMA: int = 1
const PROPERTY_KEYS: Array[StringName] = [
	&"gain_scale",
	&"pitch_scale",
	&"occlusion_intensity",
	&"enable_occlusion",
	&"enable_distance_filtering",
	&"max_distance_for_attenuation",
	&"enable_doppler",
	&"doppler_speed_multiplier",
	&"occluded",
]

var update_hz: float = 10.0
var materials: Dictionary = {}
var rooms: Dictionary = {}
var portals: Dictionary = {}


## Loads spatial data. Returns [code]{"ok", "message", "policy"}[/code].
static func load_from(p_path: String) -> Dictionary:
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return loaded
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return schema_check
	var policy: XedatsSpatialPolicy = XedatsSpatialPolicy.new()
	policy.update_hz = maxf(0.0, float(data.get("update_hz", 10.0)))
	if data.get("materials") is Dictionary:
		policy.materials = (data["materials"] as Dictionary).duplicate(true)
	if data.get("rooms") is Dictionary:
		policy.rooms = (data["rooms"] as Dictionary).duplicate(true)
	if data.get("portals") is Dictionary:
		policy.portals = (data["portals"] as Dictionary).duplicate(true)
	return {"ok": true, "message": "", "policy": policy}


## Resolves data and provider values for one spatial context.
static func resolve_values(
	p_registry: XedatsExtensionRegistry, p_policy: XedatsSpatialPolicy, p_context: Dictionary
) -> Dictionary:
	var values: Dictionary = p_policy.evaluate(p_context) if p_policy != null else {}
	if p_registry != null:
		var override: Variant = p_registry.resolve(
			XedatsExtensionRegistry.KIND_SPATIAL_POLICY, p_context
		)
		if override is Dictionary:
			values.merge(override as Dictionary, true)
	return values


## Applies public player properties. The base volume/pitch is cached on the player.
static func apply_values(p_player: Node, p_values: Dictionary) -> void:
	if p_player == null:
		return
	if p_player.has_meta("xedats_spatial_base_volume_db"):
		var base_volume: float = float(p_player.get_meta("xedats_spatial_base_volume_db"))
		var gain: float = maxf(0.0001, float(p_values.get("gain_scale", 1.0)))
		p_player.volume_db = base_volume + linear_to_db(gain)
	if p_player.has_meta("xedats_spatial_base_pitch"):
		var base_pitch: float = float(p_player.get_meta("xedats_spatial_base_pitch"))
		var pitch: float = float(p_values.get("pitch_scale", 1.0))
		p_player.pitch_scale = base_pitch * pitch
	for key: StringName in PROPERTY_KEYS:
		if key == &"gain_scale" or key == &"pitch_scale":
			continue
		if not p_values.has(key):
			continue
		if key == &"occluded":
			if p_player.has_method("set_occluded"):
				p_player.call("set_occluded", bool(p_values[key]))
			continue
		if p_player.get(str(key)) != null:
			p_player.set(str(key), p_values[key])


## Resolves material, room, and portal data into public property values.
func evaluate(p_context: Dictionary) -> Dictionary:
	var values: Dictionary = {}
	var material_id: String = str(p_context.get("material", "")).strip_edges()
	if not material_id.is_empty():
		_merge_material(values, material_id)
	var room_id: String = str(p_context.get("room", "")).strip_edges()
	if not room_id.is_empty():
		var room: Dictionary = _dict(rooms.get(room_id, {}))
		var room_material: String = str(room.get("material", ""))
		if not room_material.is_empty():
			_merge_material(values, room_material)
		_merge_props(values, room)
	var portal_id: String = str(p_context.get("portal", "")).strip_edges()
	if not portal_id.is_empty():
		var portal: Dictionary = _dict(portals.get(portal_id, {}))
		var portal_material: String = str(portal.get("material", ""))
		if not portal_material.is_empty():
			_merge_material(values, portal_material)
		_merge_props(values, portal)
	var direct: Variant = p_context.get("spatial", {})
	if direct is Dictionary:
		_merge_props(values, direct)
	return values


## Machine-readable summary.
func to_dict() -> Dictionary:
	return {
		"update_hz": update_hz,
		"materials": materials.duplicate(true),
		"rooms": rooms.duplicate(true),
		"portals": portals.duplicate(true),
	}


func _merge_material(p_values: Dictionary, p_material_id: String) -> void:
	var material: Dictionary = _dict(materials.get(p_material_id, {}))
	_merge_props(p_values, material)


func _merge_props(p_values: Dictionary, p_source: Dictionary) -> void:
	for key: Variant in p_source:
		var key_name: StringName = StringName(key)
		if PROPERTY_KEYS.has(key_name):
			p_values[key_name] = p_source[key]


func _dict(p_value: Variant) -> Dictionary:
	return (p_value as Dictionary).duplicate(true) if p_value is Dictionary else {}
