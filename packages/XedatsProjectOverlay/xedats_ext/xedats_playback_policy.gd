class_name XedatsPlaybackPolicy
extends RefCounted

## Project-owned playback policy: priority, cooldowns, concurrency, and ducking.
##
## All effects use public Xedats methods. The policy owns only its own active
## playback records and bus-volume snapshots.

var defaults: Dictionary = {}
var events: Dictionary = {}
var categories: Dictionary = {}
var ducking: Array[Dictionary] = []

var _host: Object = null
var _active: Array[Dictionary] = []
var _last_played: Dictionary[StringName, int] = {}
var _duck_counts: Dictionary[String, int] = {}
var _duck_originals: Dictionary[String, float] = {}
var _duck_tweens: Dictionary[String, Tween] = {}
var _last_reason: String = ""


## Loads a playback policy. Returns [code]{"ok", "message", "policy"}[/code].
static func load_from(p_path: String) -> Dictionary:
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return loaded
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return schema_check
	var policy: XedatsPlaybackPolicy = XedatsPlaybackPolicy.new()
	if data.get("defaults") is Dictionary:
		policy.defaults = (data["defaults"] as Dictionary).duplicate(true)
	if data.get("events") is Dictionary:
		policy.events = (data["events"] as Dictionary).duplicate(true)
	if data.get("categories") is Dictionary:
		policy.categories = (data["categories"] as Dictionary).duplicate(true)
	if data.get("ducking") is Array:
		for raw: Variant in data["ducking"]:
			if raw is Dictionary:
				policy.ducking.append((raw as Dictionary).duplicate(true))
	return {"ok": true, "message": "", "policy": policy}


## Binds the live Xedats host used for ducking and pool returns.
func bind(p_host: Object) -> void:
	_host = p_host


## Returns the last denial reason for diagnostics.
func last_reason() -> String:
	return _last_reason


## Evaluates whether an event may play. Does not mutate state.
func evaluate(p_event: StringName, p_category: String, _p_context: Dictionary = {}) -> Dictionary:
	var event_rule: Dictionary = _rule_for(events, str(p_event))
	var category_rule: Dictionary = _rule_for(categories, p_category)
	var priority: int = int(
		event_rule.get("priority", category_rule.get("priority", defaults.get("priority", 0)))
	)
	var cooldown_ms: int = int(
		event_rule.get(
			"cooldown_ms", category_rule.get("cooldown_ms", defaults.get("cooldown_ms", 0))
		)
	)
	var max_event: int = int(
		(
			event_rule
			. get(
				"max_concurrent",
				category_rule.get("max_concurrent", defaults.get("max_concurrent", 0)),
			)
		)
	)
	var max_category: int = int(category_rule.get("max_concurrent", 0))
	var reason: String = ""
	if cooldown_ms > 0 and _last_played.has(p_event):
		var elapsed: int = Time.get_ticks_msec() - int(_last_played[p_event])
		if elapsed < cooldown_ms:
			reason = "cooldown"
	if reason.is_empty() and max_event > 0 and active_for_event(p_event) >= max_event:
		reason = "event_concurrency"
	if reason.is_empty() and max_category > 0 and active_for_category(p_category) >= max_category:
		reason = "category_concurrency"
	_last_reason = reason
	return {
		"allow": reason.is_empty(),
		"reason": reason,
		"priority": priority,
		"duck": _duck_rule_for(p_event, p_category),
	}


## Records a successful playback. The player is stored weakly.
func record(
	p_event: StringName, p_category: String, p_player: Node, p_priority: int, p_duck: Dictionary
) -> void:
	if p_player == null:
		return
	_last_played[p_event] = Time.get_ticks_msec()
	(
		_active
		. append(
			{
				"event": p_event,
				"category": p_category,
				"player_ref": weakref(p_player),
				"priority": p_priority,
				"duck": p_duck.duplicate(true),
			}
		)
	)
	if not p_duck.is_empty():
		_start_duck(p_duck)


## Finishes the record for [param p_player], if present.
func on_player_finished(p_player: Node) -> void:
	var index: int = _index_of_player(p_player)
	if index >= 0:
		_finish_record(index)


## Stops and returns the active playback for [param p_player], if tracked.
func stop_player(p_player: Node, p_host: Object) -> void:
	var index: int = _index_of_player(p_player)
	if index >= 0:
		stop_record(_active[index], p_host)


## Stops and returns one active playback, then releases its duck.
func stop_record(p_record: Dictionary, p_host: Object) -> void:
	var index: int = _active.find(p_record)
	if index < 0:
		return
	var player: Node = _record_player(p_record)
	_finish_record(index)
	if player == null or p_host == null:
		return
	player.stop()
	if player is AudioStreamPlayer2D:
		if p_host.has_method("return_player_2d_to_pool"):
			p_host.call("return_player_2d_to_pool", player)
	elif p_host.has_method("return_player_to_pool"):
		p_host.call("return_player_to_pool", player)


## Returns the lowest-priority active record, or an empty dictionary.
func lowest_priority_record() -> Dictionary:
	if _active.is_empty():
		return {}
	var lowest: Dictionary = _active[0]
	for record: Dictionary in _active:
		if int(record["priority"]) < int(lowest["priority"]):
			lowest = record
	return lowest


func active_count() -> int:
	return _active.size()


