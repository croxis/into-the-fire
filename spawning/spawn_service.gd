class_name SpawnService
extends Node
## Where a world's players come in, and where crews go when their ship is
## destroyed. The server decides everything (spawn points, refusals, respawns
## by its RespawnRules); clients only ask, with request_spawn and
## request_spawn_points. A child of Galaxy on server and clients alike, since an
## RPC needs the same node path on both.

## The spawn points request_spawn_points asked for, {system name: [ship name, ...]},
## the wings players may pick there (spawn_wings; empty where they don't pick), and
## what they are told about it (start_info).
signal spawn_points_received(faction_name: String, points: Dictionary, wings: Dictionary, info: Dictionary)
## The server refused the start this machine's player asked for: they pick again.
signal spawn_refused()
## The server put this machine's player back in their character (they never left
## the world), so they pick no spawn point.
signal resumed()
## This machine's player died and nowhere took them in: they pick a spawn again.
signal died()

## A client's spawn point that means "you pick" (random_spawn_point). No ship can have this name.
const RANDOM := "%random"

## Server: what happens to a destroyed ship's crew.
var rules := RespawnRules.new()
## Server: players pick which wing of their spawn ship's air group they join
## (Scenario.players_pick_wing; owner, 2026-12-15: PvE; 2026-12-16: Testbox). Off: the smallest.
var players_pick_wing := false
## Server: credits a player's wallet opens with (Scenario.starting_money).
var starting_money := 0
## Server: who may start under cover, and in what (Scenario.undercover_starts).
var undercover_starts: Dictionary[String, StringName] = {}
## Server: how long after dying a player gets the picker, to see what happened.
var pick_again_seconds := 3.0

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy
	name = "SpawnService"


# Checks ---------------------------------------------------------------------

## Why a spawn request is refused, or "" if it is acceptable. Everything here
## comes from a client, so nothing is trusted: the faction must exist and take
## players, and the system must be one of ours. A plain name check isn't enough
## for the system, since a path such as "../.." would also resolve to a node.
## No system named is acceptable: the server picks (resolve_spawn_point).
static func check_spawn_request(registry: FactionRegistry, systems: Node,
		faction_id: int, system_name: String) -> String:
	var faction := registry.get_by_id(faction_id)
	if faction == null:
		return "unknown faction %d" % faction_id
	if not faction.accept_players:
		return "faction %s does not accept players" % faction.resource_name
	if system_name.is_empty():
		return ""
	var system := systems.get_node_or_null(NodePath(system_name))
	if system == null or system.get_parent() != systems:
		return "unknown system %s" % system_name
	return ""


## Why a client's pick of [param wing] aboard carrier [param carrier_id] is
## refused, or "": it must be one of that carrier's wings (AirGroups.wings),
## compared as a whole name, never used as a path. No wing named is acceptable:
## the server picks the smallest.
static func check_wing(groups: AirGroups, carrier_id: int, wing: String) -> String:
	if wing.is_empty() or wing in groups.wings(carrier_id):
		return ""
	return "no wing %s aboard" % wing


## Why a client's pick of spawn point [param spawner_name] in [param system_name]
## is refused, or "": it must be one of [param points] (spawn_points). No
## name means the first one there.
static func check_spawn_point(points: Dictionary, system_name: String, spawner_name: String) -> String:
	var there: Array = points.get(system_name, [])
	if there.is_empty():
		return "nowhere to spawn in %s" % system_name
	if spawner_name and not spawner_name in there:
		return "no spawn point %s in %s" % [spawner_name, system_name]
	return ""


## [system name, ship name] for a pick among [param points], or [] when it is
## refused. No system named means the first system offering [param spawner_name]
## (any spawn point if none is named): points are in Zones order (spawn_points),
## so a name found in two systems always resolves to the same one. No ship
## named, the first ship there.
static func resolve_spawn_point(points: Dictionary, system_name: String, spawner_name: String) -> Array:
	if system_name.is_empty():
		for system: String in points:
			if not spawner_name or spawner_name in points[system]:
				system_name = system
				break
		if system_name.is_empty():
			return []
	if check_spawn_point(points, system_name, spawner_name):
		return []
	return [system_name, spawner_name if spawner_name else points[system_name][0]]


