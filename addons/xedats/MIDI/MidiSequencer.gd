class_name MidiSequencer
extends Node

## Consumes a [MidiSequence] and dispatches note events through [AudioEventSystem].
##
## Manages real-time playback with tempo control, looping, and per-note
## event resolution via [MidiNoteMap]. Supports pitch shifting and
## velocity-to-volume conversion.
##
## Usage:
## [codeblock]
## var seq: MidiSequencer = MidiSequencer.new()
## seq.sequence = preload("res://music/theme.mid")
## seq.note_map = preload("res://music/theme_map.tres")
## add_child(seq)
## seq.play()
## [/codeblock]

## The parsed MIDI sequence to play.
@export var sequence: MidiSequence

## Maps MIDI notes/programs to Xedats audio events.
@export var note_map: MidiNoteMap

## Playback tempo override in BPM. Set to 0 to use the sequence's embedded tempo.
@export var tempo_override: float = 0.0:
	set(value):
		if value == tempo_override:
			return
		tempo_override = value
		if sequence != null:
			_playhead_seconds = sequence.ticks_to_seconds(_current_tick, tempo_override)

## Whether playback loops after reaching the end.
@export var loop: bool = false

## Global volume multiplier applied to all dispatched events.
@export var volume_scale: float = 1.0

## Global pitch shift in semitones added to per-note pitch offsets.
@export var pitch_shift: int = 0

## Spatial position for dispatched 3D audio events.
@export var spatial_position: Vector3 = Vector3.ZERO

## Whether to dispatch through 2D players instead of 3D.
@export var is_2d: bool = false

## Spatial position for dispatched 2D audio events (used when [member is_2d] is true).
@export var spatial_position_2d: Vector2 = Vector2.ZERO

## Audio category for dispatched events.
@export var audio_category: String = "Music"

## Per-channel instrument resource overrides.
## Key = MIDI channel (int 0-15), Value = [MidiInstrumentResource].
## When set, notes on that channel resolve through the instrument resource
## instead of the flat [member note_map].
@export var channel_instruments: Dictionary = {}

## Whether the sequencer is currently playing.
var is_playing: bool = false

## Whether playback is paused.
var is_paused: bool = false

## Current playback position in ticks.
var current_tick: int:
	get:
		return _current_tick
	set(value):
		_current_tick = value
		if sequence != null:
			_playhead_seconds = sequence.ticks_to_seconds(value, tempo_override)

# Clock time stays fractional even when no MIDI tick elapses during a frame.
var _playhead_seconds: float = 0.0
var _current_tick: int = 0
const END_ROUNDOFF_SECONDS: float = 0.000000001

## Track-specific event indices. Key = track index, Value = current event index.
var _track_event_indices: Dictionary = {}

## Per-channel current program number.
var _channel_programs: Dictionary = {}

## Active note players and timing info.
## Key = (channel << 8 | note), Value = { player, start_tick, velocity, channel }.
var _active_notes: Dictionary = {}

## Tracks whether the sustain pedal (CC 64) is currently held.
var _sustain_active: bool = false

## Notes whose NOTE_OFF arrived while sustain was active.
## Key = (channel << 8 | note), Value = { off_tick, off_velocity, channel }.
## Processed when sustain pedal returns to 0.
var _sustained_notes: Dictionary = {}

## Signal emitted on each beat boundary.
signal beat(beat_number: int)

## Signal emitted on each bar boundary.
signal bar(bar_number: int)

## Signal emitted when playback reaches the end of the sequence.
signal playback_finished()

## Signal emitted when a note event is dispatched.
signal note_dispatched(note: int, velocity: int, channel: int)

## Signal emitted when a held note is released (NOTE_OFF or sustain release).
## Provides note, key-off velocity, channel, duration in ticks, and duration in seconds.
signal note_released(note: int, velocity: int, channel: int, duration_ticks: int, duration_seconds: float)


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	if not is_playing or is_paused:
		return
	if sequence == null or sequence.tracks.is_empty():
		stop()
		return

	var duration: float = get_duration_seconds()
	var target: float = _playhead_seconds + delta
	var end_roundoff: float = minf(END_ROUNDOFF_SECONDS, duration * 0.5)
	if target + end_roundoff >= duration:
		_advance_to_time(duration)
		if not is_playing:
			return
		if not loop or duration <= 0.0:
			stop()
			playback_finished.emit()
			return
		_release_active_notes()
		_reset_track_positions()
		# Resume inside the current loop even if the frame spans several cycles.
		target = fposmod(maxf(0.0, target - duration), duration)
		if duration - target <= end_roundoff:
			target = 0.0
	_advance_to_time(target)


