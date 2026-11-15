class_name XedatsEventCatalog
extends RefCounted

## Project-owned named-event catalog loaded from `res://xedats_ext/events.json`.
##
## The catalog builds containers from stream paths when needed, applies route and
## effect policy, and registers events through the public Xedats
## [AudioEventSystem]. Provider-resolved events are played transiently.

var _events: Dictionary[StringName, Dictionary] = {}
var _origins: Dictionary[StringName, String] = {}
var _registered: Array[StringName] = []
var _event_system: AudioEventSystem = null
var _host: Object = null
var _profile: XedatsProjectProfile = null
var _registry: XedatsExtensionRegistry = null
var _playback: XedatsPlaybackPolicy = null
var _spatial: XedatsSpatialPolicy = null
var _applied_effect_buses: Array[String] = []
var _active_playbacks: Dictionary[StringName, int] = {}


## Attaches the provider registry. Safe to call before or after [method load_from].
func set_registry(p_registry: XedatsExtensionRegistry) -> void:
	_registry = p_registry
	for event_name: StringName in _events:
		var descriptor: Dictionary = _events[event_name]
		descriptor["container"] = _wrap_container(event_name, descriptor["container"])


## Attaches the playback policy.
func set_playback_policy(p_playback: XedatsPlaybackPolicy) -> void:
	_playback = p_playback


## Attaches the spatial data policy.
func set_spatial_policy(p_spatial: XedatsSpatialPolicy) -> void:
	_spatial = p_spatial


## Loads and validates an event catalog.
##
## Returns [code]{"ok", "loaded", "failed", "message"}[/code]. Valid events are
## kept even when another entry fails.
func load_from(
	p_path: String, p_profile: XedatsProjectProfile = null, p_source: String = "overlay"
) -> Dictionary:
	_profile = p_profile
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return {"ok": false, "loaded": 0, "failed": [], "message": loaded["message"]}
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return {"ok": false, "loaded": 0, "failed": [], "message": schema_check["message"]}
	var raw_events: Variant = data.get("events", {})
	if not (raw_events is Dictionary):
		return {"ok": false, "loaded": 0, "failed": [], "message": "events must be an object."}
	var failures: Array[String] = []
	for name_variant: Variant in raw_events:
		var event_name: StringName = StringName(name_variant)
		var record: Variant = raw_events[name_variant]
		if event_name == &"" or not (record is Dictionary):
			failures.append("invalid event '%s'" % str(event_name))
			continue
		if _events.has(event_name):
			failures.append(
				(
					"duplicate event '%s' from '%s' (already '%s')"
					% [event_name, p_source, _origins.get(event_name, "")]
				)
			)
			continue
		var event_data: Dictionary = record
		var container: AudioArrayContainer = _build_container(event_name, event_data)
		if container == null:
			failures.append("missing container for '%s'" % str(event_name))
			continue
		var category: String = str(event_data.get("category", "SFX"))
		_origins[event_name] = p_source
		_events[event_name] = {
			"container": container,
			"volume": clampf(float(event_data.get("volume", 1.0)), 0.0, 1.0),
			"pitch": clampf(float(event_data.get("pitch", 1.0)), 0.5, 2.0),
			"category": category,
			"is_3d": bool(event_data.get("is_3d", true)),
			"max_playback": int(event_data.get("max_playback", -1)),
			"metadata": _dictionary_or_empty(event_data.get("metadata", {})),
			"material": str(event_data.get("material", "")),
			"room": str(event_data.get("room", "")),
			"portal": str(event_data.get("portal", "")),
		}
	return {
		"ok": failures.is_empty(),
		"loaded": _events.size(),
		"failed": failures,
		"message": "Loaded %d event(s); %d failed." % [_events.size(), failures.size()],
	}


