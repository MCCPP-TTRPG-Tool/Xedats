class_name XedatsGLTFConfig
extends RefCounted

## Single configuration point for file-system path resolution across the
## Xedats glTF extension module.
##
## [member XEDATS_ROOT] defaults to the standard addon location. For a
## non-standard install, set it manually before any other Xedats glTF API calls.
##
## Layout assumed by the path helpers:
## [codeblock]
## res://addons/xedats/
## ├── GLTF/
## │   ├── *.gd
## │   └── Profiles/
## │       └── PrecomputedPropagation/
## └── Tests_GLTF/
##     └── GLTF/Fixtures/
## [/codeblock]
##
## [b]Note on [code]preload()[/code]:[/b] GDScript requires compile-time string
## literals for [code]preload()[/code]. Those calls use Godot 4 UIDs
## ([code]uid://xxxx[/code]) which resolve across any project layout. This
## variable is therefore only consumed by [method ResourceLoader.load] paths and
## [code].tres[/code] resource path fallbacks.

## Root folder of the Xedats addon as a [code]res://[/code] path.
## Defaults to the standard addon location. Set manually to override detection.
## Trailing slash must be omitted.
static var XEDATS_ROOT: String:
	get:
		if _cached_root.is_empty():
			_cached_root = _detect_xedats_root()
		return _cached_root
	set(value):
		_cached_root = value

static var _cached_root: String = ""


static func _detect_xedats_root() -> String:
	return "res://addons/xedats"


## Root folder of the glTF GDScript module.
static func modules_root() -> String:
	return XEDATS_ROOT + "/GLTF"


## Root folder of the glTF profile resources.
static func resources_root() -> String:
	return modules_root() + "/Profiles"


## Root folder of the glTF fixture tests.
static func tests_root() -> String:
	return XEDATS_ROOT + "/Tests_GLTF"


## Root folder of the glTF fixture assets.
static func fixtures_root() -> String:
	return tests_root() + "/GLTF/Fixtures"


## Root folder of precomputed-propagation profile resources.
static func precomputed_propagation_root() -> String:
	return resources_root() + "/PrecomputedPropagation"


## Parent of [member XEDATS_ROOT].
##
## The fixture relative URIs climb four directories from
## [code]Tests_GLTF/GLTF/Fixtures[/code] and land in this folder, so fixture
## audio assets are expected under [code]<parent>/Sound/Test_/Other/[/code].
static func project_root() -> String:
	return XEDATS_ROOT.get_base_dir()
