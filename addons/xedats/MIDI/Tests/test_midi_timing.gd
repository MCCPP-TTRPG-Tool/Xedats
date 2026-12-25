extends SceneTree

const FRAME_RATES: Array[int] = [29, 60, 144, 1000]
const EXPECTED_DURATION: float = 1.5
const TEST_NOTE: int = 60

var _passes: int = 0
var _failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var sequence := MidiSequence.new()
	_check(sequence.load_from_buffer(_tempo_change_fixture()) == OK, "parse the format 1 file")
	_check(sequence.division == 480 and sequence.tracks.size() == 2, "read the SMF header")
	if _failures > 0:
		_finish()
		return

	_check(sequence.duration_ticks == 960, "end tick is 960")
	_check(sequence.get_tempo_at_tick(479) == 500000, "default tempo before the first marker")
	_check(sequence.get_tempo_at_tick(480) == 1000000, "new tempo applies at the marker")
	_check(is_equal_approx(sequence.ticks_to_seconds(480), 0.5), "tempo changes at 0.5 s")
	_check(is_equal_approx(sequence.ticks_to_seconds(960), EXPECTED_DURATION), "duration is 1.5 s")
	_check(sequence.seconds_to_ticks(0.5) == 480, "inverse at the tempo boundary")
	_check(sequence.seconds_to_ticks(1.25) == 840, "inverse after the tempo boundary")
	_check(sequence.seconds_to_ticks(0.4999) == 479, "seeking before the boundary stays before it")

	for fps: int in FRAME_RATES:
		_check_playback(sequence, fps)
	_check_seek_override_and_loop(sequence)

	var no_tempo := ("4d546864000000060000000101e0" + "4d54726b000000058740ff2f00").hex_decode()
	_check(sequence.load_from_buffer(no_tempo) == OK, "reload a format 0 file")
	_check(is_equal_approx(sequence.ticks_to_seconds(960), 1.0), "reloading clears the old tempo map")

	var empty := ("4d546864000000060000000101e0" + "4d54726b0000000400ff2f00").hex_decode()
	_check(sequence.load_from_buffer(empty) == OK, "parse a zero-duration track")
	var sequencer: MidiSequencer = _new_sequencer(sequence)
	sequencer.loop = true
	sequencer.play()
	sequencer._process(0.5)
	_check(not sequencer.is_playing and sequencer.current_tick == 0, "a zero-duration loop terminates")
	sequencer.free()

	# Tear down our audio pool before giving the mixer time to release playback.
	var xedats: XedatsSingleton = XedatsSingleton.peek_instance()
	if xedats != null:
		xedats.queue_free()
	await create_timer(0.1).timeout
	_finish()


func _tempo_change_fixture() -> PackedByteArray:
	# Format 1, 480 PPQ. Track 0 changes to 60 BPM at tick 480.
	# Track 1 has one note from tick 240 (0.25 s) through tick 960 (1.5 s).
	return (
		"4d546864000000060001000201e0"
		+ "4d54726b0000000c8360ff51030f424000ff2f00"
		+ "4d54726b0000000e8170903c408550803c0000ff2f00"
	).hex_decode()


