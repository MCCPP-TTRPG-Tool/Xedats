class_name XedatsExtBoot
extends RefCounted

## Project-owned install point for the Xedats data overlay.
##
## The game boot calls [method install] once. The overlay loads profile, event,
## and cue catalogs, applies them through public Xedats methods, and stores the
## active instance for explicit teardown.

const DEFAULT_ROOT: String = "res://xedats_ext"

static var _active: XedatsExtBoot = null

var _host: Object = null
var _profile: XedatsProjectProfile = null
var _events: XedatsEventCatalog = null
var _cues: XedatsCueCatalog = null
var _registry: XedatsExtensionRegistry = null
var _playback: XedatsPlaybackPolicy = null
var _spatial: XedatsSpatialPolicy = null
var _spatial_runtime: XedatsSpatialRuntime = null
var _scheduler: XedatsSchedulerRuntime = null
var _music: XedatsAdaptiveMusicRuntime = null
var _dialogue: XedatsDialogueRuntime = null
var _packs: Array[Dictionary] = []
var _root: String = DEFAULT_ROOT


## Installs the overlay. Returns [code]{"ok", "message", "boot"}[/code].
static func install(p_root: String = DEFAULT_ROOT, p_host: Object = null) -> Dictionary:
	if _active != null:
		return {"ok": false, "message": "Xedats overlay is already installed.", "boot": _active}
	var root: String = p_root.strip_edges().trim_suffix("/")
	if root.is_empty():
		return {"ok": false, "message": "Overlay root is empty.", "boot": null}
	var descriptor_result: Dictionary = XedatsDataCatalog.load_json(root + "/xedats_ext.json")
	if not descriptor_result["ok"]:
		return {"ok": false, "message": descriptor_result["message"], "boot": null}
	var descriptor: Dictionary = descriptor_result["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(descriptor)
	if not schema_check["ok"]:
		return {"ok": false, "message": schema_check["message"], "boot": null}
	var version_check: Dictionary = _validate_version_range(descriptor)
	if not version_check["ok"]:
		return {"ok": false, "message": version_check["message"], "boot": null}

	var host: Object = p_host if p_host != null else XedatsSingleton.instance()
	if host == null:
		return {"ok": false, "message": "XedatsSingleton unavailable.", "boot": null}

	var profile: XedatsProjectProfile = XedatsProjectProfile.new()
	var profile_path: String = root + "/profile.json"
	if FileAccess.file_exists(profile_path):
		var profile_result: Dictionary = XedatsProjectProfile.load_from(profile_path)
		if not profile_result["ok"]:
			return {"ok": false, "message": profile_result["message"], "boot": null}
		profile = profile_result["profile"] as XedatsProjectProfile

	var events: XedatsEventCatalog = XedatsEventCatalog.new()
	var events_path: String = root + "/events.json"
	if FileAccess.file_exists(events_path):
		var events_result: Dictionary = events.load_from(events_path, profile)
		if not events_result["ok"]:
			return {"ok": false, "message": events_result["message"], "boot": null}

	var cues: XedatsCueCatalog = XedatsCueCatalog.new()
	var cues_path: String = root + "/cues.json"
	if FileAccess.file_exists(cues_path):
		var cues_result: Dictionary = cues.load_from(cues_path)
		if not cues_result["ok"]:
			return {"ok": false, "message": cues_result["message"], "boot": null}

	var packs: Array[Dictionary] = []
	var packs_raw: Variant = descriptor.get("packs", [])
	if packs_raw is Array:
		for pack_root_variant: Variant in packs_raw:
			var pack_root: String = str(pack_root_variant).strip_edges()
			var pack_result: Dictionary = _load_pack(pack_root, profile, events, cues)
			if not pack_result["ok"]:
				return {"ok": false, "message": pack_result["message"], "boot": null}
			packs.append(pack_result["pack"])

	var playback: XedatsPlaybackPolicy = null
	var playback_path: String = root + "/playback.json"
	if FileAccess.file_exists(playback_path):
		var playback_result: Dictionary = XedatsPlaybackPolicy.load_from(playback_path)
		if not playback_result["ok"]:
			return {"ok": false, "message": playback_result["message"], "boot": null}
		playback = playback_result["policy"] as XedatsPlaybackPolicy
		playback.bind(host)

	var spatial: XedatsSpatialPolicy = null
	var spatial_path: String = root + "/spatial.json"
	if FileAccess.file_exists(spatial_path):
		var spatial_result: Dictionary = XedatsSpatialPolicy.load_from(spatial_path)
		if not spatial_result["ok"]:
			return {"ok": false, "message": spatial_result["message"], "boot": null}
		spatial = spatial_result["policy"] as XedatsSpatialPolicy

	var scheduler_bpm: float = 120.0
	var scheduler_beats_per_bar: int = 4
	var scheduler_requested: bool = false
	var scheduler_path: String = root + "/scheduler.json"
	if FileAccess.file_exists(scheduler_path):
		var scheduler_result: Dictionary = XedatsSchedulerRuntime.load_from(scheduler_path)
		if not scheduler_result["ok"]:
			return {"ok": false, "message": scheduler_result["message"], "boot": null}
		scheduler_bpm = float(scheduler_result["bpm"])
		scheduler_beats_per_bar = int(scheduler_result["beats_per_bar"])
		scheduler_requested = true

	var music: XedatsAdaptiveMusicRuntime = null
	var music_path: String = root + "/music.json"
	if FileAccess.file_exists(music_path):
		music = XedatsAdaptiveMusicRuntime.new()
		var music_result: Dictionary = music.load_from(music_path)
		if not music_result["ok"]:
			music.free()
			return {"ok": false, "message": music_result["message"], "boot": null}
		scheduler_requested = true

	var dialogue: XedatsDialogueRuntime = null
	var dialogue_path: String = root + "/dialogue.json"
	if FileAccess.file_exists(dialogue_path):
		dialogue = XedatsDialogueRuntime.new()
		var dialogue_result: Dictionary = dialogue.load_from(dialogue_path)
		if not dialogue_result["ok"]:
			dialogue.free()
			return {"ok": false, "message": dialogue_result["message"], "boot": null}

	var apply_result: Dictionary = profile.apply(host)
	if not apply_result["ok"]:
		return {"ok": false, "message": apply_result["message"], "boot": null}

	var registry: XedatsExtensionRegistry = XedatsExtensionRegistry.new()
	var extensions_raw: Variant = descriptor.get("extensions", [])
	if extensions_raw is Array and not (extensions_raw as Array).is_empty():
		for extension: Variant in extensions_raw:
			if not (extension is Dictionary):
				profile.unapply(host)
				return {"ok": false, "message": "Invalid extension descriptor.", "boot": null}
			var registered: Dictionary = registry.register(extension as Dictionary)
			if not registered["ok"]:
				profile.unapply(host)
				return {"ok": false, "message": registered["message"], "boot": null}
	var wired: Dictionary = registry.wire(host)
	if not wired["ok"]:
		_uninstall(
			{
				"profile": profile,
				"events": events,
				"cues": cues,
				"registry": registry,
				"playback": playback,
				"runtime": null,
				"scheduler": null,
				"music": music,
				"dialogue": dialogue,
				"host": host,
			}
		)
		return {"ok": false, "message": wired["message"], "boot": null}

	var spatial_available: bool = (
		spatial != null
		or not registry.providers(XedatsExtensionRegistry.KIND_SPATIAL_POLICY).is_empty()
	)
	if spatial_available and playback == null:
		playback = XedatsPlaybackPolicy.new()
		playback.bind(host)
	events.set_registry(registry)
	events.set_playback_policy(playback)
	events.set_spatial_policy(spatial)
	var register_result: Dictionary = events.register_all(host)
	if not register_result["ok"]:
		_uninstall(
			{
				"profile": profile,
				"events": events,
				"cues": cues,
				"registry": registry,
				"playback": playback,
				"runtime": null,
				"scheduler": null,
				"music": music,
				"dialogue": dialogue,
				"host": host,
			}
		)
		return {"ok": false, "message": register_result["message"], "boot": null}
	cues.bind(host, events)

	var scheduler: XedatsSchedulerRuntime = null
	if scheduler_requested and host is Node:
		scheduler = XedatsSchedulerRuntime.new()
		scheduler.name = "XedatsSchedulerRuntime"
		scheduler.configure(scheduler_bpm, scheduler_beats_per_bar)
		(host as Node).add_child(scheduler)
	if music != null and host is Node and scheduler != null:
		music.name = "XedatsAdaptiveMusicRuntime"
		music.configure(host as XedatsSingleton, scheduler, events, playback)
		(host as Node).add_child(music)
	elif music != null:
		music.free()
		music = null
	if dialogue != null and host is Node:
		dialogue.name = "XedatsDialogueRuntime"
		dialogue.configure(host as XedatsSingleton, events, playback)
		(host as Node).add_child(dialogue)
	elif dialogue != null:
		dialogue.free()
		dialogue = null

	var runtime: XedatsSpatialRuntime = null
	if spatial_available and host is Node and playback != null:
		runtime = XedatsSpatialRuntime.new()
		runtime.name = "XedatsSpatialRuntime"
		runtime.configure(
			registry, playback, spatial, spatial.update_hz if spatial != null else 10.0
		)
		(host as Node).add_child(runtime)

	var boot: XedatsExtBoot = XedatsExtBoot.new()
	boot._host = host
	boot._profile = profile
	boot._events = events
	boot._cues = cues
	boot._registry = registry
	boot._playback = playback
	boot._spatial = spatial
	boot._spatial_runtime = runtime
	boot._scheduler = scheduler
	boot._music = music
	boot._dialogue = dialogue
	boot._packs = packs
	boot._root = root
	_active = boot
	return {
		"ok": true,
		"message": "Xedats overlay installed.",
		"boot": boot,
	}


## The active overlay, or null.
static func active() -> XedatsExtBoot:
	return _active


## Uninstalls the overlay and clears the active instance.
func uninstall() -> Dictionary:
	if _active != self:
		return {"ok": false, "message": "Overlay is not active."}
	_uninstall(
		{
			"profile": _profile,
			"events": _events,
			"cues": _cues,
			"registry": _registry,
			"playback": _playback,
			"runtime": _spatial_runtime,
			"scheduler": _scheduler,
			"music": _music,
			"dialogue": _dialogue,
			"host": _host,
		}
	)
	_active = null
	_host = null
	_profile = null
	_events = null
	_cues = null
	_registry = null
	_playback = null
	_spatial = null
	_spatial_runtime = null
	_scheduler = null
	_music = null
	_dialogue = null
	_packs.clear()
	return {"ok": true, "message": "Xedats overlay uninstalled."}


## The installed profile, or null.
func profile() -> XedatsProjectProfile:
	return _profile


## The installed event catalog, or null.
func events() -> XedatsEventCatalog:
	return _events


## The installed cue catalog, or null.
func cues() -> XedatsCueCatalog:
	return _cues


## The installed registry, or null.
func registry() -> XedatsExtensionRegistry:
	return _registry


## The installed playback policy, or null.
func playback() -> XedatsPlaybackPolicy:
	return _playback


## The installed spatial policy, or null.
func spatial() -> XedatsSpatialPolicy:
	return _spatial


## The installed spatial runtime, or null.
func spatial_runtime() -> XedatsSpatialRuntime:
	return _spatial_runtime


## The installed musical scheduler, or null.
func scheduler() -> XedatsSchedulerRuntime:
	return _scheduler


## The installed adaptive-music runtime, or null.
func music() -> XedatsAdaptiveMusicRuntime:
	return _music


## The installed dialogue runtime, or null.
func dialogue() -> XedatsDialogueRuntime:
	return _dialogue


## Installed data-pack metadata.
func packs() -> Array[Dictionary]:
	return _packs.duplicate(true)


## Reloads the overlay from its root. Stops active overlay playbacks first.
func reload() -> Dictionary:
	if _active != self:
		return {"ok": false, "message": "Overlay is not active."}
	var root: String = _root
	var host: Object = _host
	uninstall()
	return install(root, host)


## The overlay root used at install time.
func root() -> String:
	return _root


static func _uninstall(p_state: Dictionary) -> void:
	var runtime: XedatsSpatialRuntime = p_state.get("runtime", null) as XedatsSpatialRuntime
	var scheduler: XedatsSchedulerRuntime = p_state.get("scheduler", null) as XedatsSchedulerRuntime
	var music: XedatsAdaptiveMusicRuntime = p_state.get("music", null) as XedatsAdaptiveMusicRuntime
	var dialogue: XedatsDialogueRuntime = p_state.get("dialogue", null) as XedatsDialogueRuntime
	var playback: XedatsPlaybackPolicy = p_state.get("playback", null) as XedatsPlaybackPolicy
	var registry: XedatsExtensionRegistry = p_state.get("registry", null) as XedatsExtensionRegistry
	var events: XedatsEventCatalog = p_state.get("events", null) as XedatsEventCatalog
	var cues: XedatsCueCatalog = p_state.get("cues", null) as XedatsCueCatalog
	var profile: XedatsProjectProfile = p_state.get("profile", null) as XedatsProjectProfile
	var host: Object = p_state.get("host", null)
	if runtime != null and is_instance_valid(runtime):
		runtime.queue_free()
	if music != null and is_instance_valid(music):
		music.stop()
		music.queue_free()
	if dialogue != null and is_instance_valid(dialogue):
		dialogue.stop()
		dialogue.queue_free()
	if scheduler != null and is_instance_valid(scheduler):
		scheduler.clear()
		scheduler.queue_free()
	if registry != null:
		registry.unwire()
	if events != null:
		events.unregister_all()
	if cues != null:
		cues.unbind()
	if playback != null:
		playback.clear(host)
	if profile != null:
		profile.unapply(host)


static func _load_pack(
	p_pack_root: String,
	p_profile: XedatsProjectProfile,
	p_events: XedatsEventCatalog,
	p_cues: XedatsCueCatalog
) -> Dictionary:
	if not _safe_res_path(p_pack_root):
		return {"ok": false, "message": "Invalid pack path '%s'." % p_pack_root}
	var manifest_path: String = p_pack_root + "/pack.json"
	var manifest_result: Dictionary = XedatsDataCatalog.load_json(manifest_path)
	if not manifest_result["ok"]:
		return {"ok": false, "message": manifest_result["message"]}
	var manifest: Dictionary = manifest_result["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(manifest)
	if not schema_check["ok"]:
		return {"ok": false, "message": schema_check["message"]}
	var pack_id: String = str(manifest.get("id", "")).strip_edges()
	if pack_id.is_empty():
		return {"ok": false, "message": "Pack id is required: %s" % p_pack_root}
	var extensions_raw: Variant = manifest.get("extensions", [])
	if extensions_raw is Array and not (extensions_raw as Array).is_empty():
		return {"ok": false, "message": "Pack '%s' must be data-only." % pack_id}
	var providers_raw: Variant = manifest.get("providers", [])
	if providers_raw is Array and not (providers_raw as Array).is_empty():
		return {"ok": false, "message": "Pack '%s' must be data-only." % pack_id}
	var events_file: String = str(manifest.get("events", "events.json"))
	var cues_file: String = str(manifest.get("cues", "cues.json"))
	if not _safe_relative_path(events_file) or not _safe_relative_path(cues_file):
		return {"ok": false, "message": "Pack '%s' has an unsafe catalog path." % pack_id}
	var events_path: String = p_pack_root + "/" + events_file
	var cues_path: String = p_pack_root + "/" + cues_file
	if manifest.has("events") and not FileAccess.file_exists(events_path):
		return {"ok": false, "message": "Pack '%s' events file is missing." % pack_id}
	if manifest.has("cues") and not FileAccess.file_exists(cues_path):
		return {"ok": false, "message": "Pack '%s' cues file is missing." % pack_id}
	if FileAccess.file_exists(events_path):
		var events_result: Dictionary = p_events.load_from(events_path, p_profile, pack_id)
		if not events_result["ok"]:
			return {"ok": false, "message": events_result["message"]}
	if FileAccess.file_exists(cues_path):
		var cues_result: Dictionary = p_cues.load_from(cues_path, pack_id)
		if not cues_result["ok"]:
			return {"ok": false, "message": cues_result["message"]}
	return {
		"ok": true,
		"message": "",
		"pack":
		{
			"id": pack_id,
			"version": str(manifest.get("version", "")),
			"path": p_pack_root,
			"events": events_path if FileAccess.file_exists(events_path) else "",
			"cues": cues_path if FileAccess.file_exists(cues_path) else "",
		},
	}


static func _safe_res_path(p_path: String) -> bool:
	return p_path.begins_with("res://") and not p_path.contains("..") and not p_path.contains("\\")


static func _safe_relative_path(p_path: String) -> bool:
	return (
		not p_path.is_empty()
		and not p_path.begins_with("/")
		and not p_path.contains("..")
		and not p_path.contains("\\")
	)


static func _validate_version_range(p_descriptor: Dictionary) -> Dictionary:
	var version: String = _xedats_version()
	if version.is_empty():
		return {"ok": true, "message": ""}
	var minimum: String = str(p_descriptor.get("xedats_min_version", ""))
	var maximum: String = str(p_descriptor.get("xedats_max_version", ""))
	if not minimum.is_empty() and _compare_versions(version, minimum) < 0:
		return {
			"ok": false,
			"message": "Xedats %s is older than required %s." % [version, minimum],
		}
	if not maximum.is_empty() and _compare_versions(version, maximum) > 0:
		return {
			"ok": false,
			"message": "Xedats %s is newer than supported %s." % [version, maximum],
		}
	return {"ok": true, "message": ""}


static func _xedats_version() -> String:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load("res://addons/xedats/plugin.cfg") != OK:
		return ""
	return str(cfg.get_value("plugin", "version", ""))


static func _compare_versions(p_a: String, p_b: String) -> int:
	var parts_a: PackedStringArray = p_a.split(".")
	var parts_b: PackedStringArray = p_b.split(".")
	var count: int = maxi(parts_a.size(), parts_b.size())
	for index: int in range(count):
		var value_a: int = int(parts_a[index]) if index < parts_a.size() else 0
		var value_b: int = int(parts_b[index]) if index < parts_b.size() else 0
		if value_a != value_b:
			return 1 if value_a > value_b else -1
	return 0
