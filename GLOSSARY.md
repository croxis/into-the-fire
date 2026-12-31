# Into The Fire

The terms this game's code and design use for its own concepts. Terms here are project-specific; general programming words are left out.

## Spaces and places

**Console**:
A spacecraft's crew interface (`Console` in `ship_systems/workstations/`), where a Character works a station's controls. Its capabilities are Helm, Weapons and Command.
_Avoid_: Station (for the interface)

**Space station**:
A station in space, a structure a ship can dock with. Check `Ship.is_station` before assuming a ship is one.
_Avoid_: Console

**Zone**:
One physics and rendering container with its own `World3D`, stepped by `ZoneStepper`. Ships and their crew move between zones with `ZoneTransfer`.

**Star system**:
A zone that represents one star system (`systems/`), holding its ships, bolts and spawners. Its bodies follow Keplerian rails (`addons/kepler/`).

## Play

**Character**:
A crew member, either the player or an NPC, who can be assigned to a console.

**Scenario**:
A set of rules and starting conditions for a world, loaded from `content/scenarios/` (for example `b5:sandbox`).

**Faction**:
A side in a world, found through `Galaxy.factions`. ID 0 means "no faction".

**Objective**:
An order on the ObjectiveBoard that tells NPCs and players what to do (`objectives/`).

**Wing**:
In a carrier's or station's air group, a named group of its pilots (`AirGroups`). A flying wing is a leader and those who follow them, for one mission or one summons (`documentation/wing_leaders.md`, not built yet).

**Wing leader**:
Whoever leads a flying wing: a Lieutenant or higher, by rank and not by a post.
_Avoid_: Wing commander (except for the flag on NPCs who lead wings)

**Merit**:
What a character has earned toward the next rank in one faction.
_Avoid_: XP, experience
