class_name WorldState
extends RefCounted
## A world's data as a record, apart from its scene nodes: the part saves and
## the journal will serialize, and that tests can build with no nodes at all.
## Galaxy holds one (Galaxy.state). What lives in nodes (systems, ships, crew)
## and per-machine or per-session state (views, clocks, interest) stay out.
##
## Not serialized yet: the save format is still to be built.

## Server: objective [param id] is over and off the board, whichever board that is: a
## restart or a save replaces it (WorldHappenings.objective_closed).
signal objective_closed(id: int, state: Objective.State)

## The world's name (a server's game name).
var game_name := "default"
## What this world's chance comes from where every machine must get the same
## (hyperspace's currents): set for a new world, kept when it restarts, sent to
## clients. 0: not set.
var world_seed := 0
## Every faction in this world. Clients hold a copy from the server's snapshot
## (WorldReplicator); it is replaced as a whole, never patched from client data.
var factions := FactionRegistry.new()
## Ship, pilot and objective IDs: never reused, so they come from the world.
## Replacing it (a new world) hands the new counter to the objective board too.
var ids := WorldIds.new():
	set(value):
		ids = value
		if objectives:
			objectives.ids = value
## How orders pass down the chain of command (server). Each board is told its
## world: rewards are paid from its economy.
var objectives := ObjectiveBoard.new(ids):
	set(value):
		objectives = value
		objectives.world = weakref(self)
## Server: each carrier's air group, its named wings of pilots (AirGroups).
## Not sent to clients yet: only the server's orders read it.
var air_groups := AirGroups.new()
## Server: the players this world knows (logins). Empty on clients.
var players := PlayerRecords.new()
## Server: the ranks players have earned (Merit), by player ID, then faction name
## -> rank name. Dying starts a new pilot, at this rank.
var promotions: Dictionary[int, Dictionary] = {}
## Server: players' merit (Merit, which alone changes it), by player ID, then faction name
## -> Merit.Record.
var merit: Dictionary[int, Dictionary] = {}
## Server: the wings somebody leads now, by LedWing.id (LedWings, which alone changes them).
var led_wings: Dictionary[int, LedWing] = {}
## Server: the content migrations applied to this world, by name, in the
## order they ran (ContentMigrations, saves #40). A new world has every known one.
var migrations: Array[StringName] = []
## Server: the world's money: accounts, transfers, faction spending rules.
## Not sent to clients yet.
var economy := Economy.new()
## Server: when the scenario's recurring ships come next (ShipArrivals), by
## ScenarioArrival.name, and when a side may raid next (CommanderRaid.clock_of).
var arrivals: Dictionary[String, ArrivalClock] = {}
## Server: goods on their way between stations with no ship (TimedFreight).
var freight: Array[TimedFreight.Load] = []
## Server: the character with a pilot ID, or null: func(pilot_id) -> Character.
## Galaxy's search of its zones; not set, no pilot is found.
var find_pilot: Callable


## Sets the rank player [param player_id] has earned in faction [param faction_name]; "": none.
func promote(player_id: int, faction_name: String, rank_name: String) -> void:
	if rank_name:
		promotions.get_or_add(player_id, {})[faction_name] = rank_name
	elif promotions.has(player_id):
		promotions[player_id].erase(faction_name)


## The rank player [param player_id] has earned in faction [param faction_name], or "".
func promoted_rank(player_id: int, faction_name: String) -> String:
	return promotions.get(player_id, {}).get(faction_name, "")


func _init() -> void:
	objectives.world = weakref(self)  # The setter doesn't run for a first value.
