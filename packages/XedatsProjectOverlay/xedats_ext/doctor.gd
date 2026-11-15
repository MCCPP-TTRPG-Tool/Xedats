extends SceneTree

## Headless doctor entry point.
##
## Run from a project:
##   godot --headless --path . --script res://xedats_ext/doctor.gd


func _init() -> void:
	var report: Dictionary = XedatsExtDoctor.validate("res://xedats_ext")
	print(
		(
			"XEDATS_EXT_DOCTOR ok=%s errors=%d warnings=%d"
			% [
				str(report.get("ok", false)),
				(report.get("errors", []) as Array).size(),
				(report.get("warnings", []) as Array).size(),
			]
		)
	)
	for error: Variant in report.get("errors", []):
		print("ERROR: %s" % error)
	for warning: Variant in report.get("warnings", []):
		print("WARN: %s" % warning)
	print("SUMMARY: %s" % [report.get("summary", {})])
	quit(0 if bool(report.get("ok", false)) else 1)
