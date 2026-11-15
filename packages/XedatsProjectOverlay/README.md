# Xedats Project Overlay

A project-owned data overlay for Xedats. It adds named-event catalogs, cue maps,
voice budgets, category buses, and effect-chain slots **without editing
`addons/xedats`**.

This package is optional. Copy `xedats_ext/` into the consuming project as
`res://xedats_ext/`, then call the boot from the game startup path.

```text
res://xedats_ext/
├── xedats_ext.json
├── profile.json
├── events.json
├── cues.json
├── xedats_data_catalog.gd
├── xedats_ext_boot.gd
├── xedats_extension_registry.gd
├── xedats_project_profile.gd
├── xedats_module_policy.gd
├── xedats_event_catalog.gd
├── xedats_cue_catalog.gd
├── xedats_provider_container.gd
├── xedats_playback_policy.gd
├── xedats_spatial_policy.gd
├── xedats_spatial_runtime.gd
├── xedats_scheduler_runtime.gd
├── xedats_adaptive_music_runtime.gd
├── xedats_dialogue_runtime.gd
├── xedats_ext_doctor.gd
├── doctor.gd
├── packs/                  # optional data-only packs
├── playback.json           # optional XE3 policy
├── spatial.json            # optional XE4 data
├── scheduler.json          # optional XE5 clock
├── music.json              # optional XE5 music
├── dialogue.json           # optional XE5 dialogue
└── effects/                # optional EffectChain resources
```

The overlay is project code. Keep it in the project repository. Do not copy it
into `addons/xedats`, and do not treat it as an upstream package to update.

## Install

1. Copy `xedats_ext/` from this package into the project root.
2. Ensure `addons/xedats` is installed.
3. Call the boot once, after the Xedats singleton is ready:

```gdscript
func _ready() -> void:
    var result: Dictionary = XedatsExtBoot.install("res://xedats_ext")
    if not bool(result.get("ok", false)):
        push_error("Xedats overlay failed: %s" % result.get("message", ""))
        return
    var boot: XedatsExtBoot = result["boot"]
    boot.cues().trigger(&"ui.confirm")
```

4. On shutdown, call `boot.uninstall()` if the game tears down the audio layer
   manually. The overlay removes only the events, buses, and effects it created.

For a DreamEngine project, the game boot is still the single owner. Call
`XedatsExtBoot.install()` from the game boot; do not also apply the same profile
from `xedats_audio`. The adapter's cue bridge may map DreamEngine cues to the
event names registered here.

## `xedats_ext.json`

```json
{
  "schema": 1,
  "id": "mygame.audio",
  "xedats_min_version": "1.1.0",
  "xedats_max_version": "",
  "extensions": [],
  "packs": ["res://xedats_ext/packs/example"]
}
```

- `id`: stable project audio id.
- `xedats_min_version` / `xedats_max_version`: optional range checked against
  `addons/xedats/plugin.cfg`.
- `extensions`: optional provider descriptors. XE2/XE3/XE4 support
  `event_provider`, `stream_resolver`, `route_policy`, `effect_chain_policy`,
  `playback_policy`, and `spatial_policy`. An empty list is a lifecycle-only
  overlay.
- `packs`: optional `res://` roots for data-only packs. Each pack has a
  `pack.json` and may add `events.json` / `cues.json`.

## `profile.json`

```json
{
  "schema": 1,
  "modules": {"core": true, "2d": true, "midi": false, "gltf": true},
  "voice_budget": {"max_simultaneous_sounds": 48},
  "category_bus_map": {"sfx": "SFX", "ui": "UI"},
  "bus_parents": {"UI": "SFX"},
  "effect_chains": {"UI": "res://xedats_ext/effects/ui_chain.tres"},
  "profile_resources": {}
}
```

- `modules` is advisory. It does not load, unload, or delete code.
- `voice_budget` writes matching public Xedats properties. Apply it before the
  first gameplay playback.
- `category_bus_map` maps project category ids to bus names. Missing buses are
  created through `create_audio_bus()` and removed on `uninstall()`.
