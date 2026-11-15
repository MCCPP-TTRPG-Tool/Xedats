extends Node

## Headless tests for the built-in Xebug provider adapter.
##
## Run from a project containing [code]addons/xedats[/code] only (no Xebug):
## [codeblock]
## godot --headless --editor --path <project> --quit
## godot --headless --path <project> \
##   res://addons/xedats/Tests_Xebug/xedats_xebug_provider_test.tscn
## [/codeblock]
##
## Import the project once with [code]--headless --editor --quit[/code] first so
## the global script-class cache contains [code]XedatsSingleton[/code].

## Commands the provider is required to expose.
const EXPECTED_COMMANDS: PackedStringArray = [
	"xedats.status",
	"xedats.buses",
	"xedats.events",
	"xedats.players",
	"xedats.player.inspect",
	"xedats.player.route",
	"xedats.player.category",
	"xedats.category.mute",
	"xedats.category.unmute",
	"xedats.category.toggle",
	"xedats.volume",
	"xedats.state.save",
	"xedats.state.load",
	"xedats.state.reset",
	"xedats.trigger",
]

var _passed: int = 0
var _failures: PackedStringArray = PackedStringArray()


## Mock host console implementing the Xebug command surface used by the provider.
class MockConsole:
	extends Node

	var commands: Dictionary[String, Dictionary] = {}
	var aliases: Dictionary[String, String] = {}
	var permissions: Dictionary[String, String] = {}


	func register_command(command_name: String, handler: Callable, help_text: String = "", usage_text: String = "", provider_name: String = "") -> bool:
		var normalized: String = command_name.strip_edges().to_lower()
		if normalized.is_empty() or not handler.is_valid():
			return false
		commands[normalized] = {
			"handler": handler,
			"help": help_text,
			"usage": usage_text,
			"provider": provider_name,
		}
		return true


	func unregister_command(command_name: String) -> bool:
		var normalized: String = command_name.strip_edges().to_lower()
		if not commands.has(normalized):
			return false
		commands.erase(normalized)
		return true


	func has_command(command_name: String) -> bool:
		return commands.has(command_name.strip_edges().to_lower())


	func register_alias(alias_name: String, target_command: String) -> void:
		var normalized_alias: String = alias_name.strip_edges().to_lower()
		var normalized_target: String = target_command.strip_edges().to_lower()
		if not normalized_alias.is_empty() and not normalized_target.is_empty():
			aliases[normalized_alias] = normalized_target


	func unregister_alias(alias_name: String) -> void:
		aliases.erase(alias_name.strip_edges().to_lower())


	func set_command_permission(command_name: String, level: String) -> void:
		permissions[command_name.strip_edges().to_lower()] = level.strip_edges().to_lower()


	func get_command_metadata(command_name: String) -> Dictionary:
		var normalized: String = command_name.strip_edges().to_lower()
		if not commands.has(normalized):
			return {}
		var entry: Dictionary = commands[normalized]
		return {
			"command": normalized,
			"help": String(entry.get("help", "")),
			"usage": String(entry.get("usage", "")),
			"provider": String(entry.get("provider", "")),
		}


	func execute_command(command_name: String, args: PackedStringArray = PackedStringArray()) -> Dictionary:
		var normalized: String = command_name.strip_edges().to_lower()
		if not commands.has(normalized):
			return {"ok": false, "command": normalized, "message": "Unknown command."}
		var entry: Dictionary = commands[normalized]
		var handler: Callable = entry.get("handler", Callable())
		if not handler.is_valid():
			return {"ok": false, "command": normalized, "message": "Invalid handler."}
		var result: Variant = handler.call(args)
		if result is Dictionary:
			return result
		return {"ok": true, "command": normalized, "message": "OK", "result": result}


func _ready() -> void:
	get_tree().process_frame.connect(_run_tests, CONNECT_ONE_SHOT)


func _run_tests() -> void:
	print("=== Xedats Xebug Provider Tests ===")
	var provider: XedatsXebugProvider = XedatsXebugProvider.new()
	var console: MockConsole = MockConsole.new()
	console.name = "MockXebugConsole"
	add_child(console)

	_check(provider.is_available(), "is_available() reports Xedats present")

	provider.register(console)
	_check(console.commands.size() == EXPECTED_COMMANDS.size(), "registered command count is %d (got %d)" % [EXPECTED_COMMANDS.size(), console.commands.size()])

	for command_name: String in EXPECTED_COMMANDS:
		_check(console.has_command(command_name), "registered %s" % command_name)
		var metadata: Dictionary = console.get_command_metadata(command_name)
		_check(String(metadata.get("provider", "")) == "Xedats", "%s provider metadata is Xedats" % command_name)
		_check(not String(metadata.get("help", "")).is_empty(), "%s has help text" % command_name)
		_check(not String(metadata.get("usage", "")).is_empty(), "%s has usage text" % command_name)

	_check(String(console.aliases.get("xedats.info", "")) == "xedats.status", "xedats.info aliases xedats.status")
	_check(String(console.permissions.get("xedats.state.reset", "")) == "destructive", "xedats.state.reset is destructive")
	_check(String(console.permissions.get("xedats.trigger", "")) == "risky", "xedats.trigger is risky")

	_check_command_result(console, "xedats.status", PackedStringArray())
	_check_command_result(console, "xedats.buses", PackedStringArray())
	_check_command_result(console, "xedats.events", PackedStringArray())
	_check_command_result(console, "xedats.players", PackedStringArray())
	_check_command_result(console, "xedats.volume", PackedStringArray(["Master"]))
	_check_command_result(console, "xedats.buses", PackedStringArray(["Master"]))

	var usage_result: Dictionary = console.execute_command("xedats.player.route", PackedStringArray())
	_check(not bool(usage_result.get("ok", true)), "xedats.player.route without args fails")
	_check(String(usage_result.get("message", "")).begins_with("Usage:"), "xedats.player.route reports usage")

	provider.shutdown()
	for command_name: String in EXPECTED_COMMANDS:
		_check(not console.has_command(command_name), "shutdown removed %s" % command_name)
	_check(not console.aliases.has("xedats.info"), "shutdown removed xedats.info alias")

	provider.shutdown()
	_check(true, "shutdown is idempotent")

	console.queue_free()
	print("=== Results: %d passed, %d failed ===" % [_passed, _failures.size()])
	if not _failures.is_empty():
		for failure: String in _failures:
			printerr("  FAIL: %s" % failure)
		get_tree().quit(1)
		return
	get_tree().quit(0)


## Executes a command and checks the standard result shape.
func _check_command_result(console: MockConsole, command_name: String, args: PackedStringArray) -> void:
	var result: Dictionary = console.execute_command(command_name, args)
	_check(bool(result.get("ok", false)), "%s succeeded: %s" % [command_name, String(result.get("message", ""))])
	_check(String(result.get("command", "")) == command_name, "%s result command key" % command_name)
	_check(result.has("message"), "%s result has message" % command_name)


## Records a pass or failure.
func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failures.append(message)
