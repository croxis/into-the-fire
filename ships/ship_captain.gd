class_name ShipCaptain
extends RefCounted
## A faction ship's captain and who may use its consoles (economy slice 7a,
## #35; owner 2026-12-22). Kept on the ship's ShipOwnership: captain_pilot_id,
## access, access_min_rank, and the crew list (allowed).
##
## - Captain: the one named (a scenario, the faction's leader, or the last
##   captain handing over). None, or one who died or left the ship's side: the
##   highest-ranked member of its side aboard becomes captain, and stays until
##   replaced (owner). Found lazily, when someone asks (captain_of).
## - Access (owner): anyone in the faction (the default, so nothing changes
##   until a captain sets it), members of a rank or higher, or the crew list
##   only. It gates players taking consoles (Console.refusal). The ready room
##   stays open, so anyone may still launch; NPC crew are the ship's own and
##   are never locked out (my reading: a crew list of players only would leave
##   a capital ship with no crew). Console ranks still apply: "the takeover
##   rules settle conflicts by rank".
## - Changes come from the captain (the leader may also name a captain), as
##   requests checked here; Ship.crew.request_set_access, request_crew_list and
##   request_make_captain take who asks from the connection.
## - Clients aboard get view() (Ship.crew._receive_access_view), so the console list
##   greys what the server would refuse (apply_view).


## Whether [param ship] has a captain: a capital ship or station (my reading
## of "faction ship": a fighter or shuttle is flown, not crewed, and its
## ownership's allowed list is who may launch it, AccessRules).
static func has_captain(ship: Ship) -> bool:
	return ship.is_capital or ship.is_station


## The captain of [param ship] (server): the one named if alive and of its
## side, else the highest-ranked member of its side aboard, who is named now.
## Null when there is none (and nobody of its side aboard).
static func captain_of(ship: Ship) -> Character:
	if not has_captain(ship):
		return null
	var o := ship.ownership
	var zones := _zones(ship)
	if o and o.owner_player_id != 0:
		return zones.player_character(o.owner_player_id) if zones else null  # Its owner, in this life.
	var named := 0 if o == null else (o.owner_pilot_id if o.is_private() else o.captain_pilot_id)
	if named != 0:
		var c := zones.character_by_pilot_id(named) if zones else null
		if c and (o.is_private() or _of_side(ship, c)):
			return c
	if o and o.is_private():
		return null  # A private ship's owner is its captain, alive or not.
	var best: Character = null
	var ladder := _ladder(ship)
	for c in ship.get_crew():
		if c.is_queued_for_deletion() or not _of_side(ship, c):
			continue
		if best == null or Console.rank_on(c, ladder) > Console.rank_on(best, ladder):
			best = c
	if best:
		_own(ship).captain_pilot_id = best.pilot_id
	elif o:
		o.captain_pilot_id = 0
	return best


## Why the player [param who] may not use [param ship]'s consoles under its
## captain's access, or "" when they may. Reads only the stored ownership, so a
## client shown the view (apply_view) answers as the server does.
static func access_refusal(ship: Ship, who: Character) -> String:
	var o := ship.ownership
	if o == null or o.is_private() or not who.is_player() or not has_captain(ship):
		return ""
	if who.pilot_id == o.captain_pilot_id or o.allows(who):
		return ""
	match o.access:
		ShipOwnership.Access.RANK:
			if Console.rank_on(who, _ladder(ship)) >= o.access_min_rank:
				return ""
			var owner := _owner_faction(ship)
			var rank_name := owner.rank_name(o.access_min_rank) if owner else ""
			return "captain allows %s or higher" % (rank_name if rank_name else "rank %d" % o.access_min_rank)
		ShipOwnership.Access.CREW_LIST:
			return "not on the crew list"
	return ""


## Server: [param by] sets who may use [param ship]'s consoles ([param access],
## a ShipOwnership.Access, and under RANK [param min_rank]). Why not, or "".
static func set_access(ship: Ship, by: Character, access: int, min_rank: int) -> String:
	if captain_of(ship) != by or by == null:
		return "not the captain"
	if access < 0 or access >= ShipOwnership.Access.size():
		return "no such access"
	if min_rank < 0 or min_rank >= maxi(1, _ladder(ship).size()):
		return "no such rank"
	var o := _own(ship)
	o.access = access as ShipOwnership.Access
	o.access_min_rank = min_rank
	return ""


## Server: [param by] puts the character with [param id] (a pilot ID) on
## [param ship]'s crew list ([param on]) or takes them off: an NPC by pilot ID,
## a player by player ID (so a player stays on it in their next life; owner
## 2026-12-22). Only someone of its side aboard goes on; anyone comes off, by
## the ID the view gave: [param player] says [param id] is a player ID (a
## player maybe not alive now). Why not, or "".
static func set_crew(ship: Ship, by: Character, id: int, on: bool, player := false) -> String:
	if captain_of(ship) != by or by == null:
		return "not the captain"
	var o := _own(ship)
	if not on:
		var zones := _zones(ship)
		var c := zones.character_by_pilot_id(id) if zones and not player else null
		if c and c.is_player():
			id = c.get_player_id()  # A player alive now, named by this life.
			player = true
		var list := o.allowed_players if player else o.allowed
		var i := list.find(id)
		if i >= 0:
			list.remove_at(i)
		if player:
			o.allowed_players = list
		else:
			o.allowed = list
		return ""
	var c := _aboard(ship, id)
	if c == null:
		return "not aboard"
	if not _of_side(ship, c):
		return "not of this ship's side"
	o.allow(c)
	return ""


