class_name XedatsAdaptiveMusicRuntime
extends Node

## Project-owned adaptive music state machine over Xedats event layers.
##
## Layer events are started once and kept alive by looping streams. State
## changes fade project-owned layer buses; the scheduler quantizes transitions.

signal state_changed(previous_state: StringName, current_state: StringName)

var host: XedatsSingleton = null
var scheduler: XedatsSchedulerRuntime = null
var events: XedatsEventCatalog = null
var playback: XedatsPlaybackPolicy = null

var default_state: StringName = &""
var layers: Dictionary = {}
var states: Dictionary = {}
var transitions: Dictionary = {}

var _current_state: StringName = &""
var _layer_players: Dictionary[StringName, Node] = {}
var _created_buses: Array[String] = []
var _bus_tweens: Dictionary[String, Tween] = {}
var _started: bool = false


## Loads music data. Returns [code]{"ok", "message"}[/code].
func load_from(p_path: String) -> Dictionary:
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return loaded
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return schema_check
	default_state = StringName(data.get("default_state", ""))
	if data.get("layers") is Dictionary:
		layers = (data["layers"] as Dictionary).duplicate(true)
	if data.get("states") is Dictionary:
		states = (data["states"] as Dictionary).duplicate(true)
	if data.get("transitions") is Dictionary:
		transitions = (data["transitions"] as Dictionary).duplicate(true)
	return {"ok": true, "message": ""}


## Configures the runtime. Call before adding it to the tree.
func configure(
	p_host: XedatsSingleton,
	p_scheduler: XedatsSchedulerRuntime,
	p_events: XedatsEventCatalog,
	p_playback: XedatsPlaybackPolicy
) -> void:
	host = p_host
	scheduler = p_scheduler
	events = p_events
	playback = p_playback


## Starts every layer event and applies the default state.
func start() -> Dictionary:
	if _started:
		return {"ok": true, "message": "Music already started."}
	if host == null or events == null:
		return {"ok": false, "message": "Music host/event catalog unavailable."}
	for layer_id: Variant in layers:
		var layer: Dictionary = _dict(layers[layer_id])
		var bus_name: String = str(layer.get("bus", "")).strip_edges()
		var event_name: StringName = StringName(layer.get("event", ""))
		if bus_name.is_empty() or event_name == &"":
			continue
		_ensure_bus(bus_name)
		host.set_category_volume(bus_name, 0.0)
		var player: Node = events.trigger(event_name, Vector3.ZERO, {"volume": 1.0})
		if player != null:
			_layer_players[StringName(layer_id)] = player
	var initial: StringName = default_state
	if initial == &"" and not states.is_empty():
		initial = StringName(states.keys()[0])
	_started = true
	_current_state = initial
	_apply_state(initial, 0)
	return {"ok": true, "message": "Music started."}


## Schedules a state transition. Quantize is `immediate`, `beat`, or `bar`.
func set_state(p_state: StringName, p_quantize: String = "") -> Dictionary:
	if not _started:
		var started: Dictionary = start()
		if not started["ok"]:
			return started
	if not states.has(str(p_state)):
		return {"ok": false, "message": "Unknown music state '%s'." % p_state}
	if p_state == _current_state:
		return {"ok": true, "message": "State already active."}
	var transition: Dictionary = _dict(transitions.get("%s->%s" % [_current_state, p_state], {}))
	var fade_ms: int = int(transition.get("fade_ms", 500))
	var quantize: String = (
		p_quantize if not p_quantize.is_empty() else str(transition.get("quantize", "bar"))
	)
	if scheduler == null:
		_transition_to(p_state, fade_ms)
		return {"ok": true, "message": "State changed immediately."}
	var scheduled: Dictionary = scheduler.schedule(
		func() -> void: _transition_to(p_state, fade_ms), quantize
	)
	return scheduled


## Stops layer players, fades buses out, and removes project-created buses.
func stop() -> void:
	if not _started:
		return
	for layer_id: StringName in _layer_players:
		var player: Node = _layer_players[layer_id]
		if player == null or not is_instance_valid(player):
			continue
		if playback != null:
			playback.stop_player(player, host)
		else:
			player.stop()
	_layer_players.clear()
	for bus_name: String in _bus_tweens:
		var tween: Tween = _bus_tweens[bus_name]
		if tween != null and tween.is_valid():
			tween.kill()
	_bus_tweens.clear()
	for bus_name: String in _created_buses:
		if host != null and host.has_method("remove_audio_bus"):
			host.call("remove_audio_bus", bus_name)
	_created_buses.clear()
	_started = false
	_current_state = &""


func active_state() -> StringName:
	return _current_state


func state_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for key: Variant in states:
		out.append(StringName(key))
	return out


func layer_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for key: Variant in layers:
		out.append(StringName(key))
	return out


func _transition_to(p_state: StringName, p_fade_ms: int) -> void:
	var previous: StringName = _current_state
	_current_state = p_state
	_apply_state(p_state, p_fade_ms)
	state_changed.emit(previous, p_state)


func _apply_state(p_state: StringName, p_fade_ms: int) -> void:
	var state: Dictionary = _dict(states.get(str(p_state), {}))
	for layer_id: Variant in layers:
		var layer: Dictionary = _dict(layers[layer_id])
		var bus_name: String = str(layer.get("bus", "")).strip_edges()
		if bus_name.is_empty():
			continue
		var target: float = clampf(float(state.get(str(layer_id), 0.0)), 0.0, 1.0)
		_fade_bus(bus_name, target, p_fade_ms)


func _fade_bus(p_bus: String, p_target: float, p_fade_ms: int) -> void:
	if host == null:
		return
	if _bus_tweens.has(p_bus):
		var previous: Tween = _bus_tweens[p_bus]
		if previous != null and previous.is_valid():
			previous.kill()
	if p_fade_ms <= 0:
		host.set_category_volume(p_bus, p_target)
		return
	var from_value: float = host.get_category_volume(p_bus)
	var tween: Tween = host.create_tween()
	if tween == null:
		host.set_category_volume(p_bus, p_target)
		return
	tween.tween_method(
		func(p_value: float) -> void:
			if host != null:
				host.set_category_volume(p_bus, clampf(p_value, 0.0, 1.0)),
		from_value,
		p_target,
		float(p_fade_ms) / 1000.0,
	)
	_bus_tweens[p_bus] = tween


func _ensure_bus(p_bus: String) -> void:
	if host == null:
		return
	if host.has_audio_bus(p_bus):
		return
	var index: int = host.create_audio_bus(p_bus, "Music")
	if index >= 0:
		_created_buses.append(p_bus)


func _dict(p_value: Variant) -> Dictionary:
	return (p_value as Dictionary).duplicate(true) if p_value is Dictionary else {}