## The living character of player [param player_id] anywhere under
## [param systems], or null. A player has at most one.
static func find_player_character(systems: Node, player_id: int) -> Character:
	for c in characters_under(systems):
		if c._player_pilot_id == player_id and not c.is_queued_for_deletion():
			return c
	return null


## Every character under [param systems], in tree order, those about to be freed
## too. By group, not a walk of the tree: a Sandbox has thousands of nodes and
## the HUD asks for its player's character many times a frame.
static func characters_under(systems: Node) -> Array[Character]:
	var out: Array[Character] = []
	if not systems.is_inside_tree():
		return out
	for c: Character in systems.get_tree().get_nodes_in_group(Character.GROUP):
		if systems.is_ancestor_of(c):  # Another world can share the tree (tests).
			out.append(c)
	return out


## Server: where [param faction]'s players can spawn, as names a client can be
## sent: {system name: [ship name, ...]}, none that is full: their own side's first
## (own_starts), then those where they start under cover (UndercoverStart).
func spawn_points(faction: Faction) -> Dictionary:
	var points := own_starts(faction)
	var craft := UndercoverStart.craft_for(_galaxy, faction)
	if craft:
		for system in _galaxy.zones.systems():
			var stations := UndercoverStart.stations_in(system, faction, craft)
			if not stations.is_empty():
				points.get_or_add(String(system.name), []).append_array(stations)
	return points


## Server: where [param faction]'s players start as themselves (System.spawn_points_for),
## as spawn_points; those that are full instead with [param full]. Babylon 5's start there
## alone (Faction.starts_with_own; owner, 2026-12-31). A trading company's
## base comes first (Faction.base_id), else they are in Zones order.
func own_starts(faction: Faction, full := false) -> Dictionary:
	var points := {}
	for system in _galaxy.zones.systems():
		var ships: Node = system.get_node("ships")
		var here: Array = system.spawn_points_for(faction).filter(func(ship_name: String) -> bool:
				var ship: Ship = ships.get_node(ship_name)
				return ship.has_crew_room() != full and _may_start_at(ship, faction))
		if here.is_empty():
			continue
		var base := here.filter(func(ship_name: String) -> bool:
				return faction.is_company() and (ships.get_node(ship_name) as Ship).ship_id == faction.base_id)
		if base.is_empty():
			points[String(system.name)] = here
		else:
			here.erase(base[0])
			var rest := points
			points = {String(system.name): base + here}
			points.merge(rest)
	return points


## Whether [param ship], on [param faction]'s side, is one its players start at.
static func _may_start_at(ship: Ship, faction: Faction) -> bool:
	return not faction.starts_with_own or ship.ship_id in faction.start_ids or ship.faction == faction \
			or (ship.faction != null and ship.faction.is_a_parent(faction)) \
			or (faction.is_company() and ship.ship_id == faction.base_id)


## Server: what players picking a start in [param faction] are told of [param points]
## (spawn_points): {"note": why none of their own side's is there, and when one will be, or "",
## "advanced": {system name: [ship name, ...]}, those only the join screen's Advanced tab lists
## (owner, 2026-12-27): where they start under cover, and other sides' stations (Faction.start_ids)}.
func start_info(faction: Faction, points: Dictionary) -> Dictionary:
	var own := own_starts(faction)
	var advanced := {}
	for system_name: String in points:
		var ships: Node = _galaxy.zones.get_system(system_name).get_node("ships")
		var here: Array = points[system_name].filter(func(ship_name: String) -> bool:
				return ship_name not in own.get(system_name, []) \
						or (ships.get_node(ship_name) as Ship).ship_id in faction.start_ids)
		if not here.is_empty():
			advanced[system_name] = here
	return {"note": _why_no_start(faction, not points.is_empty()) if own.is_empty() else "", "advanced": advanced}