## Active player nodes, in registration order.
func active_players() -> Array[Node]:
	var out: Array[Node] = []
	for record: Dictionary in _active:
		var player: Node = _record_player(record)
		if player != null:
			out.append(player)
	return out


func active_for_event(p_event: StringName) -> int:
	var count: int = 0
	for record: Dictionary in _active:
		if StringName(record.get("event", "")) == p_event:
			count += 1
	return count


func active_for_category(p_category: String) -> int:
	var count: int = 0
	for record: Dictionary in _active:
		if str(record.get("category", "")) == p_category:
			count += 1
	return count


## Stops every active record and restores every ducked bus.
func clear(p_host: Object) -> void:
	var records: Array[Dictionary] = _active.duplicate()
	for index: int in range(records.size() - 1, -1, -1):
		stop_record(records[index], p_host)
	_active.clear()
	_last_played.clear()
	_restore_all_ducks(p_host)


## Machine-readable policy snapshot.
func to_dict() -> Dictionary:
	return {
		"defaults": defaults.duplicate(true),
		"events": events.duplicate(true),
		"categories": categories.duplicate(true),
		"ducking": ducking.duplicate(true),
		"active": _active.size(),
	}


func _rule_for(p_table: Dictionary, p_key: String) -> Dictionary:
	var value: Variant = p_table.get(p_key, {})
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}


func _duck_rule_for(p_event: StringName, p_category: String) -> Dictionary:
	for rule: Dictionary in ducking:
		var source: String = str(rule.get("source", ""))
		var source_event: StringName = StringName(rule.get("source_event", ""))
		if (
			(not source.is_empty() and source == p_category)
			or (source_event != &"" and source_event == p_event)
		):
			return rule.duplicate(true)
	return {}


func _index_of_player(p_player: Node) -> int:
	for index: int in range(_active.size()):
		if _record_player(_active[index]) == p_player:
			return index
	return -1


func _record_player(p_record: Dictionary) -> Node:
	var ref: Variant = p_record.get("player_ref", null)
	if ref is WeakRef:
		return (ref as WeakRef).get_ref() as Node
	return null


func _finish_record(p_index: int) -> void:
	var record: Dictionary = _active[p_index]
	_active.remove_at(p_index)
	var duck: Dictionary = record.get("duck", {})
	if not duck.is_empty():
		_release_duck(duck)


func _start_duck(p_rule: Dictionary) -> void:
	if _host == null:
		return
	var targets: Variant = p_rule.get("targets", [])
	if not (targets is Array):
		return
	var amount_db: float = float(p_rule.get("amount_db", -6.0))
	var attack_ms: int = int(p_rule.get("attack_ms", 0))
	for target_variant: Variant in targets:
		var target: String = str(target_variant).strip_edges()
		if target.is_empty():
			continue
		if not _duck_originals.has(target):
			_duck_originals[target] = float(_host.call("get_category_volume", target))
		var count: int = int(_duck_counts.get(target, 0)) + 1
		_duck_counts[target] = count
		if count == 1:
			var original: float = float(_duck_originals[target])
			_set_bus_volume(target, clampf(original * db_to_linear(amount_db), 0.0, 1.0), attack_ms)


func _release_duck(p_rule: Dictionary) -> void:
	if _host == null:
		return
	var targets: Variant = p_rule.get("targets", [])
	if not (targets is Array):
		return
	var release_ms: int = int(p_rule.get("release_ms", 0))
	for target_variant: Variant in targets:
		var target: String = str(target_variant).strip_edges()
		if target.is_empty() or not _duck_counts.has(target):
			continue
		var count: int = int(_duck_counts[target]) - 1
		if count > 0:
			_duck_counts[target] = count
			continue
		_duck_counts.erase(target)
		if _duck_originals.has(target):
			var original: float = float(_duck_originals[target])
			_duck_originals.erase(target)
			_set_bus_volume(target, original, release_ms)


func _set_bus_volume(p_target: String, p_value: float, p_duration_ms: int) -> void:
	if _host == null:
		return
	if p_duration_ms <= 0:
		_host.call("set_category_volume", p_target, clampf(p_value, 0.0, 1.0))
		return
	if _duck_tweens.has(p_target):
		var previous: Tween = _duck_tweens[p_target]
		if previous != null and previous.is_valid():
			previous.kill()
	var from_value: float = float(_host.call("get_category_volume", p_target))
	var tween: Tween = _host.call("create_tween") as Tween
	if tween == null:
		_host.call("set_category_volume", p_target, clampf(p_value, 0.0, 1.0))
		return
	tween.tween_method(
		func(p_volume: float) -> void:
			_host.call("set_category_volume", p_target, clampf(p_volume, 0.0, 1.0)),
		from_value,
		clampf(p_value, 0.0, 1.0),
		float(p_duration_ms) / 1000.0,
	)
	_duck_tweens[p_target] = tween


func _restore_all_ducks(p_host: Object) -> void:
	if p_host == null:
		return
	for target: String in _duck_originals.keys():
		if _duck_tweens.has(target):
			var tween: Tween = _duck_tweens[target]
			if tween != null and tween.is_valid():
				tween.kill()
		p_host.call("set_category_volume", target, clampf(float(_duck_originals[target]), 0.0, 1.0))
	_duck_originals.clear()
	_duck_counts.clear()
	_duck_tweens.clear()
