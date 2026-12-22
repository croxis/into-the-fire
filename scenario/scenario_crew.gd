class_name ScenarioCrew
extends Resource
## One NPC crew member aboard a ScenarioShip.

@export var name := ""
## Faction name. Empty means the ship's faction.
@export var faction := ""
## Rank name in its faction's ladder (Faction.get_ranks). Empty: the lowest.
@export var rank := ""
## The wing of the ship's air group this crew member flies in (a carrier's
## fighter pilot: AirGroups). Empty: in none.
@export var wing := ""
## Console to sit at, relative to the ship (e.g. Consoles/StationCommand).
## Empty leaves the character as a passenger.
@export var console: NodePath
## The ship's captain (economy slice 7a, #35): sets who may use its consoles
## (ShipCaptain). At most one per ship; none: the highest rank aboard.
@export var captain := false
## Leads their faction (Faction.leader_id): approves its waiting spends
## (Economy). At most one per faction. Sandbox: Earthforce's general (owner,
## 2026-12-22).
@export var leader := false