func _why_no_start(faction: Faction, may_hide: bool) -> String:
	var full := []
	for here: Array in own_starts(faction, true).values():
		full.append_array(here)
	var text := "%s: no ship or station to start from now." % faction.resource_name
	if not full.is_empty():
		text = "There is no room now aboard %s." % ", ".join(full)
	var coming := _galaxy.arrivals.next_for(faction) if _galaxy.arrivals else {}
	if not coming.is_empty():
		text += " The next %s comes in about %d min." % [coming.name, maxi(1, ceili(coming.seconds / 60.0))]
	if may_hide:
		text += " %s can start under cover at another side's station." % ("Until then you" if coming else "You")
	elif full.is_empty() and coming.is_empty():
		text += " Pick another faction."
	else:
		text += " Try again %s, or pick another faction." % ("then" if coming else "in a while")
	return text


## Server: [system name, ship name] of one of the places [param faction]'s players can start,
## at random, or []: for a military, one with a fighter to spare (AssignedFighter) if any has.
func random_spawn_point(faction: Faction) -> Array:
	var points := spawn_points(faction)
	var open := []
	var best := []
	for system_name: String in points:
		for ship_name: String in points[system_name]:
			var ship: Ship = _galaxy.zones.get_system(system_name).get_node("ships").get_node(ship_name)
			open.append([system_name, ship_name])
			if faction.military and AssignedFighter.has_spare(ship, faction):
				best.append([system_name, ship_name])
	if not best.is_empty():
		return best.pick_random()
	return open.pick_random() if not open.is_empty() else []


## Server: the wings players may pick aboard [param points] (spawn_points),
## {system name: {ship name: {wing name: pilots on duty}}}, ships with no air
## group left out. Empty where players don't pick (players_pick_wing).
func spawn_wings(points: Dictionary) -> Dictionary:
	var out := {}
	if not players_pick_wing:
		return out
	var groups: AirGroups = _galaxy.state.air_groups
	var off_duty := _off_duty_pilots()
	for system_name: String in points:
		var ships: Node = _galaxy.zones.get_system(system_name).get_node("ships")
		for ship_name: String in points[system_name]:
			var ship := ships.get_node_or_null(NodePath(ship_name)) as Ship
			if ship == null or groups.wings(ship.ship_id).is_empty():
				continue
			var sizes := {}
			for wing in groups.wings(ship.ship_id):
				sizes[wing] = groups.pilots(ship.ship_id, wing).filter(
						func(id: int) -> bool: return not id in off_duty).size()
			out.get_or_add(system_name, {})[ship_name] = sizes
	return out


# Client requests ------------------------------------------------------------

## Asks the server to spawn this machine's player for [param faction_name] at
## [param spawner_name] in [param system_name], in [param wing] of that ship's
## air group where players pick (no names: the server picks).
func request_spawn(faction_name: String, system_name: String, spawner_name: String,
		wing := "") -> void:
	var faction := _galaxy.factions.find_by_name(faction_name)
	if faction == null:
		return
	_request_spawn.rpc_id(1, faction.faction_id, system_name, spawner_name, wing)  # The server only (the host: itself).


## Asks the server where [param faction_name]'s players can spawn (a client may
## not know of those ships at all, netcode N5b2); spawn_points_received answers.
func request_spawn_points(faction_name: String) -> void:
	var faction := _galaxy.factions.find_by_name(faction_name)
	if faction == null:
		return
	if multiplayer.is_server():
		var points := spawn_points(faction)
		spawn_points_received.emit(faction_name, points, spawn_wings(points), start_info(faction, points))
	else:
		_request_spawn_points.rpc_id(1, faction.faction_id)


