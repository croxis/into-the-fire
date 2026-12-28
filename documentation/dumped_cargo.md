# Dumped cargo

Damaged cargo ships drop cargo that anyone may pick up, as in X4 (#62; owner, 2026-12-22 and 2026-12-23). Code:
`ship_systems/cargo/` (`CargoDump` on the ship, `DumpedCargo` on the container); tests:
`tests/unit/test_cargo_dump.gd`, `test_dumped_cargo.gd`, `test_dumped_cargo_save.gd`.

## The owner's rules

- **Who drops it**: ships whose scene has a `CargoDump` node: the freighter, the cargo shuttle and the Raider
  carrier. Warships keep their crews' supplies in a fight; stations never dump.
- **When and how much**: below 50% hull, then a tenth of its cargo for each further tenth of hull lost, a container
  each time (one hit through several tenths: one container). Stop shooting and it stops.
- **Destroyed**: half of what is still aboard is left in one container, the rest burns. Sparing the ship pays more. Lost in
  hyperspace, it leaves nothing (owner, 2026-12-28).
- **The container** is nobody's and not marked stolen. It hangs still beside the body it was dropped near.
- **Picking up**: target it, press C, **Pick up**; within 500 m of the ship's hull and under 50 m/s beside it. The
  ship takes what fits and leaves the rest.
- **It lasts** 30 minutes of game time, then it is gone with its goods.
- **Hulls** were raised with it: freighter 500, cargo shuttle and Starfury 200. All had 100, which one Starfury shot
  away in 1.3 s.

## Choices made while building it

- The most valuable goods for their room are taken first. Everyone who senses a container sees what is in it.
- Shots and ships pass through a container: it appears beside the ship that drops it, and would push it.
- A fighter's sensors see one from 20 km, 10 km in hyperspace (`em_output_base`, a placeholder).
- The freighter got the cargo shuttle's sensors. It had none, so alone it could never see a container to target it.
- Ships in older saves keep the share of their hull they had (`content/migrations/raise_small_hulls.gd`).

## How it works

- Goods only move from one `CargoHold` to another, on the server, within one call: never copied.
- Containers are placed by the clock on every machine (`OrbitRails`), so they need no snapshots. They are sent only
  to players whose side senses them, like any object (fog of war).
- They are saved in the same transaction as the ships' holds (save format 17), so a crash takes ship and container
  back to the same moment. Never journal a drop or a pickup on its own. A container that is gone leaves no row.
- NPC code (#63, #64) can call `DumpedCargo.refusal_for(ship)` and `pick_up(ship)`; no NPC does yet.
- Cost, headless on the owner's PC, 2026-12-23: 100 containers add about 0.2 ms to a tick (16.7 ms budget). The
  sensor scan, every 0.5 s, grows as ships x objects: with 6 ships there, 3 ms at 200 containers and 9 ms at 400.
  So there is no limit on them: 100 is some 17 cargo ships lost within half an hour.

To make another ship drop cargo, add a child `Node3D` with `ship_systems/cargo/cargo_dump.gd` to its scene.

Not there: dropping cargo on purpose, a model for the container (a plain box now), the hold on the helm's HUD.
