# Making a ship or station

How to turn a model into a ship or station that flies, fights, docks and appears in a scenario. Ships and
stations are the same thing in code: a scene that inherits `ships/Ship.tscn`, with a few flags set
differently. No new code is needed for an ordinary one.

Read first: [content_registry.md](content_registry.md) (content IDs). Copy from these:

| To make a | Look at |
| --- | --- |
| Fighter | `ships/earth alliance/aurora_starfury/` |
| Capital ship | `ships/earth alliance/hyperion/hyperion.tscn` |
| Station | `ships/earth alliance/trade_station/ea_trade_station.tscn` (small, complete) |
| Station with two hangars | `ships/centauri/centauri_trade_station/centauri_trade_station.tscn` |
| Station with launch arms | `ships/earth alliance/babylon 5/babylon_5.tscn` |

## 1. The scene

1. In the editor: **Scene > New Inherited Scene**, choose `ships/Ship.tscn`, save it in its own folder under
   `ships/`. Inherit; don't copy: the base holds the synchronizer, spawners, `Crew`, `Engines`, `Consoles`.
2. Rename the root: that is the name players see.
3. Add the model as a child. The nose points along **-Z** and up is **+Y**. Turn the model node if it faces
   elsewhere, never the root and never in code.
4. One unit is one metre. Scale the model node if needed, never the root: scale changes thrust and physics.
   Check it against its neighbours: a Starfury is 18 x 11 x 11 m, a Hyperion 255 x 299 x 1074 m.

## 2. The root's settings

| Property | Fighter | Capital ship | Station |
| --- | --- | --- | --- |
| `is_capital` | off | on | off |
| `is_station` | off | off | on |
| `has_spawn_points` (players can start here) | off | if wanted | on |
| `ship_class`, `max_health`, `camera_path`, `sensor` | set | set | set |
| `mass`, `inertia` | set | set both | not needed |
| `small_craft_bays` | empty | its bays | its bays |
| `Crew` node's `max_crew` | 1 | set | set |

`max_crew` is 1 in the base scene: forget it and nobody can dock or spawn. For a big ship set `inertia` too
(a solid box: `mass / 12 * (a² + b²)` for each axis); a wrong one spins it absurdly fast. `launch_ship_id` is
what its pilots fly.

## 3. Collision

A hull with no collision shape can't be hit, bumped or docked, and nothing warns you.

- **Fighter**: a few boxes or one convex shape, directly under the root.
- **Capital ship or station**: `StaticBody3D`s below the model, each with a concave shape. The game moves
  them with the ship (`CarriedHull`, or `OrbitRails` for a station in orbit). Leave hangars open: a convex
  hull would seal them.

To make a concave shape from a model, reduced where that costs less than the given metres of accuracy:

```bash
godot --headless --path . -s tools/simplify_collision.gd -- "res://ships/earth alliance/trade_station/ea_trade_station.tscn" 2 "res://ships/earth alliance/trade_station/ea_outpost_fix.glb" ea_outpost_fix2
```

It writes `collision/<model>.shape` beside the model. The node path (last argument) is only read for its scale.

## 4. Rotating sections

Put everything that turns, its collision bodies included, below one `Node3D` with
`ships/rotating_section.gd` (`RotatingSection`) on it, centred on the axis. Set `rpm`; negative turns it the
other way. It turns about the node's Z.

The angle comes from server time, so all machines agree and nothing is sent. The node must not be scaled, and
a script made for another node type won't attach: if a section stands still, look in the output for
"can't be assigned to an object of type". Things that ships dock with or aim at are simplest on the part
that doesn't turn.

## 5. Engines (ships only)

Add instances of `sfx/Thruster.tscn` or `sfx/Thruster_Cold.tscn` under `Engines`.

- Push is `max_force` (newtons) x the thruster node's scale.
- The game sorts thrusters by where they are and point; there is nothing to wire.
- The pilot's damage list names them the same way ("Top left main engine", "Front left side jet"; `ShipPart`), whatever
  the nodes are called. A thruster under a third as strong as the strongest pushing its way is called a jet.
- Turning uses any thruster off the centre of mass, and pushes the ship along too. Pair small ones that
  cancel out, and turn `steers` off on the main engines, if the ship is to turn on the spot.
- **A capital ship that is to dock needs small jets that slow, shift and turn it.** With main engines alone every
  turn adds speed, and a dock takes at most 30 m/s. Copy the Hyperion's `Engines/Jet*`: equal ones at bow and
  stern, the same distance from the middle. Braking jets under 5% of the main engines' push
  (`HelmCapability.FLIP_SHARE`) leave big changes of speed to flip and burn.
- Set the helm's PID gains (`kp` under `PIDS`: turn on Editable Children on the console and its helm). They are 0 in
  the shared scene, and autospin and autobreak do nothing without them.

## 6. Consoles and guns

Instance consoles from `ship_systems/workstations/` under `Consoles`: a cockpit for a fighter; a bridge,
`Helm`, turret consoles, `DeckControl` and `ReadyRoom` for a capital ship; `StationCommand`, `DeckControl`
and `ReadyRoom` for a station; `ShipVendor` for whatever sells ships (a station with stock to spare, or `Ship.sells_ships`);
`Trade` (`console_trade.tscn`) for whatever has a `Market`. For each:

- set `camera_path`, `min_rank` and `priority`;
- turn on **Editable Children** and point its capability's `ship` (and the helm's `system_node_path`) at your
  ship. A `StationCommand` whose `CapabilityCommand.ship` is empty never sends fighters out.