# Server: first spawn --------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func _request_spawn(faction_id: int, system_name: String, spawner_name: String, wing: String) -> void:
	if not multiplayer.is_server():
		return
	var remote_id := multiplayer.get_remote_sender_id()
	# If the host is calling this function, remote id is 0, change to its actual id
	if remote_id == 0:
		remote_id = multiplayer.get_unique_id()
	if not players_pick_wing:
		wing = ""  # The server picks: a client's wing counts for nothing.
	Log.log(["Spawn request from peer ", remote_id, ": faction ", faction_id, " wing ", wing, " at ",
			spawner_name if spawner_name else "(first)", " in ",
			system_name if system_name else "(first)"], Log.MessageType.QUESTION)
	var player: Player = _galaxy.get_node("Players").find_player_by_netid(remote_id)
	if player == null:
		Log.log(["Spawn refused for peer ", remote_id, ": not logged in"], Log.MessageType.WARNING)
		return
	var zones: Zones = _galaxy.zones
	var refusal := check_spawn_request(_galaxy.factions, zones, faction_id, system_name)
	if not refusal and zones.player_character(player.player_id):
		refusal = "already in the world"
	var faction: Faction = _galaxy.factions.get_by_id(faction_id)
	var at := []
	if not refusal:
		at = random_spawn_point(faction) if spawner_name == RANDOM \
				else resolve_spawn_point(spawn_points(faction), system_name, spawner_name)
	if not refusal and at.is_empty():
		refusal = "no spawn point %s in %s" % [spawner_name if spawner_name else "at all",
				system_name if system_name else "any system"]
	# Both names are among the points offered, so this path stays inside the zone.
	var spawn_ship: Ship = null if refusal else zones.get_system(at[0]).get_node("ships").get_node(at[1])
	if not refusal:
		refusal = check_wing(_galaxy.state.air_groups, spawn_ship.ship_id, wing)
	if refusal:
		Log.log(["Spawn refused for ", player.name, ": ", refusal], Log.MessageType.WARNING)
		if not zones.player_character(player.player_id):
			_spawn_refused.rpc_id(remote_id)  # Their picker closed as they asked.
		return
	_enter_system.rpc_id(remote_id, at[0])
	if enter_world(spawn_ship, player.name, faction, remote_id, player.player_id, wing) == null:
		Log.log(["No room for ", player.name, " aboard ", spawn_ship.name], Log.MessageType.WARNING)
		_spawn_refused.rpc_id(remote_id)


## Sent by the server to a player whose start it refused: the place may have been lost or
## filled up since it was offered. Why is in the server's log and the next start_info.
@rpc("authority", "call_local", "reliable")
func _spawn_refused() -> void:
	spawn_refused.emit()


## Server: player [param player_id] (playing from [param peer]) enters the world
## as a new pilot named [param player_name] of [param faction], aboard
## [param spawn_ship], in [param wing] of its air group (checked: check_wing; empty,
## the smallest), and the journal keeps it (#41). Returns the character, or
## null when the ship is full. Aboard another side's station they start under
## cover, where their faction does (UndercoverStart), and in no wing. They join at
## their faction's starting rank or the one they were promoted to, a military's with a fighter assigned (AssignedFighter).
func enter_world(spawn_ship: Ship, player_name: String, faction: Faction, peer: int, player_id: int,
		wing := "") -> Character:
	if not spawn_ship.has_crew_room():
		return null
	var data := Character.pilot_data(player_name, faction.faction_id, peer, _galaxy.ids.next_pilot(), player_id,
			maxi(faction.starting_rank_index(),
					faction.get_ranks().find(_galaxy.state.promoted_rank(player_id, faction.resource_name))))
	var under_cover := UndercoverStart.craft_for(_galaxy, faction) != &"" \
			and not UndercoverStart.own_side(spawn_ship, faction)
	if under_cover:
		data["cover_faction_id"] = spawn_ship.faction_id
		# First: arriving seats them in the ready room, which lists their ships.
		UndercoverStart.lend(spawn_ship, faction, data.pilot_id, player_id)
	var player_pilot := spawn_ship.spawn_crew(data)
	if player_pilot == null:
		return null
	faction.add_member(player_pilot)
	open_wallet(player_id)
	FactionLeaders.joined(_galaxy, player_pilot)
	Log.log(["Created pilot: ", player_pilot, " in faction ", faction.resource_name, " with mpid: ", player_pilot.multiplayer_id], Log.MessageType.SUCCESS)
	if under_cover:
		ShipLaunch.tell(spawn_ship, player_pilot, "You pass for %s here. Your fighter is in the hangar"
				% spawn_ship.faction.resource_name)
	else:
		# A trading company's players, as its NPCs, are in no wing of the station's unless they
		# pick one: it would order them to fly its patrols, and claim their ship.
		if wing or not faction.is_company():
			join_air_group(spawn_ship, player_pilot, wing)
		AssignedFighter.ensure(spawn_ship, player_pilot)
	_galaxy.saver.note(player_pilot, &"spawn", spawn_ship)
	return player_pilot


