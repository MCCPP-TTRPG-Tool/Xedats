class_name XedatsExtDoctor
extends RefCounted

## Headless validator for a project-owned Xedats overlay.
##
## The doctor reads data only. It does not install providers, register events, or
## touch the live Xedats runtime.


## Validates [param p_root]. Returns [code]{"ok", "errors", "warnings", "summary"}[/code].
static func validate(p_root: String) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var summary: Dictionary = {
		"events": 0,
		"cues": 0,
		"packs": 0,
		"extensions": 0,
		"music_layers": 0,
		"dialogue_lines": 0,
	}
	var root: String = p_root.strip_edges().trim_suffix("/")
	if root.is_empty():
		errors.append("Overlay root is empty.")
		return _report(errors, warnings, summary)
	var descriptor_result: Dictionary = XedatsDataCatalog.load_json(root + "/xedats_ext.json")
	if not descriptor_result["ok"]:
		errors.append(descriptor_result["message"])
		return _report(errors, warnings, summary)
	var descriptor: Dictionary = descriptor_result["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(descriptor)
	if not schema_check["ok"]:
		errors.append(schema_check["message"])
		return _report(errors, warnings, summary)

	var profile: XedatsProjectProfile = XedatsProjectProfile.new()
	var profile_path: String = root + "/profile.json"
	if FileAccess.file_exists(profile_path):
		var profile_result: Dictionary = XedatsProjectProfile.load_from(profile_path)
		if not profile_result["ok"]:
			errors.append(profile_result["message"])
		else:
			profile = profile_result["profile"] as XedatsProjectProfile

	var events: XedatsEventCatalog = XedatsEventCatalog.new()
	var events_path: String = root + "/events.json"
	if FileAccess.file_exists(events_path):
		var events_result: Dictionary = events.load_from(events_path, profile, "overlay")
		for failure: Variant in events_result.get("failed", []):
			errors.append(str(failure))
	var cues: XedatsCueCatalog = XedatsCueCatalog.new()
	var cues_path: String = root + "/cues.json"
	if FileAccess.file_exists(cues_path):
		var cues_result: Dictionary = cues.load_from(cues_path, "overlay")
		for failure: Variant in cues_result.get("failed", []):
			errors.append(str(failure))

	var packs_raw: Variant = descriptor.get("packs", [])
	if packs_raw is Array:
		for pack_root_variant: Variant in packs_raw:
			var pack_root: String = str(pack_root_variant).strip_edges()
			var pack_result: Dictionary = XedatsExtBoot._load_pack(pack_root, profile, events, cues)
			if not pack_result["ok"]:
				errors.append(pack_result["message"])
				continue
			summary["packs"] = int(summary["packs"]) + 1

	_validate_extensions(descriptor, errors, summary)
	_validate_playback(root, errors)
	_validate_spatial(root, errors)
	_validate_scheduler(root, errors)
	var music: XedatsAdaptiveMusicRuntime = _load_music(root, errors)
	if music != null:
		summary["music_layers"] = music.layers.size()
		for layer_variant: Variant in music.layers:
			var layer: Dictionary = (
				music.layers[layer_variant] if music.layers[layer_variant] is Dictionary else {}
			)
			var event_name: StringName = StringName(layer.get("event", ""))
			if event_name != &"" and not events.has(event_name):
				warnings.append("Music layer event not in data catalog: %s" % event_name)
		music.free()
	var dialogue: XedatsDialogueRuntime = _load_dialogue(root, errors)
	if dialogue != null:
		summary["dialogue_lines"] = dialogue.lines.size()
		for line_variant: Variant in dialogue.lines:
			var line: Dictionary = (
				dialogue.lines[line_variant] if dialogue.lines[line_variant] is Dictionary else {}
			)
			var event_name: StringName = StringName(line.get("event", ""))
			if event_name != &"" and not events.has(event_name):
				warnings.append("Dialogue event not in data catalog: %s" % event_name)
		dialogue.free()

	for cue_variant: Variant in cues.cues():
		var cue: Dictionary = (
			cues.cues()[cue_variant] if cues.cues()[cue_variant] is Dictionary else {}
		)
		var event_name: StringName = StringName(cue.get("event", ""))
		if event_name != &"" and not events.has(event_name):
			warnings.append("Cue '%s' targets an event not in the data catalog." % cue_variant)
	summary["events"] = events.events().size()
	summary["cues"] = cues.cues().size()
	return _report(errors, warnings, summary)


static func _validate_extensions(
	p_descriptor: Dictionary, p_errors: Array[String], p_summary: Dictionary
) -> void:
	var extensions_raw: Variant = p_descriptor.get("extensions", [])
	if not (extensions_raw is Array):
		p_errors.append("extensions must be an array.")
		return
	var registry: XedatsExtensionRegistry = XedatsExtensionRegistry.new()
	for extension_variant: Variant in extensions_raw:
		if not (extension_variant is Dictionary):
			p_errors.append("Invalid extension descriptor.")
			continue
		var result: Dictionary = registry.register(extension_variant as Dictionary)
		if not result["ok"]:
			p_errors.append(result["message"])
			continue
		p_summary["extensions"] = int(p_summary["extensions"]) + 1


static func _validate_playback(p_root: String, p_errors: Array[String]) -> void:
	var path: String = p_root + "/playback.json"
	if not FileAccess.file_exists(path):
		return
	var result: Dictionary = XedatsPlaybackPolicy.load_from(path)
	if not result["ok"]:
		p_errors.append(result["message"])


static func _validate_spatial(p_root: String, p_errors: Array[String]) -> void:
	var path: String = p_root + "/spatial.json"
	if not FileAccess.file_exists(path):
		return
	var result: Dictionary = XedatsSpatialPolicy.load_from(path)
	if not result["ok"]:
		p_errors.append(result["message"])


static func _validate_scheduler(p_root: String, p_errors: Array[String]) -> void:
	var path: String = p_root + "/scheduler.json"
	if not FileAccess.file_exists(path):
		return
	var result: Dictionary = XedatsSchedulerRuntime.load_from(path)
	if not result["ok"]:
		p_errors.append(result["message"])


static func _load_music(p_root: String, p_errors: Array[String]) -> XedatsAdaptiveMusicRuntime:
	var path: String = p_root + "/music.json"
	if not FileAccess.file_exists(path):
		return null
	var music: XedatsAdaptiveMusicRuntime = XedatsAdaptiveMusicRuntime.new()
	var result: Dictionary = music.load_from(path)
	if not result["ok"]:
		p_errors.append(result["message"])
		music.free()
		return null
	return music


static func _load_dialogue(p_root: String, p_errors: Array[String]) -> XedatsDialogueRuntime:
	var path: String = p_root + "/dialogue.json"
	if not FileAccess.file_exists(path):
		return null
	var dialogue: XedatsDialogueRuntime = XedatsDialogueRuntime.new()
	var result: Dictionary = dialogue.load_from(path)
	if not result["ok"]:
		p_errors.append(result["message"])
		dialogue.free()
		return null
	return dialogue


static func _report(
	p_errors: Array[String], p_warnings: Array[String], p_summary: Dictionary
) -> Dictionary:
	return {
		"ok": p_errors.is_empty(),
		"errors": p_errors,
		"warnings": p_warnings,
		"summary": p_summary,
	}
