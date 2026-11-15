# Xedats Console Module (DEPRECATED)

> **DEPRECATED — use the built-in Xebug provider instead.**
>
> Xedats now ships `addons/xedats/xebug_provider.tres`, which Xebug 1.1.0
> discovers automatically. Do not add this module to new projects.
>
> - The `xd.*` commands are obsolete; their backing `XedatsDebugTool` no longer
>   exists in Xebug 1.1.0.
> - The bare `audio` command is superseded by the `xedats.*` namespace.
> - This package is retained only for source compatibility.
>
> See `addons/xedats/Integrations/Xebug/README.md` for the current integration.

Runtime command bridge module for installing package-owned commands into a host command console.

## Purpose

This package contains a concrete command set and a registration layer for exposing it through a host command console.

## Commands owned by this module

- `xd.panel <on|off|toggle>`
- `xd.overlay <on|off|toggle>`
- `xd.trace <on|off|toggle>`
- `xd.status`
- `xd.refresh`
- `xd.feed <subcommand...>`
- `audio <list_buses|list_events|toggle_category|inspect_player|route_test> [args]`

## Lifecycle

- Instantiate `XedatsConsoleModule` after the host command console is available.
- The module registers commands in `_ready()`.
- The module unregisters its commands in `_exit_tree()`.

## Requirements

A compatible host console must be present at runtime. `Xebug` (the XenoLoaf debug console) is the supported host. Any console that implements the same `register_command` / `unregister_command` contract is also compatible.

## Notes

This is a runtime bridge module, not a generic console package. It adds no console UI of its own.