## Server: player [param player_id]'s wallet opens with the scenario's starting
## money, unless they already have one: starting money is given once.
func open_wallet(player_id: int) -> void:
	_galaxy.state.economy.ledger.open_with(Account.Owner.PLAYER, player_id, starting_money)


## Server: a player who spawned aboard [param carrier] joins [param wing] of
## its air group (picked where players pick, already checked: check_wing), or
## else the wing with the fewest pilots on duty (AirGroups.smallest_wing; owner,
## 2026-12-15), so they can take its patrols and intercepts as its NPC pilots
## do. A ship with no air group (a freighter): one of its home's
## (ShipOwnership.home_id), else nothing.
func join_air_group(carrier: Ship, pilot: Character, wing := "") -> void:
	var groups: AirGroups = _galaxy.state.air_groups
	if groups.wings(carrier.ship_id).is_empty() and carrier.ownership and carrier.ownership.home_id:
		var home_id := carrier.ownership.home_id
		for system in _galaxy.zones.systems():
			for ship in system.get_ships():
				if ship.ship_id == home_id and not ship.is_queued_for_deletion():
					carrier = ship
	if wing.is_empty():
		wing = groups.smallest_wing(carrier.ship_id, _off_duty_pilots())
	if wing.is_empty():
		return
	groups.add(carrier.ship_id, wing, pilot.pilot_id)
	groups.tag(pilot)  # Clients see their wing (the arena rule).
	Log.log([pilot.name, " joined ", wing, " of ", carrier.name], Log.MessageType.INFO)


## Server: the pilot IDs of the characters in the world who are off duty
## (Character.on_duty: disconnected players, for now).
func _off_duty_pilots() -> Array[int]:
	var out: Array[int] = []
	for node in _galaxy.zones.find_children("*", "", true, false):
		var c := node as Character
		if c and not c.on_duty and not c.is_queued_for_deletion():
			out.append(c.pilot_id)
	return out


## Server: a client's join menu wants [param faction_id]'s spawn points. Only for
## a faction that takes players; the answer goes to the sender.
@rpc("any_peer", "call_remote", "reliable")
func _request_spawn_points(faction_id: int) -> void:
	if not multiplayer.is_server():
		return
	var faction := _galaxy.factions.get_by_id(faction_id)
	if faction == null or not faction.accept_players:
		return
	var player: Player = _galaxy.get_node("Players").find_player_by_netid(multiplayer.get_remote_sender_id())
	if player == null or _galaxy.zones.player_character(player.player_id):
		return  # Only for the picker: start_info would tell an enemy when a carrier comes.
	var points := spawn_points(faction)
	_receive_spawn_points.rpc_id(multiplayer.get_remote_sender_id(), faction.resource_name,
			points, spawn_wings(points), start_info(faction, points))


## Client: the server's answer to _request_spawn_points.
@rpc("authority", "call_remote", "reliable")
func _receive_spawn_points(faction_name: String, points: Dictionary, wings: Dictionary, info: Dictionary) -> void:
	spawn_points_received.emit(faction_name, points, wings, info)


