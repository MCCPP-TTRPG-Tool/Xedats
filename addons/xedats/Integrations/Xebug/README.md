# Xebug Integration (built-in provider)

Xedats ships an optional provider adapter for
[Xebug](https://github.com/XenoLoaf/Xebug) 1.1.0. It is inert unless Xebug is
installed **and** a `XebugConsole` instance is created.

## How discovery works

Xebug's console scans addon roots once at initialization, looking for exactly:

```text
res://addons/*/xebug_provider.tres
```

Xedats provides:

```text
res://addons/xedats/xebug_provider.tres
res://addons/xedats/Integrations/Xebug/xedats_xebug_provider.gd
```

The manifest declares provider id `xedats` and priority `200`. Xebug loads the
provider script, calls `is_available()`, then calls `register(console)` if it
returns true. On console teardown Xebug calls the optional `shutdown()`.

Activation is owned by Xebug. Xedats never calls `XebugConsole.instance()` from
its own startup code, so installing Xedats alone does not create a console or a
command surface.

## Compatibility

The provider script has no static `XebugConsole` or `XebugModule` references. It
talks to the console through `Object.call()` and therefore parses and runs when
Xebug is absent. The core Xedats addon remains zero-dependency.

The manifest's first external resource points at Xebug's
`xebug_provider_manifest.gd`. That is expected: the manifest is only scanned and
loaded when Xebug exists. If Xebug is installed under a different addon folder
name, update that one path (or use the shipped UID reference).

## Activation checklist

1. Xedats is installed at `res://addons/xedats/`.
2. Xebug is installed under `res://addons/` (current release: `res://addons/xebug/`).
3. Something in the project creates the console, for example:

   ```gdscript
   var console: Node = XebugConsole.instance()
   ```

4. Run `providers` in the console; `Xedats` should appear in the list.

## Commands

All commands use the `xedats.*` namespace and report provider `Xedats`.

| Command | Usage | Notes |
|---|---|---|
| `xedats.status` | `xedats.status` | Health, pool counts, capacity metrics, bus and event counts |
| `xedats.buses` | `xedats.buses [bus]` | List all buses or inspect one |
| `xedats.events` | `xedats.events [event]` | List events or inspect one event's stats |
| `xedats.players` | `xedats.players` | Active 3D and 2D player routes |
| `xedats.player.inspect` | `xedats.player.inspect <index\|path\|name>` | Player properties and route |
| `xedats.player.route` | `xedats.player.route <player> <bus>` | Direct bus swap |
| `xedats.player.category` | `xedats.player.category <player> <category>` | Route through a category bus |
| `xedats.category.mute` | `xedats.category.mute <category>` | Mute a category |
| `xedats.category.unmute` | `xedats.category.unmute <category>` | Unmute a category |
| `xedats.category.toggle` | `xedats.category.toggle <category>` | Toggle a category mute |
| `xedats.volume` | `xedats.volume <category> [0..1]` | Get or set linear category volume |
| `xedats.state.save` | `xedats.state.save` | Persist audio state |
| `xedats.state.load` | `xedats.state.load` | Restore audio state |
| `xedats.state.reset` | `xedats.state.reset --confirm` | Destructive; requires `--confirm` |
| `xedats.trigger` | `xedats.trigger <event> [x y z]` | Marked `risky` |
| `xedats.info` | Alias for `xedats.status` | Registered only when aliases are supported |

## Migration from `XedatsConsoleModule`

`packages/XedatsConsoleModule/` is deprecated. The built-in provider replaces it:

- No manual `XedatsConsoleModule.new()` / `add_child()` setup is required.
- No autoload is required.
- No bare `audio` command is registered.
- `xd.panel`, `xd.overlay`, `xd.trace`, `xd.status`, `xd.refresh`, and `xd.feed`
  are obsolete. Their backing `XedatsDebugTool` no longer exists in Xebug 1.1.0.
- `audio list_buses` becomes `xedats.buses`.
- `audio list_events` becomes `xedats.events`.
- `audio toggle_category` becomes `xedats.category.toggle`.
- `audio inspect_player` becomes `xedats.player.inspect`.
- `audio route_test` becomes `xedats.player.route`.

Any project still instantiating the old module should remove that setup. Keeping
the package on disk is harmless, but its commands are not registered by Xedats.

## Testing

Provider-only tests (no Xebug):

```bash
godot --headless --path /tmp/xedats-only --editor --quit
godot --headless --path /tmp/xedats-only \
  res://addons/xedats/Tests_Xebug/xedats_xebug_provider_test.tscn
```

With Xebug present, create a project containing both `addons/xedats` and
`addons/xebug`, then instantiate `XebugConsole`, execute `xedats.status`, and
check `providers` includes `Xedats`.