func _check_playback(sequence: MidiSequence, fps: int) -> void:
	var sequencer: MidiSequencer = _new_sequencer(sequence)
	var observation: Dictionary = {"elapsed": 0.0, "on": [], "off": [], "finished": []}
	sequencer.note_dispatched.connect(
		func(note: int, _velocity: int, _channel: int) -> void:
			observation.on.append([note, observation.elapsed])
	)
	sequencer.note_released.connect(
		func(note: int, _velocity: int, _channel: int, ticks: int, seconds: float) -> void:
			observation.off.append([note, ticks, seconds])
	)
	sequencer.playback_finished.connect(func() -> void:
		observation.finished.append(observation.elapsed)
	)
	sequencer.play()
	sequencer.set_process(false)

	var delta: float = 1.0 / float(fps)
	var checkpoint: int = ceili(0.75 * fps)
	var label: String = "%d FPS" % fps
	for frame: int in range(1, int(2.0 * fps) + 1):
		observation.elapsed = float(frame) * delta
		sequencer._process(delta)
		if frame == checkpoint:
			var ticks_after_change: int = floori((observation.elapsed - 0.5) * 480 + 0.0000001)
			_check(sequencer.current_tick == 480 + ticks_after_change,
				label + ": playhead matches the slower tempo after crossing the change")
		if not sequencer.is_playing:
			break

	_check(
		observation.on.size() == 1
		and observation.on[0][0] == TEST_NOTE
		and absf(observation.on[0][1] - ceilf(0.25 * fps) * delta) < 0.000001,
		label + ": dispatches the note on the first frame at or after 0.25 s"
	)
	_check(
		observation.off.size() == 1
		and observation.off[0][0] == TEST_NOTE
		and observation.off[0][1] == 720
		and is_equal_approx(observation.off[0][2], 1.25),
		label + ": dispatches the final note-off with the same musical duration"
	)
	_check(
		observation.finished.size() == 1
		and absf(observation.finished[0] - ceilf(EXPECTED_DURATION * fps) * delta) < 0.000001
		and sequencer.current_tick == 960
		and is_equal_approx(sequencer.get_current_time_seconds(), EXPECTED_DURATION),
		label + ": finishes on the expected frame at tick 960"
	)
	sequencer.free()


func _check_seek_override_and_loop(sequence: MidiSequence) -> void:
	var sequencer: MidiSequencer = _new_sequencer(sequence)
	sequencer.play()
	sequencer.set_process(false)
	sequencer.seek_to_seconds(0.7505)
	_check(sequencer.current_tick == 600, "seek to seconds uses the new tempo")
	_check(is_equal_approx(sequencer.get_current_time_seconds(), 0.7505), "seek retains fractional time")
	sequencer.seek_to_tick(720)
	_check(is_equal_approx(sequencer.get_current_time_seconds(), 1.0), "seek to tick uses the map")
	sequencer.tempo_override = 120.0
	_check(is_equal_approx(sequencer.get_duration_seconds(), 1.0), "BPM override gives a constant duration")
	_check(is_equal_approx(sequencer.get_current_time_seconds(), 0.75), "changing BPM preserves the tick")
	sequencer._process(0.125)
	_check(sequencer.current_tick == 840, "playback uses the same BPM override as seeking")
	sequencer.tempo_override = 0.0
	sequencer.loop = true
	sequencer.seek_to_seconds(1.25)
	sequencer._process(0.75)
	_check(
		sequencer.current_tick == 480 and is_equal_approx(sequencer.get_current_time_seconds(), 0.5),
		"loop carries elapsed seconds across the end and reaches the tempo change again"
	)
	sequencer._process(3.25)
	_check(
		sequencer.current_tick == 600 and is_equal_approx(sequencer.get_current_time_seconds(), 0.75),
		"loop preserves the time remainder after a frame spans multiple cycles"
	)
	sequencer.stop()
	sequencer.free()


func _new_sequencer(sequence: MidiSequence) -> MidiSequencer:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	var silence := PackedByteArray()
	silence.resize(4410)
	clip.data = silence
	var container := AudioArrayContainer.new()
	container.StreamContainer = [clip]
	var sequencer := MidiSequencer.new()
	sequencer.sequence = sequence
	sequencer.note_map = MidiNoteMap.new()
	sequencer.note_map.set_note_container(TEST_NOTE, container)
	root.add_child(sequencer)
	return sequencer


func _check(condition: bool, message: String) -> void:
	if condition:
		_passes += 1
		print("  PASS: ", message)
	else:
		_failures += 1
		printerr("  FAIL: ", message)


func _finish() -> void:
	print("=== MIDI timing: %d passed, %d failed ===" % [_passes, _failures])
	quit(0 if _failures == 0 else 1)