## Sent by the server to the player who is (again) in [param system_name].
## "authority": only the server may move a player's view to a system.
@rpc("authority", "call_local", "reliable")
func _enter_system(system_name: String) -> void:
	_galaxy.view_system(system_name)


# Server: rejoin -------------------------------------------------------------

## Server: a player whose character is still in the world logged back in from
## [param peer] (a listen host's own: its world was continued): they take it over again, where it is, with its camera and HUD.
func resume(character: Character, peer: int) -> void:
	character.pilot_rejoined(peer)
	FactionLeaders.joined(_galaxy, character)
	UndercoverStart.lend_if_stranded(character)
	_galaxy.fog.refresh()  # Their ship and its system spawn there before the RPCs below.
	var system := System.find_for(character)
	if character.current_ship:
		DeckControl.resend_to(character.current_ship, system)  # Their docking status, again.
	_resumed.rpc_id(peer)
	_enter_system.rpc_id(peer, String(system.name))
	var console := character.current_console
	if console:
		# A console with no camera of its own (a ready room) shows the ship's.
		if console.camera == null and character.current_ship:
			character.current_ship.crew.show_view(peer)
		console.set_camera.rpc_id(peer)
		console._show_hud.rpc_id(peer)
	elif character.current_ship:
		character.current_ship.crew.show_view(peer)
		character.current_ship.crew.show_passenger_hud(peer)
	Log.log(["Resumed ", character.name, " for peer ", peer], Log.MessageType.SUCCESS)


## The server put us (a client, or the host) back in our character: no join menu.
@rpc("authority", "call_local", "reliable")
func _resumed() -> void:
	resumed.emit()


# Server: respawn ------------------------------------------------------------

## Server: [param ship] is being destroyed (Ship.destroyed); its crew go where
## the rules say. The ship itself is handled elsewhere. Whoever does not come
## back dies, and leaves their wing, so wings count living pilots. One who
## respawns keeps their pilot ID (Character.serialize), and so their wing,
## wherever they respawn (owner, 2026-12-15).
func on_ship_destroyed(ship: Ship) -> void:
	var system: System = ship.get_current_system()
	CommanderProwl.lost(_galaxy, ship)
	CommanderPatrol.lost(_galaxy, ship)
	_galaxy.led_wings.missions.lost(ship)
	for old_pilot: Character in ship.get_crew():
		CargoRun.lost(_galaxy, old_pilot.pilot_id)  # Its shuttle went too, flying or in a hangar here.
		EscortDuty.lost(_galaxy, old_pilot.pilot_id)
		RaidDuty.lost(_galaxy, old_pilot.pilot_id)
		_galaxy.led_wings.lost(old_pilot)
		_galaxy.escort_pay.guard_lost(old_pilot.get_player_id())
		_galaxy.merit.lost(old_pilot)  # Before they come back: it may cost their rank.
		var respawned: Character = null
		# Gone from here on, as its ship is by the end of the frame: spawn_crew refreshes what
		# clients know, and must find the player where they come back. Found here first (a zone
		# before the new one), they got its view and HUD before the carrier itself, and lost them.
		old_pilot.queue_free()
		if rules.respawns(old_pilot):
			#TODO: Generalize this to a multicrew craft
			var carrier := system.nearest_carrier_for(old_pilot, ship) if system else null
			respawned = carrier.spawn_crew(old_pilot.serialize()) if carrier else null
			if respawned == null and old_pilot.is_player():
				carrier = _carrier_elsewhere(old_pilot, ship, system)
				if carrier:
					respawned = _respawn_far(old_pilot, carrier)
		if respawned == null:
			_died(old_pilot)
		else:
			_galaxy.saver.note(respawned, &"spawn", respawned.current_ship)
	_carrier_lost(ship, system)


