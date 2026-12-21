class_name ShipOwnership
extends RefCounted
## Who owns a ship and who may fly it (hangars slice 3, #46; economy design:
## factions own military ships, civilians their own). Plain data, kept on the
## ship (Ship.ownership) and in its record (ObjectRecord.ownership), saved in
## `object_owner` and `object_access` (ObjectSave). AccessRules reads it.
##
## Null on a ship or record means "its faction's, nobody assigned, no home":
## every ship before this slice, and a scenario's. resolve() turns that into
## one of these.

## The faction that owns it (a faction ship); FactionRegistry.NO_FACTION for a
## private ship.
var owner_faction_id := FactionRegistry.NO_FACTION
## The character (pilot ID, WorldIds.next_pilot) that owns it (a private
## ship); 0 for a faction ship.
var owner_pilot_id := 0
## The pilot it is assigned to; 0: nobody (a faction ship: anyone of rank).
var assigned_pilot_id := 0
## The object ID of its home base (the carrier or station it is based at); 0:
## none. A launch from a hangar sets it if it has none.
var home_id := 0
## Pilot IDs its owner (or, #35, its captain) lets fly it.
var allowed := PackedInt64Array()


## A faction ship of [param faction_id], based at [param home_id].
static func for_faction(faction_id: int, home := 0) -> ShipOwnership:
	var o := ShipOwnership.new()
	o.owner_faction_id = faction_id
	o.home_id = home
	return o


## A private ship of the character with pilot ID [param pilot_id].
static func for_pilot(pilot_id: int) -> ShipOwnership:
	var o := ShipOwnership.new()
	o.owner_pilot_id = pilot_id
	return o


## [param ownership], or for an unset one (null) a faction ship of
## [param faction_id].
static func resolve(ownership: ShipOwnership, faction_id: int) -> ShipOwnership:
	return ownership if ownership else for_faction(faction_id)


## Whether a character owns it, not a faction.
func is_private() -> bool:
	return owner_pilot_id != 0


func copy() -> ShipOwnership:
	var o := ShipOwnership.new()
	o.owner_faction_id = owner_faction_id
	o.owner_pilot_id = owner_pilot_id
	o.assigned_pilot_id = assigned_pilot_id
	o.home_id = home_id
	o.allowed = allowed.duplicate()
	return o