NPCs launch from a carrier with a ready room or deck control. Guns: `ship_systems/weapons/CLAUDE.md`.

## 7. Bays for small craft

A ship in a bay is taken aboard: its crew join the carrier and the ship is gone.

1. Put `ships/earth alliance/hyperion/spawner.gd` on the `Spawner` node.
2. Below it instance `ship_systems/docks/small_craft_bay.tscn` as `Bay1`, `Bay2`, ... and move each node into its
   hangar (ships launch from where the node is). It holds one ship at a time.
3. Turn on **Editable Children**. Give its `CollisionShape3D` a new `BoxShape3D` of this hangar's size (don't edit
   the shared one), no wider or higher than the opening in the hull: a craft bigger than the box is refused ("too
   big for a bay"). Move its `ApproachFront` marker out along the clear way in; NPC pilots fly to it first. Add
   more `Approach*` markers if there is more than one way in.
4. List the bays in the root's `small_craft_bays`.

Launched ships appear in the bay facing the way the carrier faces. Babylon 5's launch arms are its own
`spawner.gd`.

## 8. Docks for capital ships

A capital ship at a dock is held there and stays in the world.

**On the station**: instance `ship_systems/docks/capital_dock.tscn` anywhere on a part that doesn't turn. Its
**-Z points out**, away from the station; ships arrive flying along its +Z. Leave clear space in front for
the longest ship, and beside it for the widest. That is all: deck control finds it. `repair_per_second` is the
share of its hull a ship gets back each second.

**On the ship**: add a `Node3D` with `ship_systems/docks/capital_docking.gd` (`CapitalDocking`) at its docking port,
usually the nose, with the node's -Z pointing out of the ship. A ship without one can't dock.

What happens:

1. The pilot targets the station, presses C and picks **Request docking**. Deck control clears it for a dock or
   queues it. Capital ships and fighters have separate queues.
2. It flies in, within 15 degrees of straight, no more than 40 m off the centre line and under the station's
   `max_docking_speed` (30 m/s). The helm's HUD shows the way (`ui/hud/docking_guide.gd`): slide towards the dot,
   turn towards the diamond, until both are in the ring.
3. When its hull touches the dock it is drawn in, and its engines go off. It is repaired with the station's Machined Parts, and its crew and the
   station's may **Go aboard** the other (same menu).
4. **Request departure**: its crew come back, to the seats they left if free, and it is backed out 100 m, then
   gets its engines back.

Code asks `CapitalDocking.joined(ship, station)` whether two are docked together; trade uses it: a
station trades if its `CargoHold` node (inherited from `ships/space_object.tscn`) has a `capacity_m3` and it has a `Market` (`docking_fee`), with what it wants, holds
and has to spend set in the scenario ([scenarios.md](scenarios.md)); a ship trades if its `CargoHold` has a capacity. Not
there yet: NPCs docking capital ships.

A capital ship whose port is within 5 m of a dock's face when its world is built is held there
(`DockingPolicy.hold_at_docks`): one that was docked when the world was saved, or one a scenario starts docked
(place it with `near_body`, its port on the dock's: "EAS Tradewind" at Io). Don't park a ship loose beside a
station near Io with nobody at the helm: it drifts away, 78 km in 81 minutes. The station rides at a fixed offset
from the gate, which no orbit follows, so no start velocity helps.

A capital ship with an NPC at the helm and nothing else to do holds its place beside a station or gate, wherever
it was left (`HoldStation`; owner, 2026-12-30). `Ship.post` (`ShipPost`) is where it is stationed: a system, a body
and an offset from it, set by a scenario ship's `is_its_post` and saved with the ship, so it outlives its crew. The
helmsman flies there only on a RETURN_TO_POST objective, which nothing gives yet. Tests: `test_capital_holds_station.gd`.

A ship that drops cargo when damaged has a `CargoDump`: [dumped_cargo.md](dumped_cargo.md).

## 9. Orbits and patrols

- A station that orbits something needs a `Node3D` with `ships/orbit_rails.gd` (`OrbitRails`). Leave `body_id`
  empty; the scenario names the body ([star_systems.md](star_systems.md)).
- For NPC patrols add `PatrolRoutes`, a child with `ai/patrol_route.gd`, and `Marker3D` waypoints below that.
  They must clear the hull and any docked capital ship. Without a route the commander makes a ring.

## 10. Put it in the game

1. Give it a content ID in `content/babylon5.cfg`, by `uid://` path, under `[ship]`.
2. Add a `ScenarioShip` to a scenario ([scenarios.md](scenarios.md)): content ID, name, system, place, faction,
   crew. For a station, crew with `console` set sit there; crew with a `wing` are its pilots.
3. For its fighters to patrol it needs an NPC at `StationCommand` and a faction whose doctrine sets
   `station_patrols` or `capital_ship_patrols` (`patrol_doctrine.md`). Use a child faction if it should differ from its parent's.

To hold a station in a fixed place beside another body, give it a body whose parent is that one and an `offset`
in metres. The trade station at Io is `io_station` in `systems/sol/sol.tres`, 50 km from the gate it shares an
orbit with.

## 11. Check it

- Nose along -Z: it flies towards where it looks.
- Fly into the hull, and into the bay. Turn on **Debug > Visible Collision Shapes** if something is odd.
- Sections turn, and the output has no script errors.
- An NPC launches, patrols and lands.

Then add a test. `tests/unit/test_trade_station.gd` covers all of this for a station and is short enough to
copy; `test_capital_docking.gd` covers docks. Run them ([testing.md](testing.md)):

```bash
tests/run.sh trade_station
```
