# Two-room propagation comparison

One looping Xedats emitter plays a silent sample in the source room. The scene
moves a listener to three fixed markers and samples each with the door open and
closed. The runtime portal adapter receives the door's state signal, and the
dynamic service updates the live player's gain.

## Run the scene

Copy the addon into a clean Godot 4.7+ project. After importing, open
`two_room_propagation.tscn` and run the current scene (F6), or run it headlessly:

```sh
godot --headless --editor --path <project> --import
godot --headless --path <project> res://addons/xedats/Tests_GLTF/GLTF/PropagationComparison/two_room_propagation.tscn -- --output user://two-room-propagation.json
```

Use a new output filename for each run. The default is a timestamped JSON file
in `user://`. The console prints the file path, and a headless run exits nonzero
if it cannot capture all three pairs or write the report.

## Read the export

Each of the six samples contains the listener position and emitter distance in
meters, the door state, the binding's runtime path and distance policy, the
linked portal node, actual portal openness, and the gain read from the live
player in linear units and dB. Player gain is measured before Godot's spatial
attenuation and bus processing.

The fixture demonstrates Xedats' distance-band and portal-gain approximation.
Its portal multiplier applies to the emitter at every position, including
inside the source room. The partition and door show the test layout.

With the bundled distance profile, the open-door gains at `NearSource`,
`DoorThreshold`, and `FarRoom` are approximately 0.8, 0.64, and 0.4.
Closing the door applies a factor of 0.35, yielding approximately 0.28, 0.224,
and 0.14 respectively.