- `bus_parents` is keyed by bus name.
- `effect_chains` is keyed by bus name and points to an `EffectChain` resource.
- `profile_resources` records desired glTF profile paths; these are not applied
  by this package because Xedats has no public glTF path override yet.

## `events.json`

```json
{
  "schema": 1,
  "events": {
    "mygame.ui.confirm": {
      "streams": ["res://audio/ui/confirm_01.ogg"],
      "playback_mode": "random_no_repeat",
      "volume": 0.8,
      "pitch": 1.0,
      "category": "ui",
      "is_3d": false,
      "max_playback": 2,
      "metadata": {"owner": "ui"}
    },
    "mygame.world.door_open": {
      "container": "res://audio/world/door_open.tres",
      "category": "sfx",
      "is_3d": true
    }
  }
}
```

- Exactly one of `container` or `streams` is required.
- `container` points to an authored `AudioArrayContainer`.
- `streams` builds an `AudioArrayContainer` at load time.
- `playback_mode`: `sequential`, `random`, or `random_no_repeat`.
- `category` is resolved through `profile.json`.
- `is_3d` controls 2D/3D dispatch.
- `max_playback` is applied when greater than zero.
- `metadata` is stored on the Xedats event.

## `cues.json`

```json
{
  "schema": 1,
  "cues": {
    "ui.confirm": {"event": "mygame.ui.confirm", "volume": 0.7},
    "world.door_open": {"event": "mygame.world.door_open"}
  }
}
```

`cue()` and `trigger()` merge cue defaults with call-site overrides. `event` is
removed before the payload reaches `trigger_event_with_params()`.

## Providers (XE2)

```json
{
  "extensions": [
    {
      "id": "mygame.audio.dynamic",
      "api_version": 1,
      "kinds": ["event_provider"],
      "priority": 10,
      "enabled": true,
      "entry": "res://xedats_ext/extensions/event_provider.gd"
    }
  ]
}
```

Provider contracts:

| Kind | Required method |
|---|---|
| `event_provider` | `resolve_event(name: StringName, context: Dictionary) -> Variant` — return an event descriptor (`container` or `streams`) or `null`. |
| `stream_resolver` | `resolve_stream(event: StringName, container: AudioArrayContainer, context: Dictionary) -> AudioStream` — return a stream or `null`. |
| `route_policy` | `resolve_route(category: String, requested_bus: String, context: Dictionary) -> Variant` — return `{"bus": "..."}` or `null`. |
| `effect_chain_policy` | `effect_chain(bus: String, context: Dictionary) -> Variant` — return an `EffectChain` or `null`. |
| `playback_policy` | `evaluate(event: StringName, category: String, context: Dictionary) -> Variant` — return `{"allow", "priority", "reason", "duck"}` or `null`. |
| `spatial_policy` | `evaluate(context: Dictionary) -> Variant` — return public player-property overrides or `null`. |

Ordering is priority ascending, then registration order, then id. A null result
falls through to the next provider. Event providers are a fallback for names
that are not in `events.json`. Stream resolvers wrap local event containers.
Route and effect policies apply when an event is registered or a provider event
is played.

## Playback policy (XE3)

`playback.json` supplies data rules; an optional `playback_policy` provider can
override them.

```json
{
  "schema": 1,
  "defaults": {"priority": 0, "cooldown_ms": 0, "max_concurrent": 0},
  "events": {
    "mygame.ui.confirm": {"priority": 80, "max_concurrent": 2},
    "mygame.dialogue": {"priority": 100, "cooldown_ms": 250, "max_concurrent": 1}
  },
  "categories": {
    "VoiceLines": {"priority": 100, "max_concurrent": 1},
    "Music": {"priority": 10, "max_concurrent": 2}
  },
  "ducking": [
    {
      "source": "VoiceLines",
      "targets": ["Music"],
      "amount_db": -8.0,
      "attack_ms": 100,
      "release_ms": 300
    }
  ]
}
```

- `priority`: higher wins when the voice cap is reached. The policy can stop and
  return the lowest-priority active overlay playback to the Xedats pool.
- `cooldown_ms`: minimum time between starts for an event.
- `max_concurrent`: per-event and per-category active cap.
- `ducking`: category or event source, target bus list, gain in dB, attack and
  release in milliseconds. Ducks are reference-counted and restored when the
  last source finishes or `uninstall()` runs.
