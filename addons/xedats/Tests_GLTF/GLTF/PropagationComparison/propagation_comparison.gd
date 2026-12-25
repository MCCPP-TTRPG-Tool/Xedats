extends Node3D

const EVENT_NAME: String = "xedats.example.propagation_comparison"
const PortalDoor = preload("portal_door.gd")
const EMITTER_GAIN: float = 0.8
const CLOSED_PORTAL_GAIN: float = 0.35
const CAPTURE_TIMEOUT_MS: int = 3000
const SAMPLE_TOLERANCE: float = 0.0001

@onready var _door: PortalDoor = $Door
@onready var _emitter: Marker3D = $Emitter
@onready var _partition: Node3D = $Partition

var _audio: XedatsSingleton
var _events: AudioEventSystem
var _listener: XedatsListener3D
var _binding: XedatsGLTFAudioEmitterBinding
var _player: XedatsPlayer3D
var _owns_event: bool = false


func _ready() -> void:
	call_deferred("_run_comparison")


func _run_comparison() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	var output_path: String = "user://xedats-propagation-%d.json" % int(Time.get_unix_time_from_system() * 1000)
	if not arguments.is_empty():
		if arguments.size() != 2 or arguments[0] != "--output" or arguments[1].is_empty():
			await _finish("Usage after --: --output <new JSON file>")
			return
		output_path = arguments[1]
	if FileAccess.file_exists(output_path):
		await _finish("Choose a new output file: " + output_path)
		return

	_audio = XedatsSingleton.instance()
	if _audio == null:
		await _finish("Could not initialize the Xedats singleton.")
		return
	_listener = XedatsListener3D.new()
	_listener.name = "Listener"
	add_child(_listener)
	_audio.set_current_listener(_listener)
	_events = _audio.get_event_system()
	if _events == null or _events.get_event(EVENT_NAME) != null:
		await _finish("The comparison needs an available event name in Xedats.")
		return
	_owns_event = _events.register_event(EVENT_NAME, _silent_loop())
	if not _owns_event:
		await _finish("Could not register the comparison emitter.")
		return
	_events.event_triggered.connect(_on_event_triggered)
	_binding = XedatsGLTFAudioEmitterBinding.new()
	_binding.name = "EmitterBinding"
	_binding.configure({
		"event_name": EVENT_NAME,
		"category": "SFX",
		"gain": EMITTER_GAIN,
		"loop": true,
		"xedats_distance_policy": "texture",
		"xedats_dynamic_smoothing_mode": "linear",
		"xedats_dynamic_attack_seconds": 0.01,
		"xedats_dynamic_release_seconds": 0.01,
	})
	_emitter.add_child(_binding)
	_events.event_triggered.disconnect(_on_event_triggered)
	if _player == null or not _binding.bind_dynamic_portal_state_source(_door):
		await _finish("The comparison needs one Xedats player bound to the door.")
		return
	# The binding configures a loop by replacing the player's stream.
	_player.play()

	var samples: Array[Dictionary] = []
	var emitter_side: float = _partition.to_local(_emitter.global_position).x
	for marker: Marker3D in $ListenerPositions.get_children():
		_listener.global_position = marker.global_position
		# The doorway is the only connection between the two sides of the partition.
		var listener_side: float = _partition.to_local(marker.global_position).x
		var crosses_doorway: bool = emitter_side * listener_side < 0.0
		var closed_gain_scale: float = CLOSED_PORTAL_GAIN if crosses_doorway else 1.0
		if not _binding.set_dynamic_portal_closed_gain_scale(closed_gain_scale):
			await _finish("Could not set the portal gain for %s." % marker.name)
			return
		var opened: Dictionary = await _capture_sample(marker, true, crosses_doorway, 1.0)
		if opened.is_empty():
			await _finish("Timed out waiting for the open-door sample at %s." % marker.name)
			return
		var closed: Dictionary = await _capture_sample(marker, false, crosses_doorway, closed_gain_scale)
		if closed.is_empty():
			await _finish("Timed out waiting for the closed-door sample at %s." % marker.name)
			return
		var expected_closed_gain: float = float(opened.applied_gain_linear) * closed_gain_scale
		if not is_equal_approx(float(closed.applied_gain_linear), expected_closed_gain):
			await _finish("The applied closed-door gain did not match the portal scale at %s." % marker.name)
			return
		samples.append(opened)
		samples.append(closed)

	var report: Dictionary = {
		"schema_version": 1,
		"scene": "TwoRoomPropagationComparison",
		"emitter_position_m": _coordinates(_emitter.global_position),
		"emitter_gain_linear": EMITTER_GAIN,
		"closed_portal_gain_scale": CLOSED_PORTAL_GAIN,
		"samples": samples,
	}
	if FileAccess.file_exists(output_path):
		await _finish("Choose a new output file: " + output_path)
		return
	var output: FileAccess = FileAccess.open(output_path, FileAccess.WRITE)
	if output == null:
		await _finish("Could not open the export file: " + error_string(FileAccess.get_open_error()))
		return
	var written: bool = output.store_string(JSON.stringify(report, "\t") + "\n")
	output.close()
	if not written:
		await _finish("Could not write the export file: " + output_path)
		return
	print("Xedats propagation comparison wrote %d samples to %s" % [
		samples.size(), ProjectSettings.globalize_path(output_path)
	])
	await _finish()


