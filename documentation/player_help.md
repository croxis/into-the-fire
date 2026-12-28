# Help for new players

A panel at the bottom right shows the controls that are useful at the moment, by the player's own bindings
(issue #99). It is drawn by the client only (`HudLayer`), the same in a cockpit and at a capital ship's helm.

| Moment | What it shows |
| --- | --- |
| Aboard a carrier, at no console | Take the ReadyRoom |
| In the ready room | Click Launch, and where there is a Trade console, the key that goes to it |
| Flying | Turn, thrust, autobreak, next target |
| A hostile is targeted | Fire, next target, aim at a part of it |
| A ship or station that takes yours is targeted | Comms: request docking |
| A jump gate is targeted | Comms: request jump |
| In hyperspace | Turn, thrust, and what to watch for there |

- **Device**: it names keys, or a controller's buttons, for whichever was used last. Moving the mouse or a
  stick lying slightly off its middle doesn't count. A rebind shows at once. Where a controller has no button for
  something, it says where the radial menu has it, or else shows the key.
- **Going away**: a control goes once it has been used three times (uses within 8 seconds count as one). "Go
  flying" goes after three launches, the hyperspace advice after one trip.
- **Show Help**, in the main menu's options, turns it all off. Turning it on again starts over. It is all kept on the
  player's computer (`user://player_config.cfg`, section `help`), not in the world.

## First-flight checklists

Above the controls, a new player's first few steps (`FirstSteps`), one list per kind of start:

| List | Steps |
| --- | --- |
| `patrol` (Earthforce) | Launch, accept a patrol, reach a waypoint, dock |
| `trade` (Interplanetary Expeditions) | Buy goods into a stored shuttle at the Trade console, launch it, dock at another station, sell at its Trade console |
| `raid` (Raiders) | Launch, target a ship, dock |

It ticks itself off, one step at a time, from what the player does. It pays nothing and blocks nothing, goes once
finished, and is remembered per list on the player's computer; Show Help off and on starts it over. A faction gets a
list with `first_steps` in the scenario (`ScenarioFaction`), as the Sandbox's three starts do. Being shot down and
starting again aboard a station isn't docking: only where deck control had cleared the ship to dock counts.

## Controllers

What a gamepad does before the player binds anything (`ui/options/controller_defaults.gd`), by Xbox names:

| Control | Does |
| --- | --- |
| Left stick, LT, RT | Turn, roll left, roll right |
| Right stick up, down | Thrust forward, back |
| D-pad | Slide |
| A, X | Fire |
| RB, LB | Next, previous target |
| Y, held | Radial menu |
| B | Trade: open or close (`trading_screen.md`) |

A flight stick keeps `project.godot`'s bindings: its buttons and axes differ by maker, and its throttle is the axis
that is a gamepad's right stick sideways. Each gamepad has its set under its own device ID, so both can be plugged in.
Which one a device is goes by its name (`ControllerLayouts`). Bindings the player saved
win: a button they gave something else has no default.

**Radial menu** (`RadialMenu`, action `radial_menu`): hold the button, point with the left stick, D-pad or hat, let go
to pick; let go in the middle to pick nothing. Comms with the target are on the upper half, autobreak (down), autospin
(down left) and aiming at a part (down right) on the lower. The ship flies on, but doesn't turn, roll or slide until
just after it closes. A flight stick has no button for it until the player binds one. The keyboard keeps C.

Code, in `ui/hud/`: `HelpTopics` (what to show when: add a control or moment there), `InputHints` (bindings in
words), `HelpProgress` (the option and the counts), `HelpPanel` (drawing). Test players (`--launch`, `--gun`) don't
use up the player's help.
