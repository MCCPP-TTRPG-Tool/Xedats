class_name XedatsCueCatalog
extends RefCounted

## Project-owned cue-to-event map loaded from `res://xedats_ext/cues.json`.
##
## A cue is a gameplay-facing name. The catalog resolves it to a registered
## Xedats event and applies optional default parameters.

var _cues: Dictionary[StringName, Dictionary] = {}
var _origins: Dictionary[StringName, String] = {}
var _host: Object = null
var _events: XedatsEventCatalog = null


## Loads and validates a cue catalog.
func load_from(p_path: String, p_source: String = "overlay") -> Dictionary:
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return {"ok": false, "loaded": 0, "message": loaded["message"]}
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return {"ok": false, "loaded": 0, "message": schema_check["message"]}
	var raw_cues: Variant = data.get("cues", {})
	if not (raw_cues is Dictionary):
		return {"ok": false, "loaded": 0, "message": "cues must be an object."}
	var failures: Array[String] = []
	for name_variant: Variant in raw_cues:
		var cue_name: StringName = StringName(name_variant)
		var record: Variant = raw_cues[name_variant]
		if cue_name == &"" or not (record is Dictionary):
			failures.append(str(cue_name))
			continue
		if _cues.has(cue_name):
			failures.append(
				(
					"duplicate cue '%s' from '%s' (already '%s')"
					% [cue_name, p_source, _origins.get(cue_name, "")]
				)
			)
			continue
		var cue_data: Dictionary = (record as Dictionary).duplicate(true)
		if str(cue_data.get("event", "")).is_empty():
			failures.append(str(cue_name))
			continue
		_origins[cue_name] = p_source
		_cues[cue_name] = cue_data
	return {
		"ok": failures.is_empty(),
		"loaded": _cues.size(),
		"failed": failures,
		"message": "Loaded %d cue(s); %d failed." % [_cues.size(), failures.size()],
	}


## Binds the catalog to a Xedats host and optional event catalog.
func bind(p_host: Object, p_events: XedatsEventCatalog = null) -> void:
	_host = p_host
	_events = p_events


## Clears the host binding.
func unbind() -> void:
	_host = null
	_events = null


## Triggers a cue through the bound host.
func trigger(
	p_cue: StringName, p_position: Vector3 = Vector3.ZERO, p_overrides: Dictionary = {}
) -> Node:
	var result: Node = null
	if _host != null and _cues.has(p_cue):
		var record: Dictionary = _cues[p_cue]
		var event_name: StringName = StringName(record.get("event", ""))
		if event_name != &"":
			var params: Dictionary = record.duplicate(true)
			params.erase("event")
			for key: Variant in p_overrides:
				params[key] = p_overrides[key]
			if not params.has("position"):
				params["position"] = p_position
			if _events != null:
				result = _events.trigger(event_name, p_position, params)
			elif _host.has_method("get_event_system"):
				var event_system: AudioEventSystem = (
					_host.call("get_event_system") as AudioEventSystem
				)
				if event_system != null:
					result = event_system.trigger_event_with_params(str(event_name), params)
	return result


## Returns the event name for a cue, or an empty string.
func event_for(p_cue: StringName) -> StringName:
	if not _cues.has(p_cue):
		return &""
	return StringName(_cues[p_cue].get("event", ""))


## Clears loaded data and origins.
func clear() -> void:
	_cues.clear()
	_origins.clear()


## True when the cue exists.
func has(p_cue: StringName) -> bool:
	return _cues.has(p_cue)


## Returns a copy of one cue record.
func cue(p_cue: StringName) -> Dictionary:
	if not _cues.has(p_cue):
		return {}
	return _cues[p_cue].duplicate(true)


## Returns a copy of all cue records.
func cues() -> Dictionary:
	return _cues.duplicate(true)
