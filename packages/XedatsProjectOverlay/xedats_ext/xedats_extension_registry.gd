class_name XedatsExtensionRegistry
extends RefCounted

## Project-owned extension registry.
##
## The registry validates descriptors, orders providers deterministically, wires
## lifecycle hooks, and resolves the small XE2 provider set. It never reaches
## into private Xedats state.

const API_VERSION: int = 1
const KIND_EVENT_PROVIDER: StringName = &"event_provider"
const KIND_STREAM_RESOLVER: StringName = &"stream_resolver"
const KIND_ROUTE_POLICY: StringName = &"route_policy"
const KIND_EFFECT_CHAIN_POLICY: StringName = &"effect_chain_policy"
const KIND_PLAYBACK_POLICY: StringName = &"playback_policy"
const KIND_SPATIAL_POLICY: StringName = &"spatial_policy"
const KINDS: Array[StringName] = [
	KIND_EVENT_PROVIDER,
	KIND_STREAM_RESOLVER,
	KIND_ROUTE_POLICY,
	KIND_EFFECT_CHAIN_POLICY,
	KIND_PLAYBACK_POLICY,
	KIND_SPATIAL_POLICY,
]

var _host: Object = null
var _wired: bool = false
var _entries: Dictionary[StringName, Dictionary] = {}
var _order: int = 0


## Registry API version.
func api_version() -> int:
	return API_VERSION


## Registers one descriptor.
##
## Required keys: `id`, `api_version`, `entry`. `kinds` is an array of provider
## kind ids; an empty array is a lifecycle-only extension. Returns
## [code]{"ok", "message"}[/code].
func register(p_descriptor: Dictionary) -> Dictionary:
	var extension_id: StringName = StringName(p_descriptor.get("id", ""))
	var extension_api: int = int(p_descriptor.get("api_version", 0))
	var kinds_raw: Variant = p_descriptor.get("kinds", [])
	var entry: Variant = p_descriptor.get("entry", null)
	var error: String = ""
	if extension_id == &"":
		error = "Extension id is required."
	elif _entries.has(extension_id):
		error = "Duplicate extension id: %s" % extension_id
	elif extension_api != API_VERSION:
		error = "Unsupported extension API version %d." % extension_api
	else:
		error = _validate_kinds(kinds_raw)
	if error.is_empty() and entry == null:
		error = "Extension entry is required."
	elif error.is_empty() and entry is String and not ResourceLoader.exists(str(entry)):
		error = "Extension entry not found: %s" % str(entry)
	if not error.is_empty():
		return {"ok": false, "message": error}
	var descriptor: Dictionary = p_descriptor.duplicate(true)
	descriptor["id"] = extension_id
	descriptor["kinds"] = _normalized_kinds(kinds_raw)
	descriptor["priority"] = int(descriptor.get("priority", 0))
	descriptor["enabled"] = bool(descriptor.get("enabled", true))
	descriptor["order"] = _order
	descriptor["state"] = &"registered"
	_order += 1
	_entries[extension_id] = descriptor
	return {"ok": true, "message": "Registered %s." % extension_id}


## Removes one descriptor and unwires it when needed.
func unregister(p_id: StringName) -> Dictionary:
	if not _entries.has(p_id):
		return {"ok": false, "message": "Unknown extension id: %s" % p_id}
	if _wired:
		_unwire_entry(_entries[p_id])
	_entries.erase(p_id)
	return {"ok": true, "message": "Unregistered %s." % p_id}


## Wires every enabled descriptor in deterministic order.
func wire(p_host: Object) -> Dictionary:
	if _wired:
		return {"ok": false, "message": "Registry is already wired."}
	if p_host == null:
		return {"ok": false, "message": "No host."}
	_host = p_host
	_wired = true
	var failures: Array[String] = []
	for descriptor: Dictionary in _ordered_descriptors():
		if not bool(descriptor.get("enabled", true)):
			descriptor["state"] = &"disabled"
			continue
		var entry: Object = _entry_object(descriptor)
		if entry == null:
			descriptor["state"] = &"failed"
			failures.append(str(descriptor.get("id", "")))
			continue
		descriptor["_instance"] = entry
		var result: Variant = null
		if entry.has_method("on_wire"):
			result = entry.call("on_wire", p_host)
		if result is Dictionary and not bool((result as Dictionary).get("ok", true)):
			descriptor["state"] = &"failed"
			failures.append(str(descriptor.get("id", "")))
			if entry.has_method("on_unwire"):
				entry.call("on_unwire")
			continue
		descriptor["state"] = &"wired"
	if failures.is_empty():
		return {"ok": true, "message": "Wired %d extension(s)." % _entries.size()}
	return {"ok": false, "message": "Failed: %s" % ", ".join(failures)}


## Unwires entries in reverse order.
func unwire() -> void:
	if not _wired:
		return
	var ordered: Array[Dictionary] = _ordered_descriptors()
	for index: int in range(ordered.size() - 1, -1, -1):
		_unwire_entry(ordered[index])
	_wired = false
	_host = null


