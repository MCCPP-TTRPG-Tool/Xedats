class_name XedatsExampleStreamResolver
extends RefCounted

## Example stream resolver for XE2.
##
## Return an AudioStream to override selection for one event, or null to let the
## wrapped container choose normally.

static var resolve_calls: int = 0


func resolve_stream(
	p_event: StringName, _p_container: AudioArrayContainer, _p_context: Dictionary
) -> AudioStream:
	resolve_calls += 1
	if p_event == &"example.ui.confirm":
		return load("res://audio/example.ogg") as AudioStream
	return null
