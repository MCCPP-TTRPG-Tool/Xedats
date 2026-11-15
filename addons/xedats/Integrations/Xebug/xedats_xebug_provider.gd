class_name XedatsXebugProvider
extends RefCounted

## Optional Xebug provider adapter for Xedats.
##
## Xebug 1.1.0 discovers this script through
## [code]res://addons/xedats/xebug_provider.tres[/code] and calls
## [method is_available] and [method register].  The adapter deliberately avoids
## static [code]XebugConsole[/code]/[code]XebugModule[/code] types so the Xedats
## addon still parses and runs when Xebug is not installed.
##
## Activation is owned by Xebug: it only happens when a XebugConsole instance is
## created and its provider scan runs.  Xedats never instantiates Xebug itself.

## Provider label shown by Xebug's help/inspect/providers commands.
const PROVIDER_LABEL: String = "Xedats"
## Stable provider id advertised in the manifest.
const PROVIDER_ID: StringName = &"xedats"

## Runtime provider id exposed to Xebug's provider registry.  Xebug reads this
## property to resolve [code]get_provider("xedats")[/code].
var provider_id: StringName = PROVIDER_ID

## Live console object, or null before registration / after shutdown.
var _console: Object = null
## Command names registered successfully through the host console.
var _registered_commands: PackedStringArray = PackedStringArray()
## Alias names registered successfully through the host console.
var _registered_aliases: PackedStringArray = PackedStringArray()


## Returns true when the Xedats runtime class is available.
##
## This reads the project's global script-class cache and never instantiates
## [XedatsSingleton].  It is a lightweight presence check, not a health check.
func is_available() -> bool:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if String(entry.get("class", "")) == "XedatsSingleton":
			return true
	return false


## Registers every Xedats command with the host console.
##
## [param console] Host console object exposing Xebug's register_command API.
## The parameter is typed as [Object] to avoid a compile-time Xebug dependency.
func register(console: Object) -> void:
	if console == null:
		return
	_console = console
	_register_command("xedats.status", "_cmd_status", "Audio system health, pools, buses, and events.", "xedats.status")
	_register_command("xedats.buses", "_cmd_buses", "Lists audio buses or inspects one bus.", "xedats.buses [bus]")
	_register_command("xedats.events", "_cmd_events", "Lists audio events or inspects one event.", "xedats.events [event]")
	_register_command("xedats.players", "_cmd_players", "Lists active 3D and 2D audio players.", "xedats.players")
	_register_command("xedats.player.inspect", "_cmd_player_inspect", "Inspects one active audio player.", "xedats.player.inspect <index|path|name>")
	_register_command("xedats.player.route", "_cmd_player_route", "Routes an active player to a bus.", "xedats.player.route <player> <bus>")
	_register_command("xedats.player.category", "_cmd_player_category", "Routes an active player through a category bus.", "xedats.player.category <player> <category>")
	_register_command("xedats.category.mute", "_cmd_category_mute", "Mutes an audio category.", "xedats.category.mute <category>")
	_register_command("xedats.category.unmute", "_cmd_category_unmute", "Unmutes an audio category.", "xedats.category.unmute <category>")
	_register_command("xedats.category.toggle", "_cmd_category_toggle", "Toggles an audio category mute.", "xedats.category.toggle <category>")
	_register_command("xedats.volume", "_cmd_volume", "Gets or sets a category volume.", "xedats.volume <category> [0..1]")
	_register_command("xedats.state.save", "_cmd_state_save", "Saves the current audio state.", "xedats.state.save")
	_register_command("xedats.state.load", "_cmd_state_load", "Loads the saved audio state.", "xedats.state.load")
	_register_command("xedats.state.reset", "_cmd_state_reset", "Resets audio state to defaults.", "xedats.state.reset --confirm")
	_register_command("xedats.trigger", "_cmd_trigger", "Triggers a registered audio event.", "xedats.trigger <event> [x y z]")

	if _console.has_method("register_alias"):
		_console.call("register_alias", "xedats.info", "xedats.status")
		_registered_aliases.append("xedats.info")
	if _console.has_method("set_command_permission"):
		_console.call("set_command_permission", "xedats.state.reset", "destructive")
		_console.call("set_command_permission", "xedats.trigger", "risky")


