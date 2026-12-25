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
linked portal node, whether the listener is across the doorway, actual portal
openness, and the gain read from the live player in linear units and dB. Player
gain is measured before Godot's spatial attenuation and bus processing.

The comparison uses the partition to identify the emitter and listener's
rooms. Listeners on opposite sides of the partition use the door's gain
multiplier. The source room uses a unity multiplier in both door states.

With the bundled distance profile, the open-door gains at `NearSource`,
`DoorThreshold`, and `FarRoom` are approximately 0.8, 0.64, and 0.4.
With the door closed, the corresponding gains are 0.8, 0.224, and 0.14.
The capture checks both the runtime portal multiplier and the applied gain
for each open and closed pair.
