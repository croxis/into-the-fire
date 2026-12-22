class_name ShipOwnership
extends RefCounted
## Who owns a ship and who may fly it (hangars slice 3, #46; economy design:
## factions own military ships, civilians their own). Plain data, kept on the
## ship (Ship.ownership) and in its record (ObjectRecord.ownership), saved in
## `object_owner`, `object_owner_player`, `object_access` and
## `object_access_players` (ObjectSave). AccessRules reads it.
##
## Null on a ship or record means "its faction's, nobody assigned, no home":
## every ship before this slice, and a scenario's. resolve() turns that into
## one of these.

## The faction that owns it (a faction ship); FactionRegistry.NO_FACTION for a
## private ship.
var owner_faction_id := FactionRegistry.NO_FACTION
## The NPC (pilot ID, WorldIds.next_pilot) that owns it (a private ship); 0
## otherwise.
var owner_pilot_id := 0
## The player (player ID) that owns it (a private ship); 0 otherwise. A player
## owns by player ID, which outlives each life, as their wallet does: a ship
## kept in a hangar is still theirs after they die and respawn (owner
## 2026-12-22; a destroyed one is gone).
var owner_player_id := 0
## The pilot it is assigned to; 0: nobody (a faction ship: anyone of rank).
var assigned_pilot_id := 0
## The object ID of its home base (the carrier or station it is based at); 0:
## none. A launch from a hangar sets it if it has none.
var home_id := 0
## Pilot IDs (NPCs) its owner lets fly it; on a ship with a captain (economy
## slice 7a, #35) also its crew list: who may use its consoles under
## CREW_LIST, and at any rank under RANK.
var allowed := PackedInt64Array()
## The same for players, by player ID: kept across their lives (allow, allows).
var allowed_players := PackedInt64Array()

## Who of the ship's side may use its consoles (economy slice 7a, #35; owner
## 2026-12-22), set by its captain (ShipCaptain): anyone in the faction (as
## before), members of access_min_rank or higher, or the crew list only.
enum Access { FACTION, RANK, CREW_LIST }

## The captain's pilot ID; 0: none yet (ShipCaptain.captain_of finds one).
var captain_pilot_id := 0
## Who may use its consoles (Access).
var access := Access.FACTION
## Under RANK, the lowest rank let in, on the owning faction's ladder.
var access_min_rank := 0


## A faction ship of [param faction_id], based at [param home_id].
static func for_faction(faction_id: int, home := 0) -> ShipOwnership:
	var o := ShipOwnership.new()
	o.owner_faction_id = faction_id
	o.home_id = home
	return o


## A private ship of the NPC with pilot ID [param pilot_id].
static func for_pilot(pilot_id: int) -> ShipOwnership:
	var o := ShipOwnership.new()
	o.owner_pilot_id = pilot_id
	return o


## A private ship of [param who]: a player by player ID, an NPC by pilot ID.
static func for_owner(who: Character) -> ShipOwnership:
	if who.is_player():
		var o := ShipOwnership.new()
		o.owner_player_id = who.get_player_id()
		return o
	return for_pilot(who.pilot_id)


## [param ownership], or for an unset one (null) a faction ship of
## [param faction_id].
static func resolve(ownership: ShipOwnership, faction_id: int) -> ShipOwnership:
	return ownership if ownership else for_faction(faction_id)


## Whether a player or an NPC owns it, not a faction.
func is_private() -> bool:
	return owner_pilot_id != 0 or owner_player_id != 0


## Whether [param who] owns it: the player, in any life, or the NPC.
func owned_by(who: Character) -> bool:
	if who == null:
		return false
	if who.is_player():
		return owner_player_id != 0 and owner_player_id == who.get_player_id()
	return owner_pilot_id != 0 and owner_pilot_id == who.pilot_id


## Whether [param who] is let in (allowed, allowed_players).
func allows(who: Character) -> bool:
	if who == null:
		return false
	return who.get_player_id() in allowed_players if who.is_player() else who.pilot_id in allowed


## Lets [param who] in: a player by player ID, an NPC by pilot ID.
func allow(who: Character) -> void:
	if who.is_player():
		if who.get_player_id() not in allowed_players:
			allowed_players.append(who.get_player_id())
	elif who.pilot_id not in allowed:
		allowed.append(who.pilot_id)


func copy() -> ShipOwnership:
	var o := ShipOwnership.new()
	o.owner_faction_id = owner_faction_id
	o.owner_pilot_id = owner_pilot_id
	o.owner_player_id = owner_player_id
	o.assigned_pilot_id = assigned_pilot_id
	o.home_id = home_id
	o.allowed = allowed.duplicate()
	o.allowed_players = allowed_players.duplicate()
	o.captain_pilot_id = captain_pilot_id
	o.access = access
	o.access_min_rank = access_min_rank
	return o