## Registers every loaded event with the host's [AudioEventSystem].
func register_all(p_host: Object) -> Dictionary:
	if p_host == null or not p_host.has_method("get_event_system"):
		return {"ok": false, "registered": 0, "failed": [], "message": "No Xedats host."}
	var event_system: AudioEventSystem = p_host.call("get_event_system") as AudioEventSystem
	if event_system == null:
		return {
			"ok": false, "registered": 0, "failed": [], "message": "AudioEventSystem unavailable."
		}
	_event_system = event_system
	_host = p_host
	var failures: Array[String] = []
	for event_name: StringName in _events:
		var descriptor: Dictionary = _events[event_name]
		var category: String = _resolve_route(str(descriptor["category"]), str(event_name))
		descriptor["category"] = category
		var registered: bool = (
			event_system
			. register_event(
				str(event_name),
				descriptor["container"],
				float(descriptor["volume"]),
				float(descriptor["pitch"]),
				category,
				bool(descriptor["is_3d"]),
			)
		)
		if not registered:
			failures.append(str(event_name))
			continue
		_registered.append(event_name)
		var max_playback: int = int(descriptor["max_playback"])
		if max_playback > 0:
			event_system.set_event_max_playback(str(event_name), max_playback)
		var metadata: Dictionary = descriptor["metadata"]
		for key: Variant in metadata:
			event_system.set_event_metadata(str(event_name), str(key), metadata[key])
		_apply_effect_chain(p_host, category, str(event_name))
	return {
		"ok": failures.is_empty(),
		"registered": _registered.size(),
		"failed": failures,
		"message": "Registered %d event(s); %d failed." % [_registered.size(), failures.size()],
	}


## Unregisters only the events this catalog registered.
func unregister_all() -> void:
	if _event_system == null:
		return
	for event_name: StringName in _registered:
		_event_system.unregister_event(str(event_name))
	_registered.clear()
	_event_system = null
	_host = null


## Triggers a local event, or a provider-resolved event when no local event exists.
func trigger(
	p_name: StringName, p_position: Vector3 = Vector3.ZERO, p_params: Dictionary = {}
) -> Node:
	if _events.has(p_name):
		return _trigger_registered(p_name, p_position, p_params)
	return _trigger_provider(p_name, p_position, p_params)


## Clears loaded data and origins.
func clear() -> void:
	_events.clear()
	_origins.clear()


## True when the catalog contains the event.
func has(p_name: StringName) -> bool:
	return _events.has(p_name)


## Returns a copy of one descriptor, or an empty dictionary.
func event(p_name: StringName) -> Dictionary:
	if not _events.has(p_name):
		return {}
	return _events[p_name].duplicate(true)


## Returns a copy of all descriptors.
func events() -> Dictionary:
	return _events.duplicate(true)


func _trigger_registered(p_name: StringName, p_position: Vector3, p_params: Dictionary) -> Node:
	if _event_system == null:
		return null
	if _has_stream_providers() or _playback != null:
		return _play_descriptor(p_name, _events[p_name], p_position, p_params)
	var params: Dictionary = p_params.duplicate(true)
	if not params.has("position"):
		params["position"] = p_position
	return _event_system.trigger_event_with_params(str(p_name), params)


func _trigger_provider(p_name: StringName, p_position: Vector3, p_params: Dictionary) -> Node:
	if _registry == null:
		return null
	var descriptor_value: Variant = (
		_registry
		. resolve(
			XedatsExtensionRegistry.KIND_EVENT_PROVIDER,
			{"name": str(p_name), "context": p_params.duplicate(true)},
		)
	)
	if not (descriptor_value is Dictionary):
		return null
	var descriptor: Dictionary = descriptor_value
	if not descriptor.has("container") and not descriptor.has("streams"):
		return null
	return _play_descriptor(p_name, descriptor, p_position, p_params)


func _play_descriptor(
	p_name: StringName, p_descriptor: Dictionary, p_position: Vector3, p_params: Dictionary
) -> Node:
	var host: XedatsSingleton = XedatsSingleton.peek_instance()
	if host == null:
		return null
	var category: String = _resolve_route(str(p_descriptor.get("category", "SFX")), str(p_name))
	var prepared: Dictionary = _prepare_playback(host, p_name, p_descriptor, category, p_params)
	if not bool(prepared.get("ok", false)):
		return null
	var priority: int = int(prepared.get("priority", 0))
	var duck: Dictionary = prepared.get("duck", {})
	var container: AudioArrayContainer = _build_container(p_name, p_descriptor)
	if container == null or container.StreamContainer.is_empty():
		return null
	var stream: AudioStream = container.get_stream()
	if stream == null:
		return null
	var player: Node = _make_player(host, p_descriptor, category, p_position)
	if player == null:
		return null
	var volume: float = clampf(
		float(p_params.get("volume", p_descriptor.get("volume", 1.0))), 0.0, 1.0
	)
	var pitch: float = clampf(
		float(p_params.get("pitch", p_descriptor.get("pitch", 1.0))), 0.5, 2.0
	)
	player.volume_db = linear_to_db(clampf(volume * container.get_random_volume(), 0.0, 1.0))
	player.pitch_scale = clampf(pitch * container.get_random_pitch(), 0.5, 2.0)
	player.set_meta("xedats_spatial_base_volume_db", player.volume_db)
	player.set_meta("xedats_spatial_base_pitch", player.pitch_scale)
	player.set_meta("xedats_event_name", str(p_name))
	player.set_meta("xedats_event_category", category)
	player.set_meta("xedats_spatial_material", str(p_descriptor.get("material", "")))
	player.set_meta("xedats_spatial_room", str(p_descriptor.get("room", "")))
	player.set_meta("xedats_spatial_portal", str(p_descriptor.get("portal", "")))
	_apply_spatial(player, p_name, category, p_descriptor)
	player.stream = stream
	player.play()
	_active_playbacks[p_name] = int(_active_playbacks.get(p_name, 0)) + 1
	if _playback != null:
		_playback.record(p_name, category, player, priority, duck)
	player.audio_finished_custom.connect(
		func(_p: Node) -> void: _on_player_finished(p_name, player),
		CONNECT_ONE_SHOT,
	)
	_apply_effect_chain(host, category, str(p_name))
	return player