## Machine-readable registry state.
func describe() -> Dictionary:
	var entries: Array[Dictionary] = []
	for descriptor: Dictionary in _ordered_descriptors():
		var kind_names: Array[String] = []
		for kind: StringName in descriptor.get("kinds", []):
			kind_names.append(str(kind))
		(
			entries
			. append(
				{
					"id": str(descriptor.get("id", "")),
					"kinds": kind_names,
					"priority": int(descriptor.get("priority", 0)),
					"enabled": bool(descriptor.get("enabled", true)),
					"state": str(descriptor.get("state", "")),
					"source": str(descriptor.get("source", "")),
				}
			)
		)
	return {
		"api_version": API_VERSION,
		"wired": _wired,
		"entries": entries,
	}


## Provider descriptors for a kind, ordered by priority then registration order.
func providers(p_kind: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for descriptor: Dictionary in _ordered_descriptors():
		var state: String = str(descriptor.get("state", "registered"))
		if not bool(descriptor.get("enabled", true)) or state == "failed" or state == "disabled":
			continue
		if _kinds_include(descriptor.get("kinds", []), p_kind):
			out.append(descriptor)
	return out


## Resolves a provider point. Returns the first non-null provider result.
func resolve(p_kind: StringName, p_context: Dictionary = {}) -> Variant:
	for descriptor: Dictionary in providers(p_kind):
		var entry: Object = _entry_object(descriptor)
		if entry == null:
			continue
		var result: Variant = _call_provider(entry, p_kind, p_context)
		if result != null:
			return result
	return null


func _call_provider(p_entry: Object, p_kind: StringName, p_context: Dictionary) -> Variant:
	var result: Variant = null
	match p_kind:
		KIND_EVENT_PROVIDER:
			if p_entry.has_method("resolve_event"):
				result = p_entry.call(
					"resolve_event", StringName(p_context.get("name", "")), p_context
				)
		KIND_STREAM_RESOLVER:
			if p_entry.has_method("resolve_stream"):
				result = (
					p_entry
					. call(
						"resolve_stream",
						StringName(p_context.get("event", "")),
						p_context.get("container", null),
						p_context,
					)
				)
		KIND_ROUTE_POLICY:
			if p_entry.has_method("resolve_route"):
				result = (
					p_entry
					. call(
						"resolve_route",
						str(p_context.get("category", "")),
						str(p_context.get("requested_bus", "")),
						p_context,
					)
				)
		KIND_EFFECT_CHAIN_POLICY:
			if p_entry.has_method("effect_chain"):
				result = p_entry.call("effect_chain", str(p_context.get("bus", "")), p_context)
		KIND_PLAYBACK_POLICY:
			if p_entry.has_method("evaluate"):
				result = (
					p_entry
					. call(
						"evaluate",
						StringName(p_context.get("event", "")),
						str(p_context.get("category", "")),
						p_context,
					)
				)
		KIND_SPATIAL_POLICY:
			if p_entry.has_method("evaluate"):
				result = p_entry.call("evaluate", p_context)
	return result


func _validate_kinds(p_kinds: Variant) -> String:
	if p_kinds == null:
		return ""
	if not (p_kinds is Array):
		return "Extension kinds must be an array."
	for kind: Variant in p_kinds:
		if not (kind is String or kind is StringName):
			return "Extension kind ids must be strings."
		var kind_name: StringName = StringName(kind)
		if not KINDS.has(kind_name):
			return "Unknown extension kind '%s'." % kind_name
	return ""


func _normalized_kinds(p_kinds: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if p_kinds is Array:
		for kind: Variant in p_kinds:
			out.append(StringName(kind))
	return out


func _kinds_include(p_kinds: Variant, p_kind: StringName) -> bool:
	if p_kinds is Array:
		for kind: Variant in p_kinds:
			if StringName(kind) == p_kind:
				return true
	return false


func _ordered_descriptors() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for extension_id: StringName in _entries:
		out.append(_entries[extension_id])
	out.sort_custom(_compare_descriptors)
	return out


func _compare_descriptors(p_a: Dictionary, p_b: Dictionary) -> bool:
	var priority_a: int = int(p_a.get("priority", 0))
	var priority_b: int = int(p_b.get("priority", 0))
	if priority_a != priority_b:
		return priority_a < priority_b
	var order_a: int = int(p_a.get("order", 0))
	var order_b: int = int(p_b.get("order", 0))
	if order_a != order_b:
		return order_a < order_b
	return str(p_a.get("id", "")) < str(p_b.get("id", ""))


func _entry_object(p_descriptor: Dictionary) -> Object:
	var instance: Variant = p_descriptor.get("_instance", null)
	if instance is Object:
		return instance as Object
	var entry: Variant = p_descriptor.get("entry", null)
	if entry is Object:
		return entry as Object
	if entry is Script:
		return (entry as Script).new() as Object
	if entry is String:
		var script: Script = load(str(entry)) as Script
		if script != null:
			return script.new() as Object
	return null


func _unwire_entry(p_descriptor: Dictionary) -> void:
	var entry: Variant = p_descriptor.get("_instance", null)
	if entry is Object and (entry as Object).has_method("on_unwire"):
		(entry as Object).call("on_unwire")
	p_descriptor["_instance"] = null
	p_descriptor["state"] = &"registered"
