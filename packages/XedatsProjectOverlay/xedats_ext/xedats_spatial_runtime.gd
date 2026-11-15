class_name XedatsSpatialRuntime
extends Node

## Periodic spatial refresh for overlay-owned playbacks.
##
## The runtime evaluates the data policy and provider chain for each active
## player and applies only public Xedats player properties.

var registry: XedatsExtensionRegistry = null
var policy: XedatsSpatialPolicy = null
var playback: XedatsPlaybackPolicy = null
var update_hz: float = 10.0

var _elapsed: float = 0.0


## Configures the runtime. Call before adding it to the tree.
func configure(
	p_registry: XedatsExtensionRegistry,
	p_playback: XedatsPlaybackPolicy,
	p_policy: XedatsSpatialPolicy,
	p_update_hz: float = 10.0
) -> void:
	registry = p_registry
	playback = p_playback
	policy = p_policy
	update_hz = maxf(0.0, p_update_hz)


func _process(p_delta: float) -> void:
	if update_hz <= 0.0:
		return
	_elapsed += p_delta
	var interval: float = 1.0 / update_hz
	if _elapsed < interval:
		return
	_elapsed = 0.0
	refresh()


## Applies the current spatial policy to every active overlay playback.
func refresh() -> void:
	if playback == null:
		return
	var host: XedatsSingleton = XedatsSingleton.peek_instance()
	var listener: Node = null
	if host != null and host.has_method("get_current_listener"):
		listener = host.call("get_current_listener") as Node
	for player: Node in playback.active_players():
		if player == null:
			continue
		var context: Dictionary = {
			"player": player,
			"position": player.get("global_position"),
			"listener": listener,
			"event": StringName(player.get_meta("xedats_event_name", "")),
			"category": str(player.get_meta("xedats_event_category", "")),
			"material": str(player.get_meta("xedats_spatial_material", "")),
			"room": str(player.get_meta("xedats_spatial_room", "")),
			"portal": str(player.get_meta("xedats_spatial_portal", "")),
		}
		var values: Dictionary = XedatsSpatialPolicy.resolve_values(registry, policy, context)
		XedatsSpatialPolicy.apply_values(player, values)