func _prepare_playback(
	p_host: Object,
	p_name: StringName,
	p_descriptor: Dictionary,
	p_category: String,
	p_params: Dictionary
) -> Dictionary:
	var decision: Dictionary = evaluate_playback(p_name, p_category, p_params)
	if not bool(decision.get("allow", true)):
		return {"ok": false, "reason": decision.get("reason", "")}
	var priority: int = int(decision.get("priority", 0))
	if _playback != null:
		var max_voices: int = int(p_host.get("max_simultaneous_sounds"))
		var stats: Dictionary = p_host.call("get_pool_stats") as Dictionary
		var active_voices: int = int(stats.get("active", 0)) + int(stats.get("active_2d", 0))
		if max_voices > 0 and active_voices >= max_voices:
			var victim: Dictionary = _playback.lowest_priority_record()
			if victim.is_empty() or int(victim.get("priority", 0)) >= priority:
				return {"ok": false, "reason": "voice_capacity"}
			_playback.stop_record(victim, p_host)
	var max_playback: int = int(p_descriptor.get("max_playback", -1))
	if max_playback > 0 and int(_active_playbacks.get(p_name, 0)) >= max_playback:
		return {"ok": false, "reason": "max_playback"}
	return {"ok": true, "priority": priority, "duck": decision.get("duck", {})}


func _apply_spatial(
	p_player: Node, p_name: StringName, p_category: String, p_descriptor: Dictionary
) -> void:
	if p_player == null:
		return
	if (
		_spatial == null
		and (
			_registry == null
			or _registry.providers(XedatsExtensionRegistry.KIND_SPATIAL_POLICY).is_empty()
		)
	):
		return
	var context: Dictionary = {
		"player": p_player,
		"position": p_player.get("global_position"),
		"event": p_name,
		"category": p_category,
		"material": str(p_descriptor.get("material", "")),
		"room": str(p_descriptor.get("room", "")),
		"portal": str(p_descriptor.get("portal", "")),
	}
	var values: Dictionary = XedatsSpatialPolicy.resolve_values(_registry, _spatial, context)
	XedatsSpatialPolicy.apply_values(p_player, values)


func _make_player(
	p_host: Object, p_descriptor: Dictionary, p_category: String, p_position: Vector3
) -> Node:
	var player: Node = null
	if bool(p_descriptor.get("is_3d", true)):
		player = p_host.call("create_player_3d", p_position) as Node
	else:
		player = p_host.call("create_player_2d", Vector2(p_position.x, p_position.y)) as Node
	if player == null:
		return null
	player.audio_category = p_category
	player.call("route_to_audio_category", p_category)
	return player


## Evaluates the playback policy and any provider override without playing.
func evaluate_playback(
	p_name: StringName, p_category: String, p_context: Dictionary = {}
) -> Dictionary:
	var decision: Dictionary = {
		"allow": true,
		"reason": "",
		"priority": 0,
		"duck": {},
	}
	if _playback != null:
		decision = _playback.evaluate(p_name, p_category, p_context)
	if _registry != null:
		var override: Variant = (
			_registry
			. resolve(
				XedatsExtensionRegistry.KIND_PLAYBACK_POLICY,
				{"event": str(p_name), "category": p_category, "context": p_context},
			)
		)
		if override is Dictionary:
			var data: Dictionary = override
			for key: String in ["allow", "reason", "priority", "duck"]:
				if data.has(key):
					decision[key] = data[key]
	return decision


