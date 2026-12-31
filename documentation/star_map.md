# The hyperspace map and courses

Built for GitLab #109; owner's decisions 2026-12-31. Code: `ship_systems/nav_beacon/nav_charts.gd` (`NavCharts`,
`Galaxy.charts`), `beam_routes.gd` (`BeamRoutes`, the shortest way along beams), `ui/map/` (`StarMapScreen`,
`StarMapLayout`), `ui/hud/course_marker.gd` (`CourseMarker`).

## The map

M, or View (Back) on a gamepad, opens and closes it (action `star_map`). The next and previous target keys change the view.

| View | Shows |
| --- | --- |
| Star map (the default) | Real directions, long distances drawn shorter |
| True distances | The stars seen from above, to scale |
| Transit map | Only what is joined to what, on straight and diagonal lines |

- The last view used is kept on the player's computer.
- Star colours and the names under them are the top-level faction that claims the system. A star crossed out has no gate.
- A dashed "Uncharted" star is where a known beam leads, in a system the player's side has not explored.
- Picking a star shows the way and the time of each leg at the speed limit. Picking it again, or Set course, makes it
  the course.
- A keyboard still flies the ship while the map is open. A gamepad works the map instead.

## The course

Guidance only: nothing flies the ship. A hexagon marks the next beacon to fly to, and the ring of the beam that goes there
is thicker, in the same colour. Both vanish while the ship receives no beam and is in no beacon's halo, and come back
with the signal. The course itself stays until the player arrives, clears it or picks another.

The gate of a beacon that is only passed stays shut for that player, so that nobody is pulled out half way. Changing the
course to that beacon opens it. Without a course gates open as before.

## Rules for changing it

- The server makes each player's chart from what their top-level faction may know, and sends it again when it changes (looked at
  twice a second). An unexplored system is sent without its name, owner or gate; what lies beyond it isn't sent at all.
- Exploration is not built: every system counts as explored. `NavCharts.unexplored` is where it goes.
- The client asks for a course; the server accepts only stars on the chart it sent.
- Beams are laid when the world is built. A gate that is lost shows on the map, but its beacon and beams stay.

## Not built

- NPCs still fly straight at the beacon they want, not leg by leg.
- Asking a gate to open without a course, and "take the first gate" (the table in #109).