## Server: [param by], the captain or a leader of the owning faction (or one
## above it), makes the character with [param pilot_id], aboard and of its
## side, [param ship]'s captain. Why not, or "".
static func set_captain(ship: Ship, by: Character, pilot_id: int) -> String:
	if by == null or (captain_of(ship) != by and not _leads(ship, by)):
		return "not the captain or the faction's leader"
	var c := _aboard(ship, pilot_id)
	if c == null:
		return "not aboard"
	if not _of_side(ship, c):
		return "not of this ship's side"
	_own(ship).captain_pilot_id = pilot_id
	return ""


## What a client aboard [param ship] is shown (server): {captain_pilot_id,
## captain_name, access, min_rank, crew ([{pilot_id, player_id, name}] in list
## order: NPCs, then players; a player's pilot_id is their life now, 0 when
## they have none),
## leaders (pilot IDs who may name a captain)}.
static func view(ship: Ship) -> Dictionary:
	var captain := captain_of(ship)
	var o := ShipOwnership.resolve(ship.ownership, ship.faction_id)
	var zones := _zones(ship)
	var crew := []
	for pilot_id in o.allowed:
		var c := zones.character_by_pilot_id(pilot_id) if zones else null
		crew.append({"pilot_id": pilot_id, "player_id": 0, "name": String(c.name) if c else "pilot %d" % pilot_id})
	for player_id in o.allowed_players:
		var c := zones.player_character(player_id) if zones else null
		crew.append({"pilot_id": c.pilot_id if c else 0, "player_id": player_id,
				"name": String(c.name) if c else _player_name(ship, player_id)})
	var leaders := []
	var f := _owner_faction(ship)
	while f:
		if f.leader_id != 0:
			leaders.append(f.leader_id)
		f = f.parent_faction
	return {
		"captain_pilot_id": captain.pilot_id if captain else 0,
		"captain_name": String(captain.name) if captain else "",
		"access": o.access,
		"min_rank": o.access_min_rank,
		"crew": crew,
		"leaders": leaders,
	}


## Client: keeps [param view] on [param ship]'s ownership, so access_refusal
## (and so the console list) answers as the server.
static func apply_view(ship: Ship, view: Dictionary) -> void:
	var o := _own(ship)
	o.captain_pilot_id = int(view.get("captain_pilot_id", 0))
	o.access = int(view.get("access", ShipOwnership.Access.FACTION)) as ShipOwnership.Access
	o.access_min_rank = int(view.get("min_rank", 0))
	var allowed := PackedInt64Array()
	var players := PackedInt64Array()
	for entry: Dictionary in view.get("crew", []):
		if int(entry.get("player_id", 0)) != 0:
			players.append(int(entry.player_id))
		else:
			allowed.append(int(entry.pilot_id))
	o.allowed = allowed
	o.allowed_players = players


## Player [param player_id]'s name, from the players this world knows (its
## records: online or not).
static func _player_name(ship: Ship, player_id: int) -> String:
	var login: Dictionary = ship.galaxy.state.players.login_of(player_id) if ship.galaxy else {}
	return String(login.get("name", "player %d" % player_id))


## [param ship]'s ownership, made (its faction's) if it had none.
static func _own(ship: Ship) -> ShipOwnership:
	if ship.ownership == null:
		ship.ownership = ShipOwnership.for_faction(ship.faction_id)
	return ship.ownership


static func _owner_faction(ship: Ship) -> Faction:
	var registry := ship.galaxy.factions if ship.galaxy else null
	if registry == null:
		var g := Galaxy.find_for(ship)
		registry = g.factions if g else null
	var id := ship.ownership.owner_faction_id if ship.ownership else ship.faction_id
	return registry.get_by_id(id) if registry else ship.faction


static func _ladder(ship: Ship) -> PackedStringArray:
	var owner := _owner_faction(ship)
	return owner.get_ranks() if owner else PackedStringArray()


## Whether [param c] is of the side that owns [param ship] (its top faction).
static func _of_side(ship: Ship, c: Character) -> bool:
	var owner := _owner_faction(ship)
	var mine := c.faction
	return owner != null and mine != null and mine.top_faction == owner.top_faction


## Whether [param c] leads the faction that owns [param ship], or one above it.
static func _leads(ship: Ship, c: Character) -> bool:
	var f := _owner_faction(ship)
	while f:
		if f.leader_id != 0 and f.leader_id == c.pilot_id:
			return true
		f = f.parent_faction
	return false


static func _aboard(ship: Ship, pilot_id: int) -> Character:
	for c in ship.get_crew():
		if c.pilot_id == pilot_id and not c.is_queued_for_deletion():
			return c
	return null


static func _zones(ship: Ship) -> Zones:
	if ship.galaxy:
		return ship.galaxy.zones
	var g := Galaxy.find_for(ship)
	return g.zones if g else null