func play() -> void:
	if sequence == null:
		push_warning("MidiSequencer: No sequence assigned.")
		return

	_release_active_notes()
	current_tick = 0
	_reset_track_positions()

	is_playing = true
	is_paused = false
	set_process(true)


func stop() -> void:
	is_playing = false
	is_paused = false
	set_process(false)
	_release_active_notes()


func pause() -> void:
	if not is_playing:
		return
	is_paused = true


func resume() -> void:
	if not is_playing:
		return
	is_paused = false


func seek_to_tick(tick: int) -> void:
	if sequence != null:
		var clamped_tick: int = clampi(tick, 0, sequence.duration_ticks)
		seek_to_seconds(sequence.ticks_to_seconds(clamped_tick, tempo_override))


func seek_to_seconds(seconds: float) -> void:
	if sequence == null:
		return
	_release_active_notes()
	_reset_track_positions()
	_advance_to_time(clampf(seconds, 0.0, get_duration_seconds()))


func get_current_time_seconds() -> float:
	return _playhead_seconds


func get_duration_seconds() -> float:
	if sequence == null:
		return 0.0
	return sequence.ticks_to_seconds(sequence.duration_ticks, tempo_override)


func _advance_to_time(seconds: float) -> void:
	_playhead_seconds = seconds
	_current_tick = clampi(sequence.seconds_to_ticks(seconds, tempo_override), 0, sequence.duration_ticks)
	_process_events_up_to(_current_tick)


func _process_events_up_to(target_tick: int) -> void:
	if note_map == null:
		return

	for track_idx: int in range(sequence.tracks.size()):
		var track: MidiSequence.MidiTrack = sequence.tracks[track_idx] as MidiSequence.MidiTrack
		var event_idx: int = _track_event_indices.get(track_idx, 0)

		while event_idx < track.events.size():
			var event: MidiSequence.MidiEvent = track.events[event_idx] as MidiSequence.MidiEvent
			if event.absolute_time > target_tick:
				break

			_dispatch_event(event, track_idx)
			event_idx += 1

		_track_event_indices[track_idx] = event_idx


func _dispatch_event(event: MidiSequence.MidiEvent, _track_idx: int) -> void:
	match event.event_type:
		MidiSequence.MidiEventType.NOTE_ON:
			_dispatch_note(event, true)
		MidiSequence.MidiEventType.NOTE_OFF:
			_dispatch_note(event, false)
		MidiSequence.MidiEventType.PROGRAM_CHANGE:
			_channel_programs[event.channel] = event.program
		MidiSequence.MidiEventType.CONTROL_CHANGE:
			_handle_control_change(event)


func _dispatch_note(event: MidiSequence.MidiEvent, is_on: bool) -> void:
	var note_key: int = (event.channel << 8) | event.note

	if is_on:
		_dispatch_note_on(event, note_key)
	else:
		_dispatch_note_off(event, note_key)


