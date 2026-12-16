class_name AirGroups
extends RefCounted
## Every carrier's air group in one world (WorldState.air_groups, server): a
## carrier, by ship ID, holds named wings of pilot IDs (owner, 2026-12-14).
## Wings are units that belong to the ship that flies them; factions stay
## political. Patrols and intercepts a carrier posts go to its air group
## (CrewOrders.can_do).
##
## IDs, not nodes: a pilot keeps their place while they move from carrier to
## fighter and back (a new Character node each time), and the record can be
## saved as it is (to_data). A pilot is in at most one wing.

## {carrier ship ID: {wing name: Array[int] of pilot IDs}}. Dictionaries keep
## their order, so wings stay in the order they were first named.
var _carriers := {}


## Puts [param pilot_id] in [param wing] of [param carrier_id]'s air group,
## taking them out of any other wing first.
func add(carrier_id: int, wing: String, pilot_id: int) -> void:
	remove(pilot_id)
	var wings: Dictionary = _carriers.get_or_add(carrier_id, {})
	var pilots: Array = wings.get_or_add(wing, [] as Array[int])
	pilots.append(pilot_id)


## Takes [param pilot_id] out of their wing, if they are in one. An emptied
## wing keeps its name: the carrier still has it.
func remove(pilot_id: int) -> void:
	for wings: Dictionary in _carriers.values():
		for pilots: Array in wings.values():
			pilots.erase(pilot_id)


## The ship ID of the carrier whose air group [param pilot_id] is in; 0: none.
func carrier_of(pilot_id: int) -> int:
	for carrier_id: int in _carriers:
		for pilots: Array in _carriers[carrier_id].values():
			if pilot_id in pilots:
				return carrier_id
	return 0


## The name of [param pilot_id]'s wing; empty: none.
func wing_of(pilot_id: int) -> String:
	for wings: Dictionary in _carriers.values():
		for wing: String in wings:
			if pilot_id in wings[wing]:
				return wing
	return ""


## The names of [param carrier_id]'s wings, in the order first named.
func wings(carrier_id: int) -> PackedStringArray:
	return PackedStringArray(_carriers.get(carrier_id, {}).keys())


## The pilot IDs in [param wing] of [param carrier_id]'s air group (a copy).
func pilots(carrier_id: int, wing: String) -> Array[int]:
	var out: Array[int] = []
	out.assign(_carriers.get(carrier_id, {}).get(wing, []))
	return out


## The wing of [param carrier_id]'s air group with the fewest pilots, where a
## player who spawns aboard joins (SpawnService, owner 2026-12-15); on a tie,
## the one named first. Empty: the carrier has no air group. Counts are of
## living pilots, since the dead are taken out (SpawnService.on_ship_destroyed).
func smallest_wing(carrier_id: int) -> String:
	var best := ""
	var fewest := 0
	var wings_here: Dictionary = _carriers.get(carrier_id, {})
	for wing: String in wings_here:
		var size: int = wings_here[wing].size()
		if best.is_empty() or size < fewest:
			best = wing
			fewest = size
	return best


## Plain data for a save: [{carrier_id, wings: [{name, pilots}]}].
func to_data() -> Array:
	var out := []
	for carrier_id: int in _carriers:
		var wing_data := []
		for wing: String in _carriers[carrier_id]:
			wing_data.append({"name": wing, "pilots": pilots(carrier_id, wing)})
		out.append({"carrier_id": carrier_id, "wings": wing_data})
	return out


## The air groups [param data] (to_data) describes.
static func from_data(data: Array) -> AirGroups:
	var groups := AirGroups.new()
	for carrier: Dictionary in data:
		var wings: Dictionary = groups._carriers.get_or_add(int(carrier.carrier_id), {})
		for wing: Dictionary in carrier.wings:
			var pilots: Array[int] = []
			for id in wing.pilots:
				pilots.append(int(id))
			wings[String(wing.name)] = pilots
	return groups
