extends Resource
class_name Faction

const SUCCESSOR_WANTED := -1

@export_category("Faction Data")

@export var relations := {} # These are $Factions: +-10 scale
@export var accept_players := false
## What a player does in it, for the join screen; may be empty. Sent to clients. Not
## saved: the scenario's, on every boot, as the doctrine is.
@export var description := ""
## Its players are assigned a fighter, and below any_craft_rank fly only that and their own
## ships (AssignedFighter, AccessRules). This faction's own: not passed on to those below it. Sent to clients; not
## saved, as the description.
@export var military := false
## Its place among the few starts a new player is shown first on the join screen, from 1;
## 0: not one of them. Sent to clients; not saved, as the description.
@export var track := 0
## The checklist a new player of it gets on their first flight (FirstSteps.LISTS); empty:
## none. Sent to clients; not saved, as the description.
@export var first_steps := &""
## The rank its players join at, by name in its ladder; empty: the lowest. Server only, not saved.
var starting_rank := ""
## In a military, the rank from which its players may take any unassigned craft of their side
## (takes_any_craft), by name in its ladder; empty: none may. Server only, not saved.
var any_craft_rank := ""
## What its players earn merit for and the ranks it brings (Merit); null: none. Server only,
## from the scenario, not saved, not inherited.
var merit_rules: MeritRules
## Who may summon a wing and what it costs (LedWings); null: nobody. Server only, not saved, not
## passed on to child factions.
var wing_rules: WingRules
@export var accept_children := false
@export var faction_id: int
@export var member_ids: Array[int] = []
## The NPC who leads it (a pilot ID), from the scenario. A player leader stands in for them:
## ask led_by, not this.
@export var leader_id: int
## The player who leads it (a player ID, so in every life of theirs; FactionLeaders, #102);
## 0: none, SUCCESSOR_WANTED: one left, and the next of its players to log in leads.
var leader_player_id := 0
@export var active := true

# Reference to a parent guild resource to represent hierarchy (can be null)
@export var parent_faction: Faction = null
var top_faction: Faction:
	get:
		if parent_faction:
			return parent_faction.top_faction
		return self

@export var doctrine: FactionDoctrine
## Its rank ladder, lowest first: a character's rank is an index into its
## faction's ladder (Character.rank), and consoles name a minimum
## (Console.min_rank). Empty: it uses the nearest ladder above it (get_ranks),
## so child factions share their parent's. Sent to clients.
@export var ranks := PackedStringArray()
## The short form of each of `ranks`, put in front of a character's name
## (Character.titled_name): "Lt" for Lieutenant. Empty, or "" for one rank: no title.
## Goes with its own ladder: a faction that uses its parent's uses these too. Sent to clients.
@export var rank_titles := PackedStringArray()
## Kept out of its top-level faction's shared picture (fog of war): its ships
## and what they detect are seen by this faction and those below it, not by the
## rest of the side. One-way: it still sees the shared picture. Server only
## (not sent to clients); changed through FogOfWar.check_exclusion_change.
@export var excluded_from_picture := false

## The FactionRegistry this faction belongs to (set by the registry).
## Weak because the registry already holds the faction: two strong references to
## each other would form a cycle, and neither would ever be freed.
var registry: WeakRef

# Variables only needed by the server
var detected_ships: Array[Ship] = []:   # Make sure to include ships owned by the faction
	get:
		if parent_faction:
			return parent_faction.detected_ships
		else:
			return detected_ships

# For now just hold owned ships in the top level faction
# TODO: Have better ownership tracking
## Server only: the ships hostile to this faction its side last saw
## (ThreatAssessment.observe), by ship ID: {"seen": seconds, "body": StringName,
## "position": Vector3 from that body (ThreatAssessment.place_of), "system": name}. This faction's own, not the top faction's:
## relations can differ within a side.
var contact_memory := {}
## Server only: the hostiles this faction remembers in each system, long after
## contact_memory lets them go: system name -> ship ID -> {"seen", "local"}
## (ThreatMemory, which alone changes it).
var system_threats := {}
## Server only: the hostile small craft this faction remembers in hyperspace: ship ID ->
## when it was last seen, seconds (ThreatMemory, which alone changes it).
var hyperspace_threats := {}
## Server, a top faction that raids: when it last saw a cargo ship on its way to each raiding
## place, and when a carrier of its own last was there (CommanderProwl), ticks by the place's key. Not saved.
var cargo_seen := {}
var prowled := {}
## Server only: other sides' markets as this side last saw them, a top-level
## faction's: station ID -> Market.offers (MarketMemory, which alone changes it).
var market_memory := {}