## Unregisters every command owned by this provider.
##
## Safe to call more than once; Xebug also calls this from its own teardown.
func shutdown() -> void:
	if _console == null:
		return
	if _console.has_method("unregister_command"):
		for command_name: String in _registered_commands:
			_console.call("unregister_command", command_name)
	if _console.has_method("unregister_alias"):
		for alias_name: String in _registered_aliases:
			_console.call("unregister_alias", alias_name)
	_registered_commands.clear()
	_registered_aliases.clear()
	_console = null


## Registers one command on the host console and tracks successful names.
func _register_command(command_name: String, handler_method: String, help_text: String, usage_text: String) -> void:
	if _console == null:
		return
	var registered: bool = bool(_console.call(
		"register_command",
		command_name,
		Callable(self, handler_method),
		help_text,
		usage_text,
		PROVIDER_LABEL
	))
	if registered:
		_registered_commands.append(command_name)


## Returns the Xedats singleton or null when the runtime is unavailable.
func _get_xedats() -> XedatsSingleton:
	return XedatsSingleton.instance()


## Builds the standard error payload.
func _error(command_name: String, message: String) -> Dictionary:
	return {
		"ok": false,
		"command": command_name,
		"message": message,
	}


## Builds a usage error payload.
func _usage_error(command_name: String, usage: String) -> Dictionary:
	return _error(command_name, "Usage: %s" % usage)


## Returns true when [param value] is a parseable float token.
func _is_float_token(value: String) -> bool:
	return value.strip_edges().is_valid_float()


## Collects active player routes into player dictionaries for display.
func _collect_player_rows(routes: Array[Dictionary], routes_2d: Array[Dictionary]) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index: int in range(routes.size()):
		var route: Dictionary = routes[index]
		rows.append({
			"index": index,
			"player_type": "3D",
			"name": String(route.get("player_name", "")),
			"path": String(route.get("player_path", "")),
			"category": String(route.get("category", "")),
			"bus": String(route.get("bus", "")),
			"playing": bool(route.get("playing", false)),
		})
	for index: int in range(routes_2d.size()):
		var route: Dictionary = routes_2d[index]
		rows.append({
			"index": index,
			"player_type": "2D",
			"name": String(route.get("player_name", "")),
			"path": String(route.get("player_path", "")),
			"category": String(route.get("category", "")),
			"bus": String(route.get("bus", "")),
			"playing": bool(route.get("playing", false)),
		})
	return rows


## Resolves an index, path, or name against the supplied route lists.
func _resolve_player(identifier: String, routes: Array[Dictionary], routes_2d: Array[Dictionary]) -> Dictionary:
	var trimmed: String = identifier.strip_edges()
	if trimmed.is_empty():
		return {"ok": false, "message": "Player identifier cannot be empty."}

	if trimmed.is_valid_int():
		var index: int = int(trimmed)
		var indexed: Dictionary = _resolve_indexed_player(index, routes)
		if bool(indexed.get("ok", false)):
			return indexed
		indexed = _resolve_indexed_player(index, routes_2d)
		if bool(indexed.get("ok", false)):
			return indexed
		return {"ok": false, "message": "Player index %d is out of range." % index}

	var by_path: Dictionary = _find_player_by_route_field(trimmed, routes, "player_path")
	if bool(by_path.get("ok", false)):
		return by_path
	by_path = _find_player_by_route_field(trimmed, routes_2d, "player_path")
	if bool(by_path.get("ok", false)):
		return by_path

	var by_name: Dictionary = _find_player_by_route_field(trimmed, routes, "player_name")
	if bool(by_name.get("ok", false)):
		return by_name
	by_name = _find_player_by_route_field(trimmed, routes_2d, "player_name")
	if bool(by_name.get("ok", false)):
		return by_name

	return {"ok": false, "message": "Player '%s' was not found." % trimmed}


## Resolves one indexed route into a live player node.
func _resolve_indexed_player(index: int, routes: Array[Dictionary]) -> Dictionary:
	if index < 0 or index >= routes.size():
		return {"ok": false, "message": "Index out of range."}
	var route: Dictionary = routes[index]
	var player: Node = _resolve_player_from_route(route)
	if player == null:
		return {"ok": false, "message": "Player node is no longer valid."}
	return {"ok": true, "player": player, "route": route, "index": index}


