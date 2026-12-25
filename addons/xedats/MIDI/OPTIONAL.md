# MIDI Module — Optional

This subfolder contains the MIDI foundation layer. It is **fully optional** — you can delete this entire directory and the core Xedats audio system will continue to function normally.

## What it provides

- `MidiSequence` — pure-GDScript `.mid` binary parser producing a `MidiSequence` resource (tempo, time signature, track/instrument data, note-on/note-off events with timing)
- `MidiSequencer` — node consuming `MidiSequence` and dispatching notes through `AudioEventSystem`
- `MidiNoteMap` — dictionary resource mapping MIDI note numbers to event names or containers
- `XedatsMIDIInput` — hardware MIDI input bridge capturing `InputEventMIDI`

## Dependencies (required to exist)

- `Core/` — `AudioEventSystem`, `AudioArrayContainer`
- `Nodes/` — `XedatsSingleton`
- `Shared/` — `XedatsModuleLoader` (optional-module probe)

## Editor integration

The MIDI note-map inspector, piano-roll editor, and MIDI Manager panel live in
`editor/` but are gated by `XedatsModuleLoader.is_midi_available()`. They are not
loaded when `MIDI/` is absent. For a fully clean removal, also delete
`editor/midi_note_map_inspector_plugin.gd`,
`editor/midi_note_map_visual_editor.gd`, and `editor/midi_device_panel.gd`.

## Verify MIDI timing

In a Godot project containing the addon, run:

```sh
godot --headless --editor --path <project> --import
godot --headless --path <project> --script res://addons/xedats/MIDI/Tests/test_midi_timing.gd
```

The test parses a small Standard MIDI File with a tempo change, checks duration
and seeking against known times, and drives the sequencer with simulated frame
rates. It uses a silent sample and needs no soundfont or MIDI device.

## Safety

Use `XedatsModuleLoader.is_midi_available()` before accessing any MIDI class at
runtime. The probe uses the global script-class cache and resource paths, not
`ClassDB.class_exists()` (which does not see GDScript `class_name` types).
