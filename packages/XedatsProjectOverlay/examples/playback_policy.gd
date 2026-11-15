class_name XedatsExamplePlaybackPolicy
extends RefCounted

## Example playback provider for XE3.
##
## Return a dictionary with `allow`, `priority`, `reason`, and/or `duck` to
## override the data policy. Return null to use the data policy unchanged.


func evaluate(p_event: StringName, _p_category: String, _p_context: Dictionary) -> Variant:
	if p_event == &"example.ui.confirm":
		return {"allow": true, "priority": 95, "reason": "provider"}
	return null