## Finds the first route whose field matches [param value].
func _find_player_by_route_field(value: String, routes: Array[Dictionary], field: String) -> Dictionary:
	for index: int in range(routes.size()):
		var route: Dictionary = routes[index]
		if String(route.get(field, "")) != value:
			continue
		var player: Node = _resolve_player_from_route(route)
		if player != null:
			return {"ok": true, "player": player, "route": route, "index": index}
	return {"ok": false, "message": "No matching player."}


## Resolves a route's [code]player_path[/code] to a live player node.
func _resolve_player_from_route(route: Dictionary) -> Node:
	var player_path: String = String(route.get("player_path", ""))
	if player_path.is_empty():
		return null
	var scene_tree: SceneTree = Engine.get_main_loop() as SceneTree
	if scene_tree == null or scene_tree.root == null:
		return null
	var node: Node = scene_tree.root.get_node_or_null(NodePath(player_path))
	if node is XedatsPlayer3D or node is XedatsPlayer2D:
		return node
	return null


## Returns the resource path of a player's stream, or an empty string.
func _stream_path(player: Node) -> String:
	var stream_value: Variant = player.get("stream")
	var stream: AudioStream = stream_value as AudioStream
	if stream == null:
		return ""
	return stream.resource_path


#region Commands

## Reports high-level system health, pool counts, bus count, and event count.
func _cmd_status(_args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.status", "XedatsSingleton is unavailable.")

	var health: Dictionary = xedats.get_system_health()
	var pools: Dictionary = xedats.get_pool_stats()
	var metrics: Dictionary = xedats.get_performance_metrics()
	var bus_info: Dictionary = xedats.get_bus_info()
	var event_system: AudioEventSystem = xedats.get_event_system()
	var event_count: int = 0
	if event_system != null:
		event_count = event_system.get_all_events().size()

	return {
		"ok": true,
		"command": "xedats.status",
		"message": "Xedats: %s | 3D %d/%d | 2D %d/%d | buses %d | events %d" % [
			String(health.get("status", "unknown")),
			int(pools.get("active", 0)),
			int(pools.get("total", 0)),
			int(pools.get("active_2d", 0)),
			int(pools.get("total_2d", 0)),
			bus_info.size(),
			event_count,
		],
		"health": health,
		"pools": pools,
		"metrics": metrics,
	}


## Lists every known bus, or details one named bus.
func _cmd_buses(args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.buses", "XedatsSingleton is unavailable.")

	var bus_info: Dictionary = xedats.get_bus_info()
	if args.is_empty():
		var names: Array[String] = []
		for bus_name_variant: Variant in bus_info.keys():
			names.append(String(bus_name_variant))
		names.sort()
		var buses: Array[Dictionary] = []
		for bus_name: String in names:
			var entry_variant: Variant = bus_info.get(bus_name, {})
			if entry_variant is Dictionary:
				var entry: Dictionary = entry_variant
				buses.append({
					"name": bus_name,
					"index": int(entry.get("index", -1)),
					"send": String(entry.get("send", "")),
					"effects": int(entry.get("effects", 0)),
					"builtin": bool(entry.get("builtin", false)),
					"effect_bus": bool(entry.get("effect_bus", false)),
				})
		return {
			"ok": true,
			"command": "xedats.buses",
			"message": "Audio buses: %d" % buses.size(),
			"buses": buses,
		}

	if args.size() > 1:
		return _usage_error("xedats.buses", "xedats.buses [bus]")

	var requested_bus: String = args[0].strip_edges()
	if not bus_info.has(requested_bus):
		return _error("xedats.buses", "Audio bus '%s' was not found." % requested_bus)
	var entry_variant: Variant = bus_info.get(requested_bus, {})
	if not (entry_variant is Dictionary):
		return _error("xedats.buses", "Audio bus '%s' has no metadata." % requested_bus)
	var entry: Dictionary = entry_variant
	return {
		"ok": true,
		"command": "xedats.buses",
		"message": "Bus '%s': index=%d, send=%s, effects=%d" % [
			requested_bus,
			int(entry.get("index", -1)),
			String(entry.get("send", "")),
			int(entry.get("effects", 0)),
		],
		"bus": {
			"name": requested_bus,
			"index": int(entry.get("index", -1)),
			"send": String(entry.get("send", "")),
			"effects": int(entry.get("effects", 0)),
			"builtin": bool(entry.get("builtin", false)),
			"effect_bus": bool(entry.get("effect_bus", false)),
		},
	}


## Lists registered events, or details one named event.
func _cmd_events(args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.events", "XedatsSingleton is unavailable.")
	var event_system: AudioEventSystem = xedats.get_event_system()
	if event_system == null:
		return _error("xedats.events", "AudioEventSystem is unavailable.")

	if args.is_empty():
		var event_names: Array[String] = event_system.get_all_events()
		event_names.sort()
		var stats: Dictionary = event_system.get_all_stats()
		return {
			"ok": true,
			"command": "xedats.events",
			"message": "Registered events: %d" % event_names.size(),
			"events": event_names,
			"stats": stats,
		}

	if args.size() > 1:
		return _usage_error("xedats.events", "xedats.events [event]")

	var event_name: String = args[0].strip_edges()
	var event_stats: Dictionary = event_system.get_event_stats(event_name)
	if event_stats.is_empty():
		return _error("xedats.events", "Audio event '%s' was not found." % event_name)
	return {
		"ok": true,
		"command": "xedats.events",
		"message": "Event '%s': %d playbacks, %d active." % [
			event_name,
			int(event_stats.get("total_playbacks", 0)),
			int(event_stats.get("current_active", 0)),
		],
		"event": event_name,
		"stats": event_stats,
	}


## Lists active 3D and 2D players.
func _cmd_players(_args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.players", "XedatsSingleton is unavailable.")

	var routes: Array[Dictionary] = xedats.get_active_player_bus_routes()
	var routes_2d: Array[Dictionary] = xedats.get_active_player_bus_routes_2d()
	var rows: Array[Dictionary] = _collect_player_rows(routes, routes_2d)
	return {
		"ok": true,
		"command": "xedats.players",
		"message": "Active players: 3D=%d, 2D=%d" % [routes.size(), routes_2d.size()],
		"players": rows,
		"routes": routes,
		"routes_2d": routes_2d,
	}


## Inspects one active player by index, scene path, or node name.
func _cmd_player_inspect(args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.player.inspect", "XedatsSingleton is unavailable.")
	if args.is_empty():
		return _usage_error("xedats.player.inspect", "xedats.player.inspect <index|path|name>")

	var routes: Array[Dictionary] = xedats.get_active_player_bus_routes()
	var routes_2d: Array[Dictionary] = xedats.get_active_player_bus_routes_2d()
	var resolved: Dictionary = _resolve_player(String(args[0]), routes, routes_2d)
	if not bool(resolved.get("ok", false)):
		return _error("xedats.player.inspect", String(resolved.get("message", "Player not found.")))

	var player: Node = resolved.get("player") as Node
	if player == null:
		return _error("xedats.player.inspect", "Resolved player is invalid.")
	var route: Dictionary = resolved.get("route", {})
	var player_name: String = String(player.name)
	var player_path: String = String(player.get_path()) if player.is_inside_tree() else ""

	return {
		"ok": true,
		"command": "xedats.player.inspect",
		"message": "Player '%s' inspected." % player_name,
		"player": {
			"name": player_name,
			"path": player_path,
			"player_type": String(route.get("player_type", "3D")),
			"category": String(route.get("category", String(player.get("audio_category")))),
			"bus": String(route.get("bus", String(player.get("bus")))),
			"playing": bool(player.get("playing")),
			"pitch_scale": float(player.get("pitch_scale")),
			"volume_db": float(player.get("volume_db")),
			"position": player.get("global_position"),
			"stream": _stream_path(player),
		},
		"route": route,
		"index": int(resolved.get("index", -1)),
	}


## Swaps one active player's output bus.
func _cmd_player_route(args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.player.route", "XedatsSingleton is unavailable.")
	if args.size() < 2:
		return _usage_error("xedats.player.route", "xedats.player.route <player> <bus>")

	var routes: Array[Dictionary] = xedats.get_active_player_bus_routes()
	var routes_2d: Array[Dictionary] = xedats.get_active_player_bus_routes_2d()
	var resolved: Dictionary = _resolve_player(String(args[0]), routes, routes_2d)
	if not bool(resolved.get("ok", false)):
		return _error("xedats.player.route", String(resolved.get("message", "Player not found.")))
	var player: Node = resolved.get("player") as Node
	if player == null:
		return _error("xedats.player.route", "Resolved player is invalid.")

	var requested_bus: String = String(args[1]).strip_edges()
	if requested_bus.is_empty():
		return _usage_error("xedats.player.route", "xedats.player.route <player> <bus>")
	var resolved_bus: String = xedats.swap_player_bus(player, requested_bus)
	return {
		"ok": true,
		"command": "xedats.player.route",
		"message": "Routed player '%s' to bus '%s'." % [String(player.name), resolved_bus],
		"player": String(player.name),
		"requested_bus": requested_bus,
		"resolved_bus": resolved_bus,
	}


## Routes one active player through a category bus.
func _cmd_player_category(args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.player.category", "XedatsSingleton is unavailable.")
	if args.size() < 2:
		return _usage_error("xedats.player.category", "xedats.player.category <player> <category>")

	var routes: Array[Dictionary] = xedats.get_active_player_bus_routes()
	var routes_2d: Array[Dictionary] = xedats.get_active_player_bus_routes_2d()
	var resolved: Dictionary = _resolve_player(String(args[0]), routes, routes_2d)
	if not bool(resolved.get("ok", false)):
		return _error("xedats.player.category", String(resolved.get("message", "Player not found.")))
	var player: Node = resolved.get("player") as Node
	if player == null:
		return _error("xedats.player.category", "Resolved player is invalid.")

	var category: String = String(args[1]).strip_edges()
	if category.is_empty():
		return _usage_error("xedats.player.category", "xedats.player.category <player> <category>")
	var resolved_bus: String = xedats.route_player_to_category(player, category)
	return {
		"ok": true,
		"command": "xedats.player.category",
		"message": "Player '%s' now uses category '%s' on bus '%s'." % [
			String(player.name),
			category,
			resolved_bus,
		],
		"player": String(player.name),
		"category": category,
		"resolved_bus": resolved_bus,
	}


## Mutes one audio category.
func _cmd_category_mute(args: PackedStringArray) -> Dictionary:
	return _set_category_mute_state("xedats.category.mute", args, true)


## Unmutes one audio category.
func _cmd_category_unmute(args: PackedStringArray) -> Dictionary:
	return _set_category_mute_state("xedats.category.unmute", args, false)


## Toggles one audio category mute.
func _cmd_category_toggle(args: PackedStringArray) -> Dictionary:
	if args.is_empty():
		return _usage_error("xedats.category.toggle", "xedats.category.toggle <category>")
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.category.toggle", "XedatsSingleton is unavailable.")
	var state_manager: AudioStateManager = xedats.get_state_manager()
	if state_manager == null:
		return _error("xedats.category.toggle", "AudioStateManager is unavailable.")

	var category: String = String(args[0]).strip_edges()
	if category.is_empty():
		return _usage_error("xedats.category.toggle", "xedats.category.toggle <category>")
	var muted: bool = state_manager.is_category_muted(category)
	if muted:
		state_manager.unmute_category(category)
	else:
		state_manager.mute_category(category)
	var muted_now: bool = state_manager.is_category_muted(category)
	return {
		"ok": true,
		"command": "xedats.category.toggle",
		"message": "Category '%s' is now %s." % [category, "muted" if muted_now else "unmuted"],
		"category": category,
		"muted": muted_now,
	}


## Shared mute/unmute implementation.
func _set_category_mute_state(command_name: String, args: PackedStringArray, muted: bool) -> Dictionary:
	if args.is_empty():
		return _usage_error(command_name, "%s <category>" % command_name)
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error(command_name, "XedatsSingleton is unavailable.")
	var state_manager: AudioStateManager = xedats.get_state_manager()
	if state_manager == null:
		return _error(command_name, "AudioStateManager is unavailable.")

	var category: String = String(args[0]).strip_edges()
	if category.is_empty():
		return _usage_error(command_name, "%s <category>" % command_name)
	if muted:
		state_manager.mute_category(category)
	else:
		state_manager.unmute_category(category)
	var muted_now: bool = state_manager.is_category_muted(category)
	return {
		"ok": true,
		"command": command_name,
		"message": "Category '%s' is now %s." % [category, "muted" if muted_now else "unmuted"],
		"category": category,
		"muted": muted_now,
	}


## Gets or sets a category's linear volume.
func _cmd_volume(args: PackedStringArray) -> Dictionary:
	if args.is_empty():
		return _usage_error("xedats.volume", "xedats.volume <category> [0..1]")
	if args.size() > 2:
		return _usage_error("xedats.volume", "xedats.volume <category> [0..1]")

	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.volume", "XedatsSingleton is unavailable.")
	var category: String = String(args[0]).strip_edges()
	if category.is_empty():
		return _usage_error("xedats.volume", "xedats.volume <category> [0..1]")

	var previous_volume: float = xedats.get_category_volume(category)
	if args.size() == 1:
		return {
			"ok": true,
			"command": "xedats.volume",
			"message": "Category '%s' volume: %.3f" % [category, previous_volume],
			"category": category,
			"volume": previous_volume,
		}

	var value_token: String = String(args[1]).strip_edges()
	if not _is_float_token(value_token):
		return _usage_error("xedats.volume", "xedats.volume <category> [0..1]")
	var requested_volume: float = value_token.to_float()
	xedats.set_category_volume(category, requested_volume)
	var current_volume: float = xedats.get_category_volume(category)
	return {
		"ok": true,
		"command": "xedats.volume",
		"message": "Category '%s' volume: %.3f -> %.3f" % [category, previous_volume, current_volume],
		"category": category,
		"previous_volume": previous_volume,
		"volume": current_volume,
	}


## Saves the current audio state.
func _cmd_state_save(_args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.state.save", "XedatsSingleton is unavailable.")
	var saved: bool = xedats.save_audio_state()
	if not saved:
		return _error("xedats.state.save", "Audio state could not be saved.")
	return {
		"ok": true,
		"command": "xedats.state.save",
		"message": "Audio state saved.",
	}


## Loads the saved audio state.
func _cmd_state_load(_args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.state.load", "XedatsSingleton is unavailable.")
	var loaded: bool = xedats.load_audio_state()
	if not loaded:
		return _error("xedats.state.load", "No saved audio state is available.")
	return {
		"ok": true,
		"command": "xedats.state.load",
		"message": "Audio state loaded.",
	}


## Resets audio state to defaults.
func _cmd_state_reset(_args: PackedStringArray) -> Dictionary:
	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.state.reset", "XedatsSingleton is unavailable.")
	var state_manager: AudioStateManager = xedats.get_state_manager()
	if state_manager == null:
		return _error("xedats.state.reset", "AudioStateManager is unavailable.")
	state_manager.reset_audio_state()
	return {
		"ok": true,
		"command": "xedats.state.reset",
		"message": "Audio state reset to defaults.",
	}


## Triggers a registered audio event at an optional world position.
func _cmd_trigger(args: PackedStringArray) -> Dictionary:
	if args.is_empty():
		return _usage_error("xedats.trigger", "xedats.trigger <event> [x y z]")
	if args.size() != 1 and args.size() != 4:
		return _usage_error("xedats.trigger", "xedats.trigger <event> [x y z]")

	var position: Vector3 = Vector3.ZERO
	if args.size() == 4:
		if not _is_float_token(String(args[1])) or not _is_float_token(String(args[2])) or not _is_float_token(String(args[3])):
			return _usage_error("xedats.trigger", "xedats.trigger <event> [x y z]")
		position = Vector3(
			String(args[1]).to_float(),
			String(args[2]).to_float(),
			String(args[3]).to_float()
		)

	var xedats: XedatsSingleton = _get_xedats()
	if xedats == null:
		return _error("xedats.trigger", "XedatsSingleton is unavailable.")
	var event_name: String = String(args[0]).strip_edges()
	if event_name.is_empty():
		return _usage_error("xedats.trigger", "xedats.trigger <event> [x y z]")

	var player: Node = xedats.trigger_audio_event(event_name, position)
	if player == null:
		return _error("xedats.trigger", "Event '%s' is not registered or could not be played." % event_name)
	return {
		"ok": true,
		"command": "xedats.trigger",
		"message": "Triggered event '%s'." % event_name,
		"event": event_name,
		"player": String(player.name),
		"position": position,
	}

#endregion