func _capture_sample(
		marker: Marker3D, is_open: bool, crosses_doorway: bool, expected_portal_gain: float
) -> Dictionary:
	_door.set_open_state(is_open)
	var distance: float = _emitter.global_position.distance_to(marker.global_position)
	var openness: float = 1.0 if is_open else 0.0
	var deadline: int = Time.get_ticks_msec() + CAPTURE_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var snapshot: Dictionary = _binding.get_debug_snapshot()
		var record: Dictionary = snapshot.get("dynamic_record", {})
		if (
			snapshot.runtime_path != "xedats_event"
			or not snapshot.portal_adapter_bound
			or not is_equal_approx(float(snapshot.portal_bound_openness), openness)
			or not is_equal_approx(float(record.get("portal_openness", -1.0)), openness)
			or not is_equal_approx(float(record.get("portal_gain_scale", -1.0)), expected_portal_gain)
			or absf(float(record.get("last_distance", -1.0)) - distance) > SAMPLE_TOLERANCE
			or not record.get("has_player", false)
			or not is_instance_valid(_player)
			or not _player.playing
		):
			continue
		var applied_gain: float = _player.get_volume_linear_normalized()
		if absf(applied_gain - EMITTER_GAIN * float(record.target_gain_scale)) > SAMPLE_TOLERANCE:
			continue
		return {
			"listener": String(marker.name),
			"listener_position_m": _coordinates(marker.global_position),
			"listener_distance_m": distance,
			"door_state": "open" if is_open else "closed",
			"propagation_path": {
				"runtime_path": snapshot.runtime_path,
				"distance_policy": snapshot.payload.xedats_distance_policy,
				"portal_node": String(get_path_to(_door)),
				"crosses_doorway": crosses_doorway,
			},
			"portal_openness": record.portal_openness,
			"distance_gain_scale": record.last_gain_scale,
			"portal_gain_scale": record.portal_gain_scale,
			"applied_gain_linear": applied_gain,
			"applied_gain_db": _player.volume_db,
		}
	return {}


func _silent_loop() -> AudioArrayContainer:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	var silence := PackedByteArray()
	silence.resize(44100)
	stream.data = silence
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = stream.mix_rate
	var container := AudioArrayContainer.new()
	container.StreamContainer = [stream]
	container.loop = true
	container.volume_variation = Vector2.ONE
	container.pitch_variation = Vector2.ONE
	return container


func _coordinates(position: Vector3) -> Array[float]:
	return [position.x, position.y, position.z]


func _on_event_triggered(event_name: String, event_player: Node) -> void:
	if event_name == EVENT_NAME:
		_player = event_player as XedatsPlayer3D


func _finish(error: String = "") -> void:
	if not error.is_empty():
		push_error("Xedats propagation comparison: " + error)
	if is_instance_valid(_binding):
		_binding.queue_free()
	if is_instance_valid(_listener):
		_listener.queue_free()
	if is_instance_valid(_player):
		_audio.return_player_to_pool(_player)
	if _owns_event:
		_events.unregister_event(EVENT_NAME)
	if DisplayServer.get_name() == "headless":
		# Let the mixer release the silent playback before shutting down.
		await get_tree().create_timer(0.1).timeout
		get_tree().quit(0 if error.is_empty() else 1)
