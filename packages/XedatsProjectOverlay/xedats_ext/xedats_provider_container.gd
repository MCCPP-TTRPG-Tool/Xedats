class_name XedatsProviderContainer
extends AudioArrayContainer

## A container wrapper that lets a project stream resolver choose the next stream.
##
## The base container remains the fallback. The resolver is called once per
## selection, so project code can implement context-aware variants without
## changing the Xedats core.

var registry: XedatsExtensionRegistry = null
var event_name: StringName = &""
var base_container: AudioArrayContainer = null
var context: Dictionary = {}


## Selects a stream through the provider chain, then the base container.
func get_stream() -> AudioStream:
	if registry != null:
		var resolved: Variant = (
			registry
			. resolve(
				XedatsExtensionRegistry.KIND_STREAM_RESOLVER,
				{
					"event": str(event_name),
					"container": base_container,
					"context": context,
				},
			)
		)
		if resolved is AudioStream:
			return resolved as AudioStream
	if base_container != null:
		return base_container.get_stream()
	return super.get_stream()
