class_name XedatsModuleLoader
extends RefCounted

## Central registry for optional Xedats subsystems.
## Use this to check whether a module is available before accessing it.
## This prevents hard compile-time dependencies on deletable subdirectories.
##
## Detection uses the project's global script-class cache and resource paths.
## [b]Never use [method ClassDB.class_exists] for GDScript [code]class_name[/code]
## types[/b]: those classes are not registered with [ClassDB].
##
## Usage:
## [codeblock]
## if XedatsModuleLoader.is_gltf_available():
##     var binding = XedatsGLTFAudioEmitterBinding.new()
## if XedatsModuleLoader.is_2d_available():
##     var player = xedats.create_player_2d(pos)
## [/codeblock]
##
## @module_gltf
## @module_2d
## @module_midi

## Runtime script paths used as a fallback when the global class cache is cold.
const PLAYER_2D_SCRIPT_PATH: String = "res://addons/xedats/Nodes/XedatsPlayer2D.gd"
const LISTENER_2D_SCRIPT_PATH: String = "res://addons/xedats/Nodes/XedatsListener2D.gd"
const GLTF_EXTENSION_SCRIPT_PATH: String = "res://addons/xedats/GLTF/xedats_gltf_document_extension.gd"
const GLTF_CONFIG_SCRIPT_PATH: String = "res://addons/xedats/GLTF/xedats_gltf_config.gd"
const MIDI_SEQUENCE_SCRIPT_PATH: String = "res://addons/xedats/MIDI/MidiSequence.gd"

static var _gltf_available: int = -1
static var _2d_available: int = -1
static var _midi_available: int = -1


## Returns true when the project's global script-class cache contains [param p_class].
##
## Use this for GDScript [code]class_name[/code] types. [ClassDB] only knows
## engine classes, so [method ClassDB.class_exists] is not a valid probe here.
static func has_global_class(p_class: String) -> bool:
	var normalized: String = p_class.strip_edges()
	if normalized.is_empty():
		return false
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if String(entry.get("class", "")) == normalized:
			return true
	return false


## Returns true when [param p_path] resolves to an existing resource.
##
## This is a location-dependent fallback for headless runs where the global
## class cache has not been populated yet.
static func has_script(p_path: String) -> bool:
	var normalized: String = p_path.strip_edges()
	if normalized.is_empty():
		return false
	return ResourceLoader.exists(normalized) or FileAccess.file_exists(normalized)


## Returns true when both the glTF extension and its configuration script exist.
##
## Positive results are cached. Negative results are re-checked so the editor
## plugin can retry after the script-class and resource caches settle.
static func is_gltf_available() -> bool:
	if _gltf_available == 1:
		return true
	var classes_available: bool = (
		has_global_class("GLTFDocumentExtensionXedatsAudio")
		and has_global_class("XedatsGLTFConfig")
	)
	var scripts_available: bool = (
		has_script(GLTF_EXTENSION_SCRIPT_PATH)
		and has_script(GLTF_CONFIG_SCRIPT_PATH)
	)
	var available: bool = classes_available or scripts_available
	if available:
		_gltf_available = 1
	return available


## Returns true when both the 2D player and 2D listener scripts exist.
##
## The 2D player statically references [XedatsListener2D], so the module is only
## considered available when both halves are present. Positive results are
## cached; negative results are re-checked.
static func is_2d_available() -> bool:
	if _2d_available == 1:
		return true
	var classes_available: bool = (
		has_global_class("XedatsPlayer2D")
		and has_global_class("XedatsListener2D")
	)
	var scripts_available: bool = (
		has_script(PLAYER_2D_SCRIPT_PATH)
		and has_script(LISTENER_2D_SCRIPT_PATH)
	)
	var available: bool = classes_available or scripts_available
	if available:
		_2d_available = 1
	return available


## Returns true when the MIDI foundation script exists.
##
## Positive results are cached; negative results are re-checked.
static func is_midi_available() -> bool:
	if _midi_available == 1:
		return true
	var classes_available: bool = has_global_class("MidiSequence")
	var scripts_available: bool = has_script(MIDI_SEQUENCE_SCRIPT_PATH)
	var available: bool = classes_available or scripts_available
	if available:
		_midi_available = 1
	return available