func _dispatch_note_on(event: MidiSequence.MidiEvent, note_key: int) -> void:
	var instrument: MidiInstrumentResource = channel_instruments.get(event.channel) as MidiInstrumentResource
	var event_name: String = ""
	var container: AudioArrayContainer = null
	var pitch_offset: float = 0.0
	var note_volume_scale: float = 1.0

	if instrument != null:
		var resolved: Dictionary = instrument.resolve(event.note, event.velocity)
		container = resolved.get("container") as AudioArrayContainer
		pitch_offset = float(resolved.get("pitch_offset", 0.0))
		note_volume_scale = float(resolved.get("volume_scale", 1.0))

		if container == null:
			return
	else:
		var program: int = _channel_programs.get(event.channel, 0)
		var resolved: Dictionary = note_map.resolve(event.note, event.channel, program)
		event_name = String(resolved.get("event", ""))
		container = resolved.get("container") as AudioArrayContainer
		pitch_offset = float(resolved.get("pitch_offset", 0.0))
		note_volume_scale = float(resolved.get("volume_scale", 1.0))

		if event_name.is_empty() and container == null:
			return

	var xedats: XedatsSingleton = XedatsSingleton.instance()
	if xedats == null:
		return

	var volume: float = clamp(float(event.velocity) / 127.0 * volume_scale * note_volume_scale, 0.0, 1.0)
	var pitch: float = _note_to_frequency(event.note) * pow(2.0, (pitch_offset + float(pitch_shift)) / 12.0)

	var player: Node = null
	if is_2d:
		if container != null:
			player = xedats.create_player_2d(spatial_position_2d)
			if player != null:
				player.play_random_from_container(container)
		elif not event_name.is_empty():
			var pos_3d: Vector3 = Vector3(spatial_position_2d.x, spatial_position_2d.y, 0.0)
			player = xedats.trigger_audio_event(event_name, pos_3d)
	else:
		if container != null:
			player = xedats.create_player_3d(spatial_position)
			if player != null:
				player.play_random_from_container(container)
		elif not event_name.is_empty():
			player = xedats.trigger_audio_event(event_name, spatial_position)

	if player != null:
		player.pitch_scale = pitch / _note_to_frequency(event.note)
		player.set_volume_linear_normalized(volume)
		if not audio_category.is_empty():
			player.route_to_audio_category(audio_category)

		var note_info: Dictionary = {
			"player": player,
			"start_tick": event.absolute_time,
			"velocity": event.velocity,
			"channel": event.channel,
		}
		_active_notes[note_key] = note_info
		note_dispatched.emit(event.note, event.velocity, event.channel)


func _dispatch_note_off(event: MidiSequence.MidiEvent, note_key: int) -> void:
	if _sustain_active:
		_sustained_notes[note_key] = {
			"off_tick": event.absolute_time,
			"off_velocity": event.velocity,
			"channel": event.channel,
		}
		return

	_release_note(note_key, event.velocity, event.absolute_time)


func _release_note(note_key: int, off_velocity: int, off_tick: int) -> void:
	if not _active_notes.has(note_key):
		return

	var note_info: Dictionary = _active_notes[note_key] as Dictionary
	var start_tick: int = int(note_info.get("start_tick", 0))
	var duration_ticks: int = maxi(0, off_tick - start_tick)
	var start_seconds: float = sequence.ticks_to_seconds(start_tick, tempo_override)
	var end_seconds: float = sequence.ticks_to_seconds(start_tick + duration_ticks, tempo_override)
	var duration_seconds: float = end_seconds - start_seconds

	var note_val: int = note_key & 0xFF
	var chan: int = int(note_info.get("channel", 0))

	note_released.emit(note_val, off_velocity, chan, duration_ticks, duration_seconds)
	_active_notes.erase(note_key)


func _handle_control_change(event: MidiSequence.MidiEvent) -> void:
	if event.controller == 64:
		var was_active: bool = _sustain_active
		_sustain_active = event.value >= 64

		if was_active and not _sustain_active:
			_release_sustained_notes()


func _release_sustained_notes() -> void:
	for note_key_variant: Variant in _sustained_notes.keys():
		var sustain_info: Dictionary = _sustained_notes[note_key_variant] as Dictionary
		var off_tick: int = int(sustain_info.get("off_tick", current_tick))
		var off_velocity: int = int(sustain_info.get("off_velocity", 0))
		_release_note(int(note_key_variant), off_velocity, off_tick)
	_sustained_notes.clear()


func get_note_duration(note: int, channel: int) -> float:
	var note_key: int = (channel << 8) | note
	if _active_notes.has(note_key):
		var note_info: Dictionary = _active_notes[note_key] as Dictionary
		var start_tick: int = int(note_info.get("start_tick", current_tick))
		return maxf(0.0, _playhead_seconds - sequence.ticks_to_seconds(start_tick, tempo_override))
	return 0.0


func _note_to_frequency(note: int) -> float:
	return 440.0 * pow(2.0, float(note - 69) / 12.0)


func _reset_track_positions() -> void:
	_track_event_indices.clear()
	_channel_programs.clear()


func _release_active_notes() -> void:
	for key_variant: Variant in _active_notes.keys():
		var note_info: Dictionary = _active_notes[key_variant] as Dictionary
		var player: Node = note_info.get("player") as Node
		if player != null and is_instance_valid(player):
			player.stop()
	_active_notes.clear()
	_sustained_notes.clear()
	_sustain_active = false
