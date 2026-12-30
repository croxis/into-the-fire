class_name Scenario
extends Resource
## The starting state of a world: factions, the systems to load, and the ships
## and crew in them. Listed in the content registry (kind "scenario") and turned
## into the world by ScenarioLoader on the server.
##
## Scenarios are text resources (.tres) so they can be reviewed, merged and
## shipped by mods. They describe the same records a save holds (design doc:
## saves), so a save is a scenario's records plus everything changed since.
##
## Things refer to each other by name (factions) or content ID (systems, ships),
## never by node path, so a scenario survives scenes being edited.

@export var title := ""
## Its worlds are kept in saves and continued (saves/; WorldSaver). Off for a
## match that starts fresh every time (owner, 2026-12-19: PvE and PvP).
@export var saved := true
## Credits a player's wallet has the first time they enter one of its worlds.
@export var starting_money := 0
## In creation order. A faction's parent may be listed before or after it.
@export var factions: Array[ScenarioFaction] = []
## Content IDs of the systems to load, e.g. b5:ran.
@export var systems: Array[StringName] = []
@export var ships: Array[ScenarioShip] = []
## Ships that keep coming as the world runs, each on its own countdown
## (Galaxy.arrivals; #60, the Sandbox's Raider carriers). Empty for none.
@export var arrivals: Array[ScenarioArrival] = []
## Planets' and moons' economies, one per body ID (economy slice 5): their
## population and resource tags. A station trades for one by its
## ScenarioShip.economy_body.
@export var bodies: Array[BodyEconomy] = []
## Play-testing rules, by system content ID (they must be in systems), so a
## real system such as Ran stays plain in other scenarios (owner, 2026-12-06):
## systems whose wings fight each other (System.arena), and those where
## players may take any console aboard (System.players_use_any_console).
@export var arena_systems: Array[StringName] = []
@export var any_console_systems: Array[StringName] = []
## Who claims each system: system content ID (it must be in systems) -> faction name.
## Any other is neutral space (System.claimed_by_id). Not saved: applied on every boot.
@export var claimed_systems: Dictionary[StringName, String] = {}
## Metres of hyperspace per light year between stars (owner, 2026-12-13: 30 km,
## so Ran and Sol are 315 km apart, 3.5 minutes at hyperspace's 1.5 km/s). Each
## system is at its star's place (System.star_name, StarPlaces): its gate's ships
## come out there, and one flying up to it opens the gate (BeaconRoute). 0: no
## places but hyperspace_points'.
@export var hyperspace_m_per_ly := 30000.0
## Systems put somewhere else in hyperspace by hand, by system content ID, in
## metres (they must be in systems).
@export var hyperspace_points: Dictionary[StringName, Vector3] = {}
## Players pick which wing of their carrier's air group they join, in the join
## picker (SpawnService.players_pick_wing; owner, 2026-12-15: PvE, later PvP;
## 2026-12-16: Testbox).
## Off: the server puts them in the smallest (the Sandbox).
@export var players_pick_wing := false
## Factions whose players may also start under cover at another side's trade
## stations (UndercoverStart), and the ship they are lent there: faction name ->
## ship content ID (owner, 2026-12-22: the Sandbox's Raiders).
@export var undercover_starts: Dictionary[String, StringName] = {}
## What happens to a destroyed ship's crew (SpawnService.rules); empty for
## the default, respawning aboard the nearest own-side carrier.
@export var respawn: RespawnRules
## Enemy waves through a jump gate (PvE), or null for none: a WaveDirector
## sends them (Galaxy.waves).
@export var waves: WaveRules
