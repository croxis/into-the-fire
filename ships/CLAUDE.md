# ships/

Loaded when working in `ships/`. Project-wide rules are in the top-level `CLAUDE.md`. Two topics are rules
files of their own, loaded when you open a file their `paths:` list; read them yourself before planning work
on these:

- `.claude/rules/ship-netcode.md`: own-ship prediction, corrections, snapshots of other ships.
- `.claude/rules/docking-hangars.md`: docking, deck control, launches, hangars, ship ownership and captains.

## What is where

Here: the assembled ships, `Ship.gd` and `SpaceObject` (`space_object.gd`: what every object has; `Ship` adds
flight; its header lists its parts), and the parts with no folder of their own yet: `crew.gd` (who is aboard, what
they ask of the ship and its captain), `comms.gd` (docking and escort requests, and answers), `ship_captain.gd`,
`cockpit_displays.gd` (a cockpit's screens run only for the player aboard: put a new one right under the ship),
`ship_sensors.gd` (emissions, size and detection maths for fog of war, `network/CLAUDE.md`). The rest are in
`ship_systems/`:

- `flight/`: engines, `FlightIntegrator`, thrust, mass and collisions in flight (its `CLAUDE.md`).
  Read it before changing `Ship.gd` or a ship's scene: place ships with `place()`, never scale them (it changes
  thrust), and give one that can be knocked jets for pitch, yaw and roll.
- `netcode/`: prediction, snapshots, and which clients a ship exists on (`ship_interest.gd`, `network/CLAUDE.md`).
- `docks/`: docking and deck control. `hangars/`: stored ships, their upkeep, launch (`ship_launch.gd`: server, a
  player launching from a carrier, `ShipCrew.request_launch`) and sale.

## Shared textures

`shared_textures/` holds the textures that more than one model uses. Their `.glb` files name them by a relative
`uri`; Godot loads those as they are. An image embedded in a `.glb` is extracted again beside it at every import
(`gltf/embedded_image_handling=1`), so a new or re-exported model with embedded copies brings the copies back:
point its images at `shared_textures/` before adding it.

## Health

`Ship.health` starts at the scene's `max_health` (set in `_ready`; a client's spawn carries the server's).
Only the server destroys a ship at zero, once (`destroy`); clients see it despawn. Systems have their own
health: `ship_systems/CLAUDE.md`.
