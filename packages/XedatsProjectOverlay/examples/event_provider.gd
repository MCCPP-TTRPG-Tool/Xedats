class_name XedatsExampleEventProvider
extends RefCounted

## Example event provider for XE2.
##
## Return an event descriptor for names that are not in events.json. The
## descriptor uses the same `container` or `streams` shape as the data catalog.
## Return null to fall through to the next provider or the local catalog.

static var resolve_calls: int = 0


func resolve_event(p_name: StringName, _p_context: Dictionary) -> Variant:
	resolve_calls += 1
	if p_name == &"example.dynamic":
		return {
			"streams": ["res://audio/example.ogg"],
			"category": "ui",
			"is_3d": false,
			"volume": 0.8,
		}
	return null
