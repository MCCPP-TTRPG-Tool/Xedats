class_name XedatsDataCatalog
extends RefCounted

## Shared JSON loader and schema check for the project overlay.
##
## The overlay is project-owned code. It never writes into `addons/xedats`.

const SCHEMA: int = 1


## Loads a JSON dictionary from [param p_path].
##
## Returns [code]{"ok", "message", "data"}[/code].
static func load_json(p_path: String) -> Dictionary:
	if p_path.is_empty():
		return {"ok": false, "message": "Path is empty.", "data": {}}
	if not FileAccess.file_exists(p_path):
		return {"ok": false, "message": "File not found: %s" % p_path, "data": {}}
	var text: String = FileAccess.get_file_as_string(p_path)
	if text.is_empty():
		return {"ok": false, "message": "File is empty: %s" % p_path, "data": {}}
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {"ok": false, "message": "Not a JSON object: %s" % p_path, "data": {}}
	return {"ok": true, "message": "", "data": parsed}


## Checks the overlay schema version.
static func check_schema(p_data: Dictionary, p_expected: int = SCHEMA) -> Dictionary:
	var schema: int = int(p_data.get("schema", 0))
	if schema != p_expected:
		return {
			"ok": false,
			"message": "Unsupported schema %d (expected %d)." % [schema, p_expected],
		}
	return {"ok": true, "message": ""}


## Returns a `Vector2` from a two-element array, or [param p_default].
static func to_vector2(p_value: Variant, p_default: Vector2) -> Vector2:
	if p_value is Array:
		var values: Array = p_value
		if values.size() == 2:
			return Vector2(float(values[0]), float(values[1]))
	return p_default
