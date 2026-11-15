class_name XedatsSchedulerRuntime
extends Node

## Musical-time scheduler for project-owned audio actions.
##
## It is a lightweight beat/bar clock plus a queue of Callables. It never
## schedules inside Xedats core; the project supplies the action.

signal beat(beat_index: int)
signal bar(bar_index: int)
signal action_fired(action_id: StringName)

var bpm: float = 120.0
var beats_per_bar: int = 4

var _time: float = 0.0
var _beat_duration: float = 0.5
var _next_beat_time: float = 0.0
var _beat_index: int = 0
var _queue: Array[Dictionary] = []
var _next_id: int = 1


## Loads scheduler settings. Returns [code]{"ok", "message", "bpm", "beats_per_bar"}[/code].
static func load_from(p_path: String) -> Dictionary:
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return loaded
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return schema_check
	return {
		"ok": true,
		"message": "",
		"bpm": maxf(1.0, float(data.get("bpm", 120.0))),
		"beats_per_bar": maxi(1, int(data.get("beats_per_bar", 4))),
	}


## Sets the musical clock. Call before scheduling.
func configure(p_bpm: float, p_beats_per_bar: int) -> void:
	bpm = maxf(1.0, p_bpm)
	beats_per_bar = maxi(1, p_beats_per_bar)
	_beat_duration = 60.0 / bpm
	_time = 0.0
	_next_beat_time = 0.0
	_beat_index = 0


## Schedules a Callable. Quantize is `immediate`, `beat`, or `bar`.
func schedule(p_action: Callable, p_quantize: String = "beat") -> Dictionary:
	if not p_action.is_valid():
		return {"ok": false, "message": "Invalid action."}
	var delay: float = _delay_for(p_quantize)
	var action_id: StringName = StringName("sched:%d" % _next_id)
	_next_id += 1
	(
		_queue
		. append(
			{
				"id": action_id,
				"due": _time + delay,
				"action": p_action,
			}
		)
	)
	return {"ok": true, "message": "", "id": action_id, "delay": delay}


## Cancels a scheduled action.
func cancel(p_id: StringName) -> Dictionary:
	for index: int in range(_queue.size() - 1, -1, -1):
		if StringName(_queue[index].get("id", "")) == p_id:
			_queue.remove_at(index)
			return {"ok": true, "message": "Cancelled %s." % p_id}
	return {"ok": false, "message": "Unknown action %s." % p_id}


## Removes every scheduled action.
func clear() -> void:
	_queue.clear()


## Current beat duration in seconds.
func beat_duration() -> float:
	return _beat_duration


## Current beat index.
func beat_index() -> int:
	return _beat_index


## Time to the next beat boundary.
func next_beat_seconds() -> float:
	return maxf(0.0, _next_beat_time - _time)


## Time to the next bar boundary.
func next_bar_seconds() -> float:
	return _delay_for("bar")


func _process(p_delta: float) -> void:
	_time += p_delta
	while _time >= _next_beat_time:
		var index: int = _beat_index
		beat.emit(index)
		if index % beats_per_bar == 0:
			bar.emit(index / beats_per_bar)
		_beat_index += 1
		_next_beat_time += _beat_duration
	_process_queue()


func _process_queue() -> void:
	var remaining: Array[Dictionary] = []
	for entry: Dictionary in _queue:
		if float(entry.get("due", 0.0)) > _time:
			remaining.append(entry)
			continue
		var action: Callable = entry.get("action", Callable())
		if action.is_valid():
			action.call()
		action_fired.emit(StringName(entry.get("id", "")))
	_queue = remaining


func _delay_for(p_quantize: String) -> float:
	match p_quantize.to_lower():
		"immediate":
			return 0.0
		"bar":
			var offset: int = _beat_index % beats_per_bar
			var beats_left: int = beats_per_bar - offset
			if beats_left <= 0:
				beats_left = beats_per_bar
			return maxf(0.0, _next_beat_time - _time) + float(beats_left - 1) * _beat_duration
		_:
			return maxf(0.0, _next_beat_time - _time)
