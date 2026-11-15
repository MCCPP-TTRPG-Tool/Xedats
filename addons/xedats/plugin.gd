@tool
extends EditorPlugin

var _inspector_plugin: EditorInspectorPlugin = null
var _midi_inspector_plugin: EditorInspectorPlugin = null
var _baking_dock: Control = null
var _midi_device_dock: Control = null
var _gltf_extension: GLTFDocumentExtension = null


func _enter_tree() -> void:
	call_deferred("_initialize_editor_features")


## Builds the editor integration after the script-class and resource caches settle.
func _initialize_editor_features() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_register_gltf_extension()
	_load_gltf_distance_band_inspector()
	_load_gltf_propagation_baking_panel()
	_load_midi_note_map_inspector()
	_load_midi_device_panel()


## Returns true when an addon script path is available.
func _script_exists(script_path: String) -> bool:
	return ResourceLoader.exists(script_path) or FileAccess.file_exists(script_path)


func _exit_tree() -> void:
	_unregister_gltf_extension()

	if _inspector_plugin != null:
		remove_inspector_plugin(_inspector_plugin)
		_inspector_plugin = null

	if _midi_inspector_plugin != null:
		remove_inspector_plugin(_midi_inspector_plugin)
		_midi_inspector_plugin = null

	if _baking_dock != null:
		remove_control_from_docks(_baking_dock)
		_baking_dock.queue_free()
		_baking_dock = null

	if _midi_device_dock != null:
		remove_control_from_bottom_panel(_midi_device_dock)
		_midi_device_dock.queue_free()
		_midi_device_dock = null


func _load_gltf_distance_band_inspector() -> void:
	if not XedatsModuleLoader.is_gltf_available():
		return
	var script_path: String = "res://addons/xedats/editor/distance_band_profile_inspector_plugin.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null:
		return
	_inspector_plugin = script.new() as EditorInspectorPlugin
	if _inspector_plugin != null:
		add_inspector_plugin(_inspector_plugin)


func _load_gltf_propagation_baking_panel() -> void:
	if not XedatsModuleLoader.is_gltf_available():
		return
	var script_path: String = "res://addons/xedats/editor/propagation_baking_panel.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null:
		return
	_baking_dock = script.new() as Control
	if _baking_dock != null:
		_baking_dock.name = "Propagation Baker"
		add_control_to_dock(DOCK_SLOT_RIGHT_UL, _baking_dock)


func _load_midi_note_map_inspector() -> void:
	if not XedatsModuleLoader.is_midi_available():
		return
	var script_path: String = "res://addons/xedats/editor/midi_note_map_inspector_plugin.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null:
		return
	_midi_inspector_plugin = script.new() as EditorInspectorPlugin
	if _midi_inspector_plugin != null:
		add_inspector_plugin(_midi_inspector_plugin)


func _load_midi_device_panel() -> void:
	if not XedatsModuleLoader.is_midi_available():
		return
	var script_path: String = "res://addons/xedats/editor/midi_device_panel.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null:
		return
	_midi_device_dock = script.new() as Control
	if _midi_device_dock != null:
		_midi_device_dock.name = "MIDI Manager"
		add_control_to_bottom_panel(_midi_device_dock, "MIDI Manager")


## Registers the optional glTF import extension with the editor session.
func _register_gltf_extension() -> void:
	if _gltf_extension != null:
		return
	if not XedatsModuleLoader.is_gltf_available():
		return
	var script_path: String = "res://addons/xedats/GLTF/xedats_gltf_document_extension.gd"
	if not _script_exists(script_path):
		return
	var script: Script = load(script_path) as Script
	if script == null or not script.can_instantiate():
		return
	var extension: GLTFDocumentExtension = script.new() as GLTFDocumentExtension
	if extension == null:
		return
	GLTFDocument.register_gltf_document_extension(extension)
	_gltf_extension = extension


## Unregisters the optional glTF import extension.
func _unregister_gltf_extension() -> void:
	if _gltf_extension == null:
		return
	GLTFDocument.unregister_gltf_document_extension(_gltf_extension)
	_gltf_extension = null
