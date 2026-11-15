class_name XedatsExampleRoutePolicy
extends RefCounted

## Example route and effect-chain policy for XE2.
##
## Route policy returns `{"bus": "..."}` for a category, or null to fall through.
## Effect-chain policy returns an EffectChain for a bus, or null.


func resolve_route(
	_p_category: String, _p_requested_bus: String, _p_context: Dictionary
) -> Variant:
	if _p_category == "ui":
		return {"bus": "UI"}
	return null


func effect_chain(p_bus: String, _p_context: Dictionary) -> Variant:
	if p_bus == "UI":
		var chain: EffectChain = EffectChain.new("ExampleUIChain")
		chain.add_effect(AudioEffectReverb.new())
		return chain
	return null