func _has_stream_providers() -> bool:
	return (
		_registry != null
		and not _registry.providers(XedatsExtensionRegistry.KIND_STREAM_RESOLVER).is_empty()
	)


func _on_player_finished(p_name: StringName, p_player: Node) -> void:
	_active_playbacks[p_name] = maxi(0, int(_active_playbacks.get(p_name, 1)) - 1)
	if _playback != null:
		_playback.on_player_finished(p_player)


func _resolve_route(p_category: String, p_event: String) -> String:
	if _registry == null:
		return p_category
	var route: Variant = (
		_registry
		. resolve(
			XedatsExtensionRegistry.KIND_ROUTE_POLICY,
			{"category": p_category, "requested_bus": "", "event": p_event},
		)
	)
	if route is Dictionary:
		var bus_name: String = str((route as Dictionary).get("bus", "")).strip_edges()
		if not bus_name.is_empty():
			return bus_name
	if _profile != null:
		return _profile.resolve_category(p_category)
	return p_category


func _apply_effect_chain(p_host: Object, p_bus: String, p_event: String) -> void:
	if _registry == null or _applied_effect_buses.has(p_bus):
		return
	if not p_host.has_method("apply_effect_chain_to_bus"):
		return
	var chain: Variant = (
		_registry
		. resolve(
			XedatsExtensionRegistry.KIND_EFFECT_CHAIN_POLICY,
			{"bus": p_bus, "event": p_event},
		)
	)
	if not (chain is EffectChain):
		return
	if bool(p_host.call("apply_effect_chain_to_bus", p_bus, chain, true)):
		_applied_effect_buses.append(p_bus)


func _build_container(p_name: StringName, p_record: Dictionary) -> AudioArrayContainer:
	var container_value: Variant = p_record.get("container", "")
	if container_value is AudioArrayContainer:
		return _wrap_container(p_name, container_value as AudioArrayContainer)
	var container_path: String = str(container_value).strip_edges()
	if not container_path.is_empty():
		return _wrap_container(p_name, load(container_path) as AudioArrayContainer)
	var streams_raw: Variant = p_record.get("streams", [])
	if not (streams_raw is Array):
		return null
	var streams: Array[AudioStream] = []
	for stream_path: Variant in streams_raw:
		var path: String = str(stream_path)
		if path.is_empty():
			continue
		var stream: AudioStream = load(path) as AudioStream
		if stream != null:
			streams.append(stream)
	if streams.is_empty():
		return null
	var container: AudioArrayContainer = AudioArrayContainer.new()
	container.container_name = str(p_name)
	container.StreamContainer = streams
	container.playback_mode = _playback_mode(str(p_record.get("playback_mode", "sequential")))
	container.loop = bool(p_record.get("loop", false))
	container.volume_variation = XedatsDataCatalog.to_vector2(
		p_record.get("volume_variation", [0.8, 1.2]), Vector2(0.8, 1.2)
	)
	container.pitch_variation = XedatsDataCatalog.to_vector2(
		p_record.get("pitch_variation", [0.9, 1.1]), Vector2(0.9, 1.1)
	)
	return _wrap_container(p_name, container)


func _wrap_container(p_name: StringName, p_container: AudioArrayContainer) -> AudioArrayContainer:
	if p_container == null:
		return null
	if (
		_registry == null
		or _registry.providers(XedatsExtensionRegistry.KIND_STREAM_RESOLVER).is_empty()
	):
		return p_container
	if p_container is XedatsProviderContainer:
		return p_container
	var wrapper: XedatsProviderContainer = XedatsProviderContainer.new()
	wrapper.registry = _registry
	wrapper.event_name = p_name
	wrapper.base_container = p_container
	wrapper.container_name = p_container.container_name
	wrapper.StreamContainer = p_container.StreamContainer
	wrapper.playback_mode = p_container.playback_mode
	wrapper.loop = p_container.loop
	wrapper.volume_variation = p_container.volume_variation
	wrapper.pitch_variation = p_container.pitch_variation
	return wrapper


func _playback_mode(p_mode: String) -> int:
	match p_mode.to_lower():
		"random":
			return AudioArrayContainer.PlaybackMode.RANDOM
		"random_no_repeat":
			return AudioArrayContainer.PlaybackMode.RANDOM_NO_REPEAT
		_:
			return AudioArrayContainer.PlaybackMode.SEQUENTIAL


func _dictionary_or_empty(p_value: Variant) -> Dictionary:
	if p_value is Dictionary:
		return (p_value as Dictionary).duplicate(true)
	return {}