- Provider overrides can change `allow`, `priority`, `reason`, and `duck`.

## Spatial policy (XE4)

`spatial.json` maps materials, rooms, and portals to public Xedats player
properties. An optional `spatial_policy` provider can override the data result.

```json
{
  "schema": 1,
  "update_hz": 10.0,
  "materials": {
    "concrete": {"occlusion_intensity": 0.8, "gain_scale": 0.7},
    "wood": {"occlusion_intensity": 0.35, "gain_scale": 1.0}
  },
  "rooms": {
    "cave": {"material": "concrete", "gain_scale": 0.8},
    "tavern": {"material": "wood", "gain_scale": 1.0}
  },
  "portals": {
    "cave_mouth": {"from": "cave", "to": "tavern", "material": "wood", "gain_scale": 0.9}
  }
}
```

Event descriptors may carry `material`, `room`, and `portal` ids. The spatial
data policy merges them in that order, then the optional provider overrides.

Supported public player properties:

- `gain_scale`
- `pitch_scale`
- `occlusion_intensity`
- `enable_occlusion`
- `enable_distance_filtering`
- `max_distance_for_attenuation`
- `enable_doppler`
- `doppler_speed_multiplier`
- `occluded` (uses `set_occluded()`)

The overlay applies the policy once at playback start and, when `update_hz` is
greater than zero, refreshes overlay-owned players periodically. Gain and pitch
are based on a base value stored on the player, so repeated refreshes do not
accumulate. Properties not returned by the policy are left unchanged.

## Scheduler, music, and dialogue (XE5)

Optional data modules create project-owned runtime nodes. Access them through
`XedatsExtBoot.scheduler()`, `music()`, and `dialogue()`.

### `scheduler.json`

```json
{"schema": 1, "bpm": 120.0, "beats_per_bar": 4}
```

`XedatsSchedulerRuntime` provides `schedule(action: Callable, quantize)` with
`immediate`, `beat`, or `bar` quantization, plus `beat`/`bar` signals and
`next_beat_seconds()` / `next_bar_seconds()`.

### `music.json`

```json
{
  "schema": 1,
  "default_state": "explore",
  "layers": {
    "base": {"event": "mygame.music.base", "bus": "MusicBase"},
    "perc": {"event": "mygame.music.perc", "bus": "MusicPerc"}
  },
  "states": {
    "explore": {"base": 1.0, "perc": 0.0},
    "combat": {"base": 0.6, "perc": 1.0}
  },
  "transitions": {
    "explore->combat": {"quantize": "bar", "fade_ms": 500}
  }
}
```

`XedatsAdaptiveMusicRuntime.start()` triggers each layer event once and applies
the default state. `set_state(id, quantize)` schedules a transition through the
scheduler and fades the layer buses. Layer streams should loop; the bus is the
mix control, not the player stream.

### `dialogue.json`

```json
{
  "schema": 1,
  "lines": {
    "greeting": {"event": "mygame.dialogue.greeting", "text_key": "dlg.greeting", "duration_ms": 1500}
  }
}
```

`XedatsDialogueRuntime.play_line(id)` triggers the line event and emits
`line_started` / `line_finished`. Additional lines queue behind the current line.
`duration_ms` is a fallback when the event produces no player.

## Data packs, doctor, and reload (XE6)

Data-only packs are listed in `xedats_ext.json`:

```json
{
  "packs": ["res://xedats_ext/packs/example"]
}
```

Each pack has a `pack.json` manifest:

```json
{
  "schema": 1,
  "id": "example.pack",
  "version": "1.0.0",
  "events": "events.json",
  "cues": "cues.json"
}
```

Packs may provide `events.json` and `cues.json`. Duplicate event or cue ids are
rejected. Packs are data-only: `extensions` and `providers` are rejected. Paths
must stay under `res://` and must not contain `..`.

### Doctor

```bash
godot --headless --path <project> --script res://xedats_ext/doctor.gd
```

The headless doctor validates schemas, duplicate ids, pack manifests, extension
entry paths, event/cue references, music layer events, and dialogue events. It
prints errors, warnings, and a summary, then exits non-zero on errors.

