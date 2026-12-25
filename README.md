# Xedats — XenoLoaf's Dynamic Audio Tool System

[![Godot](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godot-engine&logoColor=white)](https://godotengine.org/)
[![License](https://img.shields.io/badge/license-MIT-green)](./LICENSE)

**Xedats** (**Xe**noLoaf's **D**ynamic **A**udio **T**ool **S**ystem) is a standalone, zero-dependency 3D/2D audio system plugin for Godot 4.7+. It provides object pooling, spatial audio, named event dispatch, bus routing, audio persistence, crossfading, MIDI playback, and a glTF audio import bridge — no autoloads, no external packages required.

---

## Features

- **Object pooling** — pre-allocated 3D and 2D audio player pools with configurable size limits
- **Spatial 3D audio** — doppler effects, per-player occlusion with raycast filtering, distance band profiles
- **2D audio** — UI and non-positional playback with the same pool/bus/event system as 3D
- **Audio event system** — register named events (`player_footstep_grass`, `door_open`, etc.) and trigger them from anywhere
- **Bus routing** — category-based routing (SFX, Music, VoiceLines, Ambient, Master) with runtime hot-swap helpers
- **Crossfading** — duck-typed crossfade between any node with `set_volume_linear_normalized()`, with quad/cubic/expo/sine easing
- **MIDI playback** — parse `.mid` files (SMF 0/1), map notes to audio events, hardware MIDI input bridge, stinger/layering/gate effects
- **glTF audio import (beta)** — `GLTFDocumentExtension` bridge for `XEDATS_audio_emitter` and `XEDATS_audio_material` metadata
- **Audio persistence** — save/load category volumes, mute states, and master volume to disk
- **Performance monitoring** — pool stats, active player counts, peak tracking, capacity usage percentage
- **Zero dependencies** — no AutoloadManager, no Xebug, no external packages. `XedatsSingleton.instance()` bootstraps everything on first access.

---

## Installation

1. Copy `addons/xedats/` into your project (or install from the Godot Asset Library).
2. Access the singleton from any script:

```gdscript
var audio: XedatsSingleton = XedatsSingleton.instance()
```

The singleton creates itself lazily and attaches to the scene tree root — no autoload or project settings required.

---

## Quick Start

```gdscript
var audio := XedatsSingleton.instance()

# Play a 3D sound at position
var player: XedatsPlayer3D = audio.create_player_3d(global_position)
player.stream = preload("res://audio/explosion.ogg")
player.audio_category = "SFX"
player.play()

# Play a 2D UI sound
var ui_player: XedatsPlayer2D = audio.create_player_2d(Vector2.ZERO)
ui_player.stream = preload("res://audio/click.ogg")
ui_player.play()

# Use the event system with a single clip
var jump_audio := AudioArrayContainer.new()
jump_audio.StreamContainer = [preload("res://audio/jump.ogg")]
audio.get_event_system().register_event("player_jump", jump_audio, 0.8, 1.0, "SFX")
audio.trigger_audio_event("player_jump", global_position)
```

Full API reference: **[addons/xedats/Xedats.md](addons/xedats/Xedats.md)**  
Getting started guide: **[addons/xedats/Getting_Started.md](addons/xedats/Getting_Started.md)**

## Run the headless checks

From a fresh checkout, run this with Python 3 and Godot 4.7+ on your `PATH`:

```sh
python test-environment/run_headless.py
```

Pass `--godot /path/to/godot` to use a specific executable (the console executable on Windows).
The runner prints the path to a new temporary Godot project, imports the addon and bundled
fixtures, and runs the 2D, Xebug provider, glTF, and overlay doctor checks there.

---

## Optional Components

Xedats ships as a single package, but several components are optional and can be added or removed without affecting the core runtime.

| Component | Location | Purpose | Removable? |
|-----------|----------|---------|------------|
| **Editor plugin** | `addons/xedats/editor/` | Inspector preview for distance band profiles, propagation profile baker dock | Yes — editor-only, not needed at runtime |
| **Xebug provider** | `addons/xedats/xebug_provider.tres`, `addons/xedats/Integrations/Xebug/` | Built-in `xedats.*` console commands. Activates only when [Xebug](https://github.com/XenoLoaf/Xebug) 1.1.0+ is present; Xedats never instantiates it. | Yes — delete the manifest and integration folder |
| **Console module (deprecated)** | `packages/XedatsConsoleModule/` | Legacy manual bridge. `xd.*` commands are obsolete and the bare `audio` command is superseded. Kept for source compatibility only. | Yes — do not use in new projects |
| **Project overlay** | `packages/XedatsProjectOverlay/` | Project-owned data catalog and XE2–XE6 modules: events, cues, voice budget, buses, effects, providers, scheduler, adaptive music, dialogue, data packs, doctor, and reload. Copy `xedats_ext/` into the project root; never edit the core. | Yes — separate optional package |
| **GLTF module** | `addons/xedats/GLTF/` | `GLTFDocumentExtension` bridge for importing audio metadata from glTF files | Yes — delete the folder; editor GLTF tools are gated |
| **GLTF Tests** | `addons/xedats/Tests_GLTF/` | Headless fixture tests for the glTF import pipeline (25+ fixtures) | Yes — delete with the GLTF module |
| **2D Tests** | `addons/xedats/Tests_2D/` | Headless 2D pool, listener, and event-dispatch tests | Yes — delete if not validating 2D audio |
| **GLTF Docs** | `addons/xedats/GLTF_Docs/` | Authoring guides and research references for the glTF audio module | Yes — documentation only |
| **MIDI module** | `addons/xedats/MIDI/` | MIDI parser, sequencer, note map, hardware input, stinger/layering/gate effects | Yes — delete the `MIDI/` folder; editor MIDI tools are gated |
| **Xebug companion modules** | `xebug-modules` branch | Pool monitor, bus inspector, event monitor, runtime validator for [Xebug](https://github.com/XenoLoaf/Xebug) | Yes — separate branch, not on `main` |

### Enabling the Editor Plugin

1. Ensure `addons/xedats/plugin.cfg` exists in your project.
2. Go to **Project Settings → Plugins** and enable **Xedats — Dynamic Audio Tool System**.
3. The Propagation Baker dock appears in the right panel (drag to reposition).

### Enabling the Xebug Integration (built-in)

The integration is included in `addons/xedats/`; no package copying or autoload is required.

1. Install Xebug 1.1.0+ under `res://addons/` (current release: `res://addons/xebug/`).
2. Create the console from your project when you want it:
```gdscript
var console: Node = XebugConsole.instance()
```
3. Xebug scans `res://addons/*/xebug_provider.tres` during console initialization. The Xedats manifest registers the `xedats.*` commands only when Xebug is present.
4. Run `providers` in the console and confirm `Xedats` is listed.

Xedats does not call `XebugConsole.instance()` itself and does not require Xebug to compile or run. See `addons/xedats/Integrations/Xebug/README.md` for the command reference and migration notes.

The old `packages/XedatsConsoleModule/` package is deprecated. Its `xd.*` commands are obsolete (the backing `XedatsDebugTool` no longer exists) and the bare `audio` command is superseded by `xedats.*`. Do not instantiate it in new projects.

### Enabling the Project Overlay

1. Copy `packages/XedatsProjectOverlay/xedats_ext/` into the project root as `res://xedats_ext/`.
2. Edit `events.json`, `cues.json`, `profile.json`, optional XE3–XE6 data files, provider descriptors, and `packs` in `xedats_ext.json`.
3. Call the boot once after the Xedats singleton is ready:
```gdscript
var result: Dictionary = XedatsExtBoot.install("res://xedats_ext")
if not bool(result.get("ok", false)):
    push_error(result.get("message", ""))
```
The overlay registers events and creates only the project-owned buses it declares.
See `packages/XedatsProjectOverlay/README.md` for schemas and teardown.

Validate the data headlessly:

```bash
godot --headless --path <project> --script res://xedats_ext/doctor.gd
```

For live tuning, `boot.reload()` stops overlay-owned playbacks and re-installs
from the same root.

Xebug companion modules (pool monitor, bus inspector, event monitor, runtime validator) are available on the **[`xebug-modules`](../../tree/xebug-modules)** branch.

### Enabling glTF Audio Import

1. Ensure `addons/xedats/GLTF/` and `addons/xedats/GLTF/Profiles/` are present.
2. Enable plugin: `res://addons/xedats/plugin.cfg` in **Project Settings → Plugins**.
3. See **[GLTF_Docs/Setup_GLTF_Audio_Surfaces.md](addons/xedats/GLTF_Docs/Setup_GLTF_Audio_Surfaces.md)** for full authoring guidance.
4. The `Tests_GLTF/` folder contains fixture-based import validation tests — safe to omit in shipped builds.

---

## Project Bundle

~~A pre-bundled setup with the wider XenoLoaf Tool Suite (Xedats + Xebug + AutoloadManager) pre-wired together is planned.~~ *Work in progress — not yet available.*

---

## Repository Layout

```
Xedats-Standalone/
├── addons/
│   └── xedats/                  ← standalone runtime plugin
│       ├── Core/                ← audio subsystems (crossfade, events, state, containers)
│       ├── Nodes/               ← runtime nodes (singleton, players, listeners)
│       ├── MIDI/                ← MIDI parser, sequencer, effects (optional)
│       ├── GLTF/                ← glTF import bridge + profiles (optional)
│       ├── editor/              ← inspector plugins (optional)
│       ├── Xedats.md            ← comprehensive API reference
│       └── Getting_Started.md   ← practical usage guide
├── packages/
│   ├── XedatsConsoleModule/     ← deprecated console command bridge
│   └── XedatsProjectOverlay/    ← optional project-owned data overlay
├── .gitattributes
├── .gitignore
├── LICENSE
└── README.md
```

---

## Documentation

| Document | Contents |
|----------|----------|
| **[Xedats.md](addons/xedats/Xedats.md)** | Full API reference: buses, events, crossfading, MIDI, glTF, best practices |
| **[Getting_Started.md](addons/xedats/Getting_Started.md)** | Practical setup guide with common object/interaction audio patterns |
| **[GLTF_Docs/](addons/xedats/GLTF_Docs/)** | glTF audio authoring, spatial audio research, implementation plan |
| **[THIRDPARTY_NOTICES.md](THIRDPARTY_NOTICES.md)** | Third-party dependency declarations |

---

## License

MIT — see [LICENSE](./LICENSE).

Xedats glTF audio extensions use the `XEDATS_` vendor prefix and are original implementations. They are not implementations of any Khronos or OMI specification. See [THIRDPARTY_NOTICES.md](THIRDPARTY_NOTICES.md) for details.
