class_name XedatsExampleSpatialPolicy
extends RefCounted

## Example spatial provider for XE4.
##
## Return public player-property overrides for a room/material/portal context,
## or null to use the data policy only.


func evaluate(p_context: Dictionary) -> Variant:
	if str(p_context.get("room", "")) == "cave":
		return {"gain_scale": 0.25, "occlusion_intensity": 0.9}
	return null
