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
| A patrol is over, not yet docked | How to dock: next target and comms; shown every time |
| Then queued for a bay | Wait for a free one |
| Then cleared to dock | Fly slowly into the marked bay, autobreak; shown every time |
| A jump gate is targeted | Comms: request jump |
| In hyperspace | The map, turn, thrust, and what to watch for there |
| In the ready room or flying, for who may summon a wing or leads one | The wing menu, before the rest |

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
| `patrol` (Earthforce, Babylon 5) | Launch, accept a patrol, reach a waypoint, dock |
| `trade` (Interplanetary Expeditions) | Buy goods into a stored shuttle at the Trade console, launch it, dock at another station, sell at its Trade console |
| `raid` (Raiders) | Launch, target a ship, dock |

It ticks itself off, one step at a time, from what the player does. It pays nothing and blocks nothing, goes once
finished, and is remembered per list on the player's computer; Show Help off and on starts it over. A faction gets a
list with `first_steps` in the scenario (`ScenarioFaction`), as the Sandbox's four starts do. Being shot down and
starting again aboard a station isn't docking: only where deck control had cleared the ship to dock counts.

## Controllers

What a gamepad does before the player binds anything (`ui/options/controller_defaults.gd`), by Xbox names:

| Control | Does |
| --- | --- |
| Left stick, LT, RT | Turn, roll left, roll right |
| Right stick up, down | Thrust forward, back |
| D-pad | Slide |
| A, X | Fire |
| RB, LB | Next, previous target; with Y held: next wingman, comms or wing page |
| Y, held | Radial menu |
| B | Trade: open or close (`trading_screen.md`) |
| View (Back) | Hyperspace map: open or close (`star_map.md`) |

A flight stick keeps `project.godot`'s bindings: its buttons and axes differ by maker, and its throttle is the axis
that is a gamepad's right stick sideways. Each gamepad has its set under its own device ID, so both can be plugged in.
Which one a device is goes by its name (`ControllerLayouts`). Bindings the player saved
win: a button they gave something else has no default.

**Radial menu** (`RadialMenu`, action `radial_menu`): hold the button, point with the left stick, D-pad or hat, let go
to pick; let go in the middle to pick nothing. Comms with the target are on the upper half, autobreak (down), autospin
(down left) and aiming at a part (down right) on the lower. The ship flies on, but doesn't turn, roll or slide until
just after it closes. A flight stick has no button for it until the player binds one. The keyboard keeps C.
LB turns to the wing page: summon a wing, or give yours one of six orders, with RB for one wingman at a time
(`wing_leaders.md`). The keyboard has G for that, then 1 to 6.

Code, in `ui/hud/`: `HelpTopics` (what to show when: add a control or moment there), `InputHints` (bindings in
words), `HelpProgress` (the option and the counts), `HelpPanel` (drawing). Test players (`--launch`, `--gun`) don't
use up the player's help.

## Changing the key bindings

Main menu, Options, Set Keybindings (`DeviceBindingsMenu`): a page for keyboard and mouse and one per controller, a
gamepad's as a picture, a flight stick's as a list (issue #95).

- **A new key or button**: press an entry in a list, then the input. After 5 seconds the window stops listening and
  moves to its buttons (Listen again, Clear, Close), so they can be reached without a mouse. On a gamepad's picture,
  press a control and pick what it does.
- **Clear** takes away that one key, or all a gamepad's button does. An action may be left with nothing: the menus
  don't use these actions, so they always work.
- **Already in use**: the game names the actions that have the input and asks. Replace takes it from them, Use for both
  leaves it on all, Cancel (chosen as it opens) changes nothing.
- **What counts as in use**: each direction of an axis is an input of its own, and so is a key with Shift, Alt or Ctrl.
  Two controllers don't clash, but a binding made on a gamepad's picture is for every controller, so it does clash with
  the same button of a flight stick. Flying, the tactical camera and the console may share a key without a question.
- **Reset** brings back the defaults of every device, for cleared actions too.

Saved in `user://player_config.cfg`: an action's inputs in section `InputSettings` (the options addon's), actions left
with nothing in `cleared_actions` in section `input`, because the addon drops an empty list at the next start.

**Flight sticks** are recognised by name, so a stick's bindings follow it whatever its device number is that day.
`stick_numbers` in section `input` says which stick the saved numbers belong to; at the start, and whenever a
controller is plugged in or out, `StickNumbers` renumbers the saved bindings to match. An unplugged stick's bindings
wait for it, and no gamepad gets them.

- Two sticks of the same name are told apart by the order they were plugged in.
- Bindings saved before this list was kept go to the stick that has their number, else to the only stick plugged in,
  else they wait until one of those is so. A stick that has bindings already gets no other stick's.
- A gamepad's page and the question above leave out an unplugged stick's bindings.

**A flight stick's axes** are bound whole: throttle, yaw, pitch and roll are one entry each, for both directions
(`InputBindings.FLIGHT_AXES`), and only an axis can go there. Keys and gamepads keep an entry for each direction. The
window takes the way an axis is moved, not where it is, so a lever can start anywhere. A new axis keeps the direction the
old one had; Direction on the second tab turns it round. An entry that says "Axis 3 + only" has lost its other direction:
choose the axis again.

**How a controller's axes answer** is on the second tab of its page, one row an axis, with a bar showing where the axis is
(line) and what it gives (blue). A flight stick's Direction and Deadzone are in its list too, beside the axis. Saved by
the controller's name, in `axis_tuning` in section `input`.

| Setting | Flight stick | Gamepad | What it does |
|---|---|---|---|
| Deadzone | 3% for axes 1 and 2, 5% for the others | Thumbsticks 15%, triggers 5% | Travel around zero that gives nothing |
| Curve | 1.0 | Thumbsticks 1.5, triggers 1.0 | 1 is even all the way; higher is finer near zero |
| Full at | 100% | 100% | How far to push for full |
| Direction | Normal | Normal; not for triggers | Inverted swaps the axis's two directions |
| Zero at | Middle | - | A lever with one direction has its zero at an end, and works the action on its other end |

- Gamepads had one Invert pitch box before. If it was ticked, a gamepad's left stick up / down starts as Inverted.
- A flight stick's inputs are numbered from 1 (Button 1, Axis 3 +). Godot sends a hat as buttons 12 to 15, so those
  read "Hat up / Button 12": a stick that has both can't use them for different things.
- Godot doesn't say where a lever is until it first moves, so until then it gives nothing.
- Flight axes are read by `AxisTuning.axis`, never `Input.get_axis`, which has one deadzone for all devices (0.5 here).

Code: `ui/options/axis_tuning.gd` and `axis_panel.gd` (how axes answer), `ui/options/input_bindings.gd` (the rules and saving), `stick_numbers.gd`, `binding_conflict_prompt.gd` (the question), and our
scripts over the addon's list and window in `ui/options/scenes/menus/options_menu/input/`.
