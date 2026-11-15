class_name XedatsProjectProfile
extends RefCounted

## Data-only project profile loaded from `res://xedats_ext/profile.json`.
##
## The profile applies voice budgets, category buses, and effect chains through
## public Xedats methods. It never edits the linked addon.

var modules: Dictionary = {}
var voice_budget: Dictionary = {}
var category_bus_map: Dictionary = {}
var bus_parents: Dictionary = {}
var effect_chains: Dictionary = {}
var profile_resources: Dictionary = {}

var _created_buses: Array[String] = []
var _applied_effect_buses: Array[String] = []


## Loads a profile. Returns [code]{"ok", "message", "profile"}[/code].
static func load_from(p_path: String) -> Dictionary:
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return loaded
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return schema_check
	var profile: XedatsProjectProfile = XedatsProjectProfile.new()
	if data.get("modules") is Dictionary:
		profile.modules = (data["modules"] as Dictionary).duplicate(true)
	if data.get("voice_budget") is Dictionary:
		profile.voice_budget = (data["voice_budget"] as Dictionary).duplicate(true)
	if data.get("category_bus_map") is Dictionary:
		profile.category_bus_map = (data["category_bus_map"] as Dictionary).duplicate(true)
	if data.get("bus_parents") is Dictionary:
		profile.bus_parents = (data["bus_parents"] as Dictionary).duplicate(true)
	if data.get("effect_chains") is Dictionary:
		profile.effect_chains = (data["effect_chains"] as Dictionary).duplicate(true)
	if data.get("profile_resources") is Dictionary:
		profile.profile_resources = (data["profile_resources"] as Dictionary).duplicate(true)
	return {"ok": true, "message": "", "profile": profile}


## Applies the profile to a live Xedats host.
##
## The host must expose the public singleton methods used below. The method is
## cold-start oriented: call it before gameplay playback.
func apply(p_host: Object) -> Dictionary:
	if p_host == null:
		return {"ok": false, "message": "No Xedats host."}
	var failures: Array[String] = []
	_apply_voice_budget(p_host, failures)
	_apply_category_buses(p_host, failures)
	_apply_effect_chains(p_host, failures)
	if failures.is_empty():
		return {"ok": true, "message": "Profile applied."}
	return {"ok": false, "message": "Profile warnings: %s" % ", ".join(failures)}


## Removes only the buses and effects this profile created.
func unapply(p_host: Object) -> void:
	if p_host == null:
		return
	for index: int in range(_applied_effect_buses.size() - 1, -1, -1):
		var bus_name: String = _applied_effect_buses[index]
		if p_host.has_method("clear_bus_effects"):
			p_host.call("clear_bus_effects", bus_name)
	_applied_effect_buses.clear()
	for index: int in range(_created_buses.size() - 1, -1, -1):
		var bus_name: String = _created_buses[index]
		if p_host.has_method("remove_audio_bus"):
			p_host.call("remove_audio_bus", bus_name)
	_created_buses.clear()


## Returns the project module policy.
func module_policy() -> XedatsModulePolicy:
	return XedatsModulePolicy.new(modules)


## Maps a project category id to a bus name. Unknown categories pass through.
func resolve_category(p_category: String) -> String:
	var normalized: String = p_category.strip_edges()
	if normalized.is_empty():
		normalized = "SFX"
	if category_bus_map.has(normalized):
		var mapped: String = str(category_bus_map[normalized]).strip_edges()
		if not mapped.is_empty():
			return mapped
	return normalized


## Machine-readable summary.
func to_dict() -> Dictionary:
	return {
		"modules": modules.duplicate(true),
		"voice_budget": voice_budget.duplicate(true),
		"category_bus_map": category_bus_map.duplicate(true),
		"bus_parents": bus_parents.duplicate(true),
		"effect_chains": effect_chains.duplicate(true),
		"profile_resources": profile_resources.duplicate(true),
	}


func _apply_voice_budget(p_host: Object, p_failures: Array[String]) -> void:
	for key: Variant in voice_budget:
		var property_name: String = str(key)
		if p_host.get(property_name) == null:
			p_failures.append("unknown voice budget property '%s'" % property_name)
			continue
		p_host.set(property_name, int(voice_budget[key]))


func _apply_category_buses(p_host: Object, p_failures: Array[String]) -> void:
	if not p_host.has_method("create_audio_bus") or not p_host.has_method("has_audio_bus"):
		p_failures.append("host lacks bus methods")
		return
	for category: Variant in category_bus_map:
		var bus_name: String = str(category_bus_map[category]).strip_edges()
		if bus_name.is_empty():
			p_failures.append("empty bus for category '%s'" % str(category))
			continue
		if bool(p_host.call("has_audio_bus", bus_name)):
			continue
		var parent_bus: String = str(bus_parents.get(bus_name, "Master"))
		var bus_index: int = int(p_host.call("create_audio_bus", bus_name, parent_bus))
		if bus_index < 0:
			p_failures.append("could not create bus '%s'" % bus_name)
			continue
		_created_buses.append(bus_name)


func _apply_effect_chains(p_host: Object, p_failures: Array[String]) -> void:
	if not p_host.has_method("apply_effect_chain_to_bus"):
		if not effect_chains.is_empty():
			p_failures.append("host lacks effect-chain support")
		return
	for bus_key: Variant in effect_chains:
		var bus_name: String = str(bus_key).strip_edges()
		var path: String = str(effect_chains[bus_key]).strip_edges()
		if bus_name.is_empty() or path.is_empty():
			continue
		var chain: EffectChain = load(path) as EffectChain
		if chain == null:
			p_failures.append("effect chain not loaded: %s" % path)
			continue
		if not bool(p_host.call("apply_effect_chain_to_bus", bus_name, chain, true)):
			p_failures.append("effect chain not applied: %s" % bus_name)
			continue
		_applied_effect_buses.append(bus_name)