### Reload

```gdscript
var result: Dictionary = boot.reload()
if bool(result.get("ok", false)):
    boot = result["boot"]
```

`reload()` stops the active overlay playbacks and re-installs from the same root
and host. It is intended for live tuning and data iteration, not seamless
playback-preserving hot swap.

## Limits

- No auto-scan. The boot reads the fixed `res://xedats_ext` root.
- Provider events are transient: they do not enter the core event registry and do
  not use core event stats. `max_playback` is enforced by the catalog instead.
- Stream resolution and playback policy take over local event playback, so core
  event stats are not updated for that event while either is installed.
- Priority stealing only applies to playbacks owned by this overlay. It does not
  stop sounds started directly through `XedatsSingleton` or `AudioEventSystem`.
- Ducking uses `set_category_volume()` on the target bus. It restores the
  original linear category volume; it does not restore per-player volume.
- Spatial policy can only set public player properties. It does not expose
  low-pass cutoff, reflection budget, HRTF, or room/portal DSP because Xedats
  has no public runtime seam for those.
- Spatial refresh covers only playbacks owned by this overlay; sounds started
  directly through Xedats are not updated.
- Scheduler timing is frame-driven, not sample-accurate; it is suitable for
  beat/bar transitions, not tight rhythm-game judgement.
- Adaptive music assumes looping layer streams. It does not create loops or
  resample assets.
- Dialogue provides queueing and text keys, not subtitle rendering, localization
  lookup, or lip-sync.
- The music and dialogue runtimes are project-owned and only apply to overlay
  playbacks.
- Packs are data-only. Code providers remain in the project overlay and are
  trusted project code.
- `reload()` is a stop-and-reinstall operation; it does not preserve active
  voices, music state, or dialogue position.
- Effect-chain policy should target project-created buses. Effects applied to a
  built-in bus are not removed by `uninstall()`.
- No private Xedats state access. The overlay uses public singleton methods.
- No core edits. If the project needs a different pool or player class, fork.
- The overlay does not save audio state. `AudioStateManager` keeps that role.
- The overlay does not replace the DreamEngine adapter's cue bridge; it supplies
  the event names and project data the adapter can target.

## Verification

The package is exercised by a Xedats-only proof project:

```text
~/Godot/Projects/FoundryProofs/xedats_ext/
```

The proof checks:

- the event is registered in `AudioEventSystem`;
- the cue resolves and triggers;
- the profile voice budget is applied;
- a custom category bus exists;
- route policy redirects the event category and effect policy applies a chain;
- stream resolver and event provider are called;
- playback priority, ducking, concurrency, and cooldown rules apply;
- spatial data and provider values apply and remain stable across refreshes;
- the musical scheduler advances and quantizes a state transition;
- adaptive music changes layer bus gains;
- dialogue lines play and queue to completion;
- data packs load, pass duplicate checks, and play through cues;
- doctor validation and reload work;
- `uninstall()` removes the event, the project-created bus, and all overlay runtimes.

Run it with the project-pinned Godot binary:

```bash
godot --headless --editor --path ~/Godot/Projects/FoundryProofs/xedats_ext --quit
godot --headless --path ~/Godot/Projects/FoundryProofs/xedats_ext res://verify_xe1.tscn --quit-after 300
godot --headless --path ~/Godot/Projects/FoundryProofs/xedats_ext res://verify_xe2.tscn --quit-after 300
godot --headless --path ~/Godot/Projects/FoundryProofs/xedats_ext res://verify_xe3.tscn --quit-after 300
godot --headless --path ~/Godot/Projects/FoundryProofs/xedats_ext res://verify_xe4.tscn --quit-after 300
godot --headless --path ~/Godot/Projects/FoundryProofs/xedats_ext res://verify_xe5.tscn --quit-after 300
godot --headless --path ~/Godot/Projects/FoundryProofs/xedats_ext res://verify_xe6.tscn --quit-after 300
godot --headless --path ~/Godot/Projects/FoundryProofs/xedats_ext --script res://xedats_ext/doctor.gd
```

## License

MIT. See `LICENSE` in this package.
