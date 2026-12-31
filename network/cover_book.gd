class_name CoverBook
extends RefCounted
## Who really is who, for those who may know (hacked transponders, #61). Every
## client is sent the same faction for a ship and its crew, the shown one: Godot's
## synchronizers send all peers one value. A client of the ship's own side is
## told the truth apart from that, here, by Galaxy._receive_covers to that peer
## alone. One for each Galaxy (Galaxy.covers).
##
## By ID, not by an RPC to the ship: a client may be told before or after the
## ship or pilot is spawned there, so each asks the book as it arrives (apply_to_*).
##
## data: {"ships": {ship ID: [faction ID, cover faction ID, blown]},
## "pilots": {pilot ID: [faction ID, cover faction ID, wing carrier ID, wing]}}.
## A player under cover is sent their own rank with it: "own_rank": [pilot ID, rank].
## Nobody else's client is, on their side either (owner, 2026-12-30).

## Server: a cover changed; process sends what it changed.
var dirty := false

var _galaxy: Galaxy
var _sent := {}  # Server: peer -> data it was last sent.
var _known := {"ships": {}, "pilots": {}}  # Client: what the server told us.


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Server, each frame.
func process() -> void:
	if dirty:
		refresh()


## Server: tells each client what changed of its own side's covers. With every
## FogOfWar.refresh too, for a player who joined or changed sides.
func refresh() -> void:
	dirty = false
	var peers := _galaxy.multiplayer.get_peers()
	for peer: int in _sent.keys():
		if peer not in peers:
			_sent.erase(peer)
	for peer in peers:
		var player: Player = _galaxy.get_node("Players").find_player_by_netid(peer)
		var character := _galaxy.zones.player_character(player.player_id) if player else null
		if character == null:
			continue  # Between ships.
		var data := data_to(character)
		if _sent.get(peer, {"ships": {}, "pilots": {}}) == data:
			continue
		_sent[peer] = data
		_galaxy._receive_covers.rpc_id(peer, data)


## Server: what [param character]'s player is told: their side's covers, and their own rank
## when they are under one.
func data_to(character: Character) -> Dictionary:
	var out := data_for(character.faction)
	if character.cover_faction_id != Transponder.NOBODY:
		out["own_rank"] = [character.pilot_id, character.rank]
	return out


## Server: what someone of [param faction] may know: their own side's covers.
func data_for(faction: Faction) -> Dictionary:
	var out := {"ships": {}, "pilots": {}}
	if faction == null:
		return out
	for system in _galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.is_queued_for_deletion():
				continue
			var t := ship.transponder
			if t and t.cover_faction_id != Transponder.NOBODY and _of_side(ship.faction, faction):
				out.ships[ship.ship_id] = [ship.faction_id, t.cover_faction_id, t.blown]
			for c in ship.get_crew():
				if c.cover_faction_id != Transponder.NOBODY and _of_side(c.faction, faction) \
						and not c.is_queued_for_deletion():
					out.pilots[c.pilot_id] = [c.faction_id, c.cover_faction_id, c.wing_carrier_id, c.wing]
	return out


## Client: the server's word, in place of the last.
func receive(data: Dictionary) -> void:
	_known = data
	for system in _galaxy.zones.systems():
		for ship in system.get_ships():
			apply_to_ship(ship)
			for c in ship.get_crew():
				apply_to_pilot(c)


## Client: [param ship]'s truth, if we were told it.
func apply_to_ship(ship: SpaceObject) -> void:
	if ship.transponder == null:
		return
	var truth := ship_truth(ship.ship_id)
	if truth.is_empty():
		ship.transponder.cover_faction_id = Transponder.NOBODY
		return  # Its faction stays, until the synchronizer says otherwise.
	ship.faction_id = truth[0]
	ship.transponder.cover_faction_id = truth[1]
	ship.transponder.blown = truth[2]


## Client: [param pilot]'s truth, if we were told it.
func apply_to_pilot(pilot: Character) -> void:
	var truth := pilot_truth(pilot.pilot_id)
	pilot.cover_faction_id = truth[1] if truth else Transponder.NOBODY
	if truth:
		pilot.faction_id = truth[0]
		pilot.wing_carrier_id = truth[2]
		pilot.wing = truth[3]
	var rank := own_rank(pilot.pilot_id)
	if rank >= 0:
		pilot.rank = rank


## Client: [param ship_id]'s entry, or empty: no more to know than what is shown.
func ship_truth(ship_id: int) -> Array:
	return _known.ships.get(ship_id, [])


func pilot_truth(pilot_id: int) -> Array:
	return _known.pilots.get(pilot_id, [])


## Client: [param pilot_id]'s real rank when they are this player, under cover; else -1.
func own_rank(pilot_id: int) -> int:
	var own: Array = _known.get("own_rank", [])
	return own[1] if own and own[0] == pilot_id else -1


## This machine's world went (Galaxy._forget_world_here): the next one uses the
## same IDs for others.
func forget_world() -> void:
	_sent.clear()
	_known = {"ships": {}, "pilots": {}}


static func _of_side(a: Faction, b: Faction) -> bool:
	return a != null and a.top_faction == b.top_faction
