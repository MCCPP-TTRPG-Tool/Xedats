class_name XedatsDialogueRuntime
extends Node

## Project-owned dialogue/VO queue over Xedats events.
##
## A line maps an id to an event, a text key, and an optional fallback duration.
## Lines play sequentially; playback policy/ducking remains in the overlay.

signal line_started(line_id: StringName, text_key: String, player: Node)
signal line_finished(line_id: StringName)
signal queue_changed(pending: int)

var events: XedatsEventCatalog = null
var playback: XedatsPlaybackPolicy = null
var host: XedatsSingleton = null

var lines: Dictionary = {}

var _queue: Array[Dictionary] = []
var _current_id: StringName = &""
var _current_player: Node = null


## Loads dialogue lines. Returns [code]{"ok", "message"}[/code].
func load_from(p_path: String) -> Dictionary:
	var loaded: Dictionary = XedatsDataCatalog.load_json(p_path)
	if not loaded["ok"]:
		return loaded
	var data: Dictionary = loaded["data"]
	var schema_check: Dictionary = XedatsDataCatalog.check_schema(data)
	if not schema_check["ok"]:
		return schema_check
	if data.get("lines") is Dictionary:
		lines = (data["lines"] as Dictionary).duplicate(true)
	return {"ok": true, "message": ""}


## Configures the runtime. Call before adding it to the tree.
func configure(
	p_host: XedatsSingleton, p_events: XedatsEventCatalog, p_playback: XedatsPlaybackPolicy
) -> void:
	host = p_host
	events = p_events
	playback = p_playback


## Plays a line immediately, or queues it behind the current line.
func play_line(p_line_id: StringName, p_params: Dictionary = {}) -> Dictionary:
	if not lines.has(str(p_line_id)):
		return {"ok": false, "message": "Unknown dialogue line '%s'." % p_line_id}
	var line: Dictionary = _dict(lines[str(p_line_id)])
	if _current_id != &"":
		_queue.append({"id": p_line_id, "line": line, "params": p_params.duplicate(true)})
		queue_changed.emit(_queue.size())
		return {"ok": true, "message": "Queued '%s'." % p_line_id, "queued": true}
	return _start_line(p_line_id, line, p_params)


## Stops the current line and clears the queue.
func stop() -> void:
	if _current_player != null and is_instance_valid(_current_player):
		if playback != null:
			playback.stop_player(_current_player, host)
		else:
			_current_player.stop()
	_current_id = &""
	_current_player = null
	_queue.clear()
	queue_changed.emit(0)


## True while a line is playing.
func is_busy() -> bool:
	return _current_id != &""


## The current line id, or empty.
func current_line() -> StringName:
	return _current_id


## Known line ids.
func line_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for key: Variant in lines:
		out.append(StringName(key))
	return out


func _start_line(p_line_id: StringName, p_line: Dictionary, p_params: Dictionary) -> Dictionary:
	if events == null:
		return {"ok": false, "message": "No event catalog."}
	var event_name: StringName = StringName(p_line.get("event", ""))
	if event_name == &"":
		return {"ok": false, "message": "Line '%s' has no event." % p_line_id}
	var player: Node = events.trigger(event_name, Vector3.ZERO, p_params)
	_current_id = p_line_id
	_current_player = player
	if player != null:
		player.audio_finished_custom.connect(
			func(_p: Node) -> void: _on_line_finished(p_line_id),
			CONNECT_ONE_SHOT,
		)
	else:
		var duration_ms: int = int(p_line.get("duration_ms", 0))
		if duration_ms > 0:
			get_tree().create_timer(float(duration_ms) / 1000.0).timeout.connect(
				func() -> void: _on_line_finished(p_line_id),
				CONNECT_ONE_SHOT,
			)
		else:
			call_deferred("_on_line_finished", p_line_id)
	line_started.emit(p_line_id, str(p_line.get("text_key", "")), player)
	return {"ok": true, "message": "Playing '%s'." % p_line_id}


func _on_line_finished(p_line_id: StringName) -> void:
	if _current_id != p_line_id:
		return
	line_finished.emit(p_line_id)
	_current_id = &""
	_current_player = null
	_play_next()


func _play_next() -> void:
	if _queue.is_empty():
		queue_changed.emit(0)
		return
	var entry: Dictionary = _queue.pop_front()
	queue_changed.emit(_queue.size())
	_start_line(
		StringName(entry.get("id", "")),
		_dict(entry.get("line", {})),
		_dict(entry.get("params", {})),
	)


func _dict(p_value: Variant) -> Dictionary:
	return (p_value as Dictionary).duplicate(true) if p_value is Dictionary else {}