## Server: where a player whose ship [param lost] is gone comes back when the
## nearest in [param here] doesn't take them (owner, 2026-12-22; players only: NPCs lost away
## from home stay lost): their air group's carrier, else the one their ship was
## based at, else the first with room on their side, here first. Or null.
func _carrier_elsewhere(pilot: Character, lost: Ship, here: System) -> Ship:
	var homes := [pilot.wing_carrier_id, lost.ownership.home_id if lost.ownership else 0]
	var best: Ship = null
	var best_rank := homes.size() + 1
	var systems := _galaxy.zones.systems()
	if here in systems:
		systems.erase(here)
		systems.push_front(here)
	for system in systems:
		for ship in system.get_ships():
			if not System.takes_back(ship, pilot, lost) or not ship.has_crew_room():
				continue
			var home := homes.find(ship.ship_id) if ship.ship_id != 0 else -1
			var rank := home if home >= 0 else homes.size()
			if rank < best_rank:
				best = ship
				best_rank = rank
	return best


## Server: [param pilot] comes back aboard [param carrier], in another system.
## Their client looks there first, as when entering a world: the carrier's
## camera and HUD come with spawn_crew.
func _respawn_far(pilot: Character, carrier: Ship) -> Character:
	if _reachable(pilot):
		_enter_system.rpc_id(pilot.multiplayer_id, String(carrier.get_current_system().name))
	Log.log([pilot.name, " comes back aboard ", carrier.name, " in ", carrier.get_current_system().name],
			Log.MessageType.INFO)
	return carrier.spawn_crew(pilot.serialize())


## Whether [param pilot] is a player connected now, so an RPC reaches them.
func _reachable(pilot: Character) -> bool:
	return pilot.is_player() and pilot.player_connected and _peer_here(pilot.multiplayer_id)


func _peer_here(peer: int) -> bool:
	return peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers()


## Server: [param ship] is destroyed. If it carried an air group, the wings
## with pilots still living move to the nearest carrier on its side in
## [param system] (owner, 2026-12-15), and its empty wings go. Called after its
## crew respawned or died, so those aboard who died count no more.
func _carrier_lost(ship: Ship, system: System) -> void:
	var groups: AirGroups = _galaxy.state.air_groups
	if groups.wings(ship.ship_id).is_empty():
		return
	var to := system.nearest_carrier_on_side(ship.faction, ship) if system else null
	groups.relocate(ship.ship_id, to.ship_id if to else 0)
	if to:
		for node in _galaxy.zones.find_children("*", "", true, false):  # Their characters follow.
			var c := node as Character
			if c and groups.carrier_of(c.pilot_id) == to.ship_id:
				groups.tag(c)
		Log.log([ship.name, "'s wings moved to ", to.name], Log.MessageType.INFO)


## Server: [param pilot] is dead (their character goes with their ship). A
## player spawns again as a new pilot, with a new pilot ID.
func _died(pilot: Character) -> void:
	_galaxy.state.air_groups.remove(pilot.pilot_id)
	_galaxy.saver.note_death(pilot)
	if _reachable(pilot):
		_pick_again(pilot.multiplayer_id, pilot.get_player_id())


## Server: a while from now, the dead player [param player_id] on [param peer]
## picks a spawn, unless they left, are in the world again, or the game is over
## (its end screen shows), by then. The
## peer may be another player's by then, so it is checked against the ID.
func _pick_again(peer: int, player_id: int) -> void:
	await get_tree().create_timer(pick_again_seconds, false).timeout
	if not is_inside_tree() or not _galaxy.has_world() or _galaxy.status.over or not _peer_here(peer) \
			or _galaxy.zones.player_character(player_id):
		return
	var player: Player = _galaxy.get_node("Players").find_player_by_netid(peer)
	if player == null or player.player_id != player_id:
		return
	_died_here.rpc_id(peer)


## The server says our character is dead: pick a spawn again.
@rpc("authority", "call_local", "reliable")
func _died_here() -> void:
	died.emit()