## Server only: a trading company (ScenarioFaction.based_at; owner, 2026-12-25): the ship_id of
## the station it is based at, another faction's, and how many ships its NPCs fly
## (CompanyTrade). 0: no company. Not saved: the scenario's, on every boot, as the doctrine is.
var base_id := 0
var fleet_size := 0
## Server only: other sides' stations (ship_id) its players may start and come back at besides
## their own side's (ScenarioFaction.starts_at, #89). Its NPCs don't. Not saved, as base_id.
var start_ids: Array[int] = []
## Server only: its players start only with its own, or those below it, and at start_ids
## (ScenarioFaction.starts_with_own; SpawnService.own_starts). Not saved, as base_id.
var starts_with_own := false

var owned_ships: Array[SpaceObject] = []:
	get:
		if parent_faction:
			return parent_faction.owned_ships
		return owned_ships


## Server: whether it is a trading company (base_id).
func is_company() -> bool:
	return base_id != 0


func is_a_parent(possible_parent_faction: Faction) -> bool:
	var current_parent: Faction = parent_faction
	while current_parent:
		if current_parent == possible_parent_faction:
			return true
		current_parent = current_parent.parent_faction
	return false  # Reached the top of the tree.


## Direct child factions, found through the registry. Empty if this faction
## isn't in a registry.
func get_children() -> Array[Faction]:
	var r: FactionRegistry = registry.get_ref() if registry else null
	if r == null:
		var none: Array[Faction] = []
		return none
	return r.children_of(self)


## This faction's doctrine, or the nearest one above it (a child faction
## follows its parent's), or null.
func get_doctrine() -> FactionDoctrine:
	var f := self
	while f:
		if f.doctrine:
			return f.doctrine
		f = f.parent_faction
	return null


## This faction's rank ladder, or the nearest one above it, lowest first; empty
## when none of them has one.
func get_ranks() -> PackedStringArray:
	var f := _ladder_owner()
	return f.ranks if f else PackedStringArray()


## The nearest faction with a rank ladder, from this one up, or null.
func _ladder_owner() -> Faction:
	var f := self
	while f and f.ranks.is_empty():
		f = f.parent_faction
	return f


## The name of rank [param index] in this faction's ladder, or "" (none, or
## off the ladder).
func rank_name(index: int) -> String:
	var ladder := get_ranks()
	return ladder[index] if index >= 0 and index < ladder.size() else ""


## The short form of rank [param index] in this faction's ladder ("Lt"), or "" (none).
func rank_title(index: int) -> String:
	var f := _ladder_owner()
	return f.rank_titles[index] if f and index >= 0 and index < f.rank_titles.size() else ""


## The rank its players join at, as an index into its ladder.
func starting_rank_index() -> int:
	return maxi(0, get_ranks().find(starting_rank))


## Server: whether rank [param rank] of its ladder is high enough for any_craft_rank.
func takes_any_craft(rank: int) -> bool:
	var from := get_ranks().find(any_craft_rank) if any_craft_rank else -1
	return from >= 0 and rank >= from


func add_member(pilot: Character) -> void:
	if pilot.faction and pilot.faction != self:
		pilot.faction.remove_member(pilot)
	pilot.faction_id = faction_id
	if pilot.pilot_id not in member_ids:
		member_ids.append(pilot.pilot_id)


## Whether [param who] leads it: the player who does, else its NPC leader.
func led_by(who: Character) -> bool:
	if who == null:
		return false
	if leader_player_id > 0:
		return who.get_player_id() == leader_player_id
	return leader_id != 0 and leader_id == who.pilot_id


## A leader who leaves leads no more; a player's post then waits for a successor.
func remove_member(pilot: Character) -> bool:
	if leader_player_id > 0 and led_by(pilot):
		leader_player_id = SUCCESSOR_WANTED
	if leader_id == pilot.pilot_id:
		leader_id = 0
	member_ids.erase(pilot.pilot_id)
	pilot.faction_id = FactionRegistry.NO_FACTION
	return true


func _on_fleet_ship_detected(ship: Ship):
	if parent_faction:
		parent_faction._on_fleet_ship_detected(ship)
	elif ship not in detected_ships:
		detected_ships.append(ship)


func _on_fleet_ship_sensor_lost(ship: Ship):
	detected_ships.erase(ship)

func add_ship(ship: SpaceObject) -> bool:
	if ship not in owned_ships:
		owned_ships.append(ship)
		return true
	return false

func remove_ship(ship: SpaceObject) -> bool:
	if ship in owned_ships:
		owned_ships.erase(ship)
		return true
	return false
