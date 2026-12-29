class_name FogOfWar
extends RefCounted
## Fog of war for one Galaxy (netcode N5b3, N5c; see network/CLAUDE.md). Each
## Galaxy owns one (Galaxy.fog). Server: works out what each client's player
## may know from their side's sensor pictures, and has Interest (Galaxy.interest)
## and each ship's ShipInterest spawn or despawn ships to match. Client: keeps
## the ghosts of lost contacts (Galaxy.contacts). The RPC itself,
## Galaxy._contact_lost, stays on the Galaxy: Godot routes RPCs by node path.

## Seconds between refreshes, besides the ones a change asks for.
const REFRESH_SECONDS := 0.5

var _galaxy: Galaxy
var _timer := 0.0
var _host_picture := {}  # What the host's own player may know, from the last refresh.


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Server, each frame: refresh every REFRESH_SECONDS.
func process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0:
		_timer = REFRESH_SECONDS
		refresh()
	_galaxy.covers.process()


## Server: works out again which ships each client knows (Interest), from where
## each client's player and each ship is now. Runs every REFRESH_SECONDS, and
## at once when that changes: a client connects, a ship is launched (once it is
## in place: a ship's spawn goes with its place at that moment), a crew member
## boards (before any RPC to them: Godot refuses an RPC to a peer that can't
## see the node).
func refresh() -> void:
	var g := _galaxy
	var interest := g.interest
	var ships := {}
	for system in g.zones.systems():
		for ship in objects_in(system):
			ships[ship] = system
	var peers := {}
	var pictures := {}  # One per top-level faction this refresh.
	for peer in g.multiplayer.get_peers():
		var player: Player = g.get_node("Players").find_player_by_netid(peer)
		var character := g.zones.player_character(player.player_id) if player else null
		peers[peer] = view_of(character, pictures) if character else null
	var host := g.zones.player_character(LocalGameManager.player_id) if LocalGameManager.player_id >= 0 else null
	_host_picture = view_of(host, pictures)["picture"] if host else {}
	var changes := interest.update(peers, ships)
	# Spawn or despawn on each client (N5a2). A leaving ship stops its unreliable
	# syncs now and is despawned at the next refresh (see Interest).
	for peer in changes:
		# Lost contact (still in the world, no longer known): the client leaves a
		# ghost where it was last seen (N5c). Freed ones go as "hidden" only.
		for ship: SpaceObject in changes[peer]["leaving"]:
			if leaves_ghost(ship) and not ship.is_lost_or_left():  # Its crew respawn before it is freed.
				g._contact_lost.rpc_id(peer, ship.ship_id, contact_data(ship, NetworkTime.tick))
		for key in ["leaving", "hidden"]:
			for ship in changes[peer][key]:  # Untyped: a hidden one may have been freed.
				if is_instance_valid(ship) and (ship as SpaceObject).is_inside_tree():
					(ship as SpaceObject).interest.update(peer, false, key == "hidden")
		for ship: SpaceObject in changes[peer]["shown"]:
			ship.interest.update(peer, true)
	for peer in changes:
		Log.log(["Interest: peer ", peer, " now knows ", ships.keys().filter(
				func(s: SpaceObject) -> bool: return interest.knows(peer, s)).size(), " objects (",
				changes[peer]["shown"].size(), " more, ", changes[peer]["leaving"].size(), " leaving, ",
				changes[peer]["hidden"].size(), " gone)"],
				Log.MessageType.INFO)
	g.covers.refresh()
	g.interest_refreshed.emit()


## Whether the local player's HUD marks [param object] and may target it. A
## client has only what its side knows, so always. The host's machine has
## everything: in a zone where lost contacts just go (System.leaves_ghosts
## false, hyperspace) its player is shown only what their side's sensors have,
## as a client is. Elsewhere the host still sees all (network/CLAUDE.md).
func marks(object: SpaceObject) -> bool:
	return not _galaxy.multiplayer.is_server() or leaves_ghost(object) or _host_picture.has(object)


## The objects of [param system] that are in the world: not ones freed this
## frame (destroyed, or moved to another zone). Those count as gone, despawned
## at once with no ghost; listed, they were "leaving" and their watchers got a
## lost contact for a ship that had jumped or blown up.
static func objects_in(system: System) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	out.assign(system.get_objects().filter(
			func(o: SpaceObject) -> bool: return not o.is_queued_for_deletion()))
	return out


## Server: whether losing contact with [param object] leaves a ghost: not in a
## zone that leaves none (System.leaves_ghosts: hyperspace, owner 2026-12-12).
static func leaves_ghost(object: SpaceObject) -> bool:
	var system := System.find_for(object)
	return system == null or system.leaves_ghosts


## Server: what a client is told about [param ship] when its side loses contact
## (N5c), as last seen at server tick [param tick]. Stations, and objects that
## aren't ships, are immobile: their ghosts don't drift or fade. Dumped cargo's and
## a jump vortex's fade where they were: they come and go, so a lasting one would never
## clear (a vortex's stayed at its gate, playtest 2026-12-27). "body" is the
## body it moved with (ContactLog.ghost_position): the one its rails ride, else
## a ship's reference body, else none (the zone's frame). Named here, not chosen
## by the client: a railed object's linear_velocity reads zero.
static func contact_data(ship: SpaceObject, tick: int) -> Dictionary:
	var system := System.find_for(ship)
	var velocity := (ship as Ship).motion_velocity() if ship is Ship else ship.linear_velocity
	var passing := ship.get_component(DumpedCargo) != null or ship.get_component(JumpVortex) != null
	if passing:
		velocity = OrbitRails.velocity_of(ship, tick)  # On rails its own reads zero.
	return {
		"body": _moves_with(ship),
		"name": String(ship.name), "faction_id": ship.shown_faction_id,
		"system": String(system.name) if system else "",
		"transform": ship.global_transform,
		"velocity": velocity,
		"immobile": not passing and (not ship is Ship or (ship as Ship).is_station), "tick": tick,
	}


## The body [param object] moves with, or empty: see contact_data.
static func _moves_with(object: SpaceObject) -> StringName:
	var rails := object.get_component(OrbitRails) as OrbitRails
	if rails and rails.body_id != &"":
		return rails.body_id
	return (object as Ship).reference.body if object is Ship else &""


## Client: what Galaxy._contact_lost brought: this player's side lost contact
## with [param ship_id] (it is about to be despawned here). Record it and put a
## ghost where it was.
func lost(ship_id: int, data: Dictionary) -> void:
	var g := _galaxy
	g.contacts.lost(ship_id, data)
	var system := g.zones.get_system(String(data.get("system", "")))
	if system == null:
		return
	var marker := GhostMarker.new()
	var clock := g.snapshot_clock
	# Placed where its body is drawn (rails_tick), faded by the server's clock.
	marker.setup(g.contacts, ship_id, func() -> float:
			return clock.server_tick(SnapshotClock.local_now()),
			func() -> float: return Galaxy.rails_tick(marker), system.ephemeris)
	system.add_ghost(marker)
	Log.log(["Lost contact with ", data.get("name", ship_id)], Log.MessageType.INFO)


## Client: ship [param ship_id] exists here again (Ship._ready): contact regained.
func regained(ship_id: int) -> void:
	var contacts := _galaxy.contacts
	if contacts.get_contact(ship_id).is_empty() or contacts.get_contact(ship_id)["in_contact"]:
		return
	contacts.regained(ship_id)
	Log.log(["Contact regained with ", contacts.get_contact(ship_id)["name"]], Log.MessageType.INFO)


## Server: what [param character]'s player may know (Interest.view): their
## system, the ship they are aboard, and their side's sensor picture (fog of
## war, N5b3): the top-level faction's shared picture, the pictures of excluded
## factions they belong to (one-way: covert wings see the shared one too), and
## what the ship they are aboard detects. [param pictures] caches pictures by
## top-level faction across one refresh.
##
## Where sharing has a range (System.share_range_m: hyperspace) the picture is that of
## the side's ships within it of the ship they are aboard, so it isn't cached.
## [param any_range] leaves that out: NPC pilots', whose raids need their scout's reports.
func view_of(character: Character, pictures := {}, any_range := false) -> Dictionary:
	var faction := character.faction
	var top := faction.top_faction if faction else null
	var picture := {}
	var zone := System.find_for(character)
	var aboard := character.current_ship
	if top and zone and zone.share_range_m > 0.0 and not any_range:
		picture = _picture_near(aboard, zone, faction)
	elif top:
		if not pictures.has(top):
			pictures[top] = pictures_of(top)
		var side: Dictionary = pictures[top]
		picture = (side["shared"] as Dictionary).duplicate()
		var f := faction
		while f:
			if side["groups"].has(f):
				picture.merge(side["groups"][f])
			f = f.parent_faction
	if aboard:
		picture.merge(Interest.picture([aboard], {aboard: aboard.detected_ships}))
	return Interest.view(zone, aboard, picture)


## Server: what [param faction]'s side shares with [param aboard] in [param zone]: its
## ships within the zone's share_range_m of it and what those detect, but none passed on
## from further. Not those excluded from the shared picture, unless their excluded
## faction is [param faction] or one above it.
static func _picture_near(aboard: Ship, zone: System, faction: Faction) -> Dictionary:
	if aboard == null:
		return {}
	var top := faction.top_faction
	var near: Array = []
	var detections := {}
	for ship in top.owned_ships:  # Untyped: a destroyed ship may be listed until freed.
		if not is_instance_valid(ship) or (ship as SpaceObject).excluded_from_picture \
				or not (ship as SpaceObject).is_inside_tree() \
				or aboard.global_position.distance_to(ship.global_position) > zone.share_range_m \
				or System.find_for(ship) != zone:
			continue
		var group := _excluded_group((ship as SpaceObject).faction, top)
		var f := faction
		while group and f and f != group:
			f = f.parent_faction
		if group == null or f == group:
			near.append(ship)
			detections[ship] = (ship as Ship).detected_ships if ship is Ship else []
	return Interest.picture(near, detections)


## Server: [param top]'s sensor pictures: "shared", every ship of its own (its
## factions all keep their ships on the top-level one) and what their sensors
## detect (Ship.detected_ships, from each system's sensor scan); and "groups",
## {excluded faction: picture} for the ships of each faction kept out of the
## shared one (its nearest excluded faction). Ships excluded on their own are in
## none: only their crew know them. TODO: sharing with other sides.
static func pictures_of(top: Faction) -> Dictionary:
	var shared: Array = []
	var groups := {}  # Excluded faction -> its ships.
	var detections := {}
	for ship in top.owned_ships:  # Untyped: a destroyed ship may be listed until freed.
		if not is_instance_valid(ship) or (ship as SpaceObject).excluded_from_picture:
			continue
		# Only ships have sensors; another object is just known to its side.
		detections[ship] = (ship as Ship).detected_ships if ship is Ship else []
		var group := _excluded_group((ship as SpaceObject).faction, top)
		if group:
			if not groups.has(group):
				groups[group] = []
			groups[group].append(ship)
		else:
			shared.append(ship)
	var out := {"shared": Interest.picture(shared, detections), "groups": {}}
	for group in groups:
		out["groups"][group] = Interest.picture(groups[group], detections)
	return out


## The nearest faction from [param faction] up to (not including) [param top]
## that is excluded from the shared picture, or null.
static func _excluded_group(faction: Faction, top: Faction) -> Faction:
	var f := faction
	while f and f != top:
		if f.excluded_from_picture:
			return f
		f = f.parent_faction
	return null


## Why [param requester] may not change whether [param target] (a Ship or a
## Faction) is kept out of its side's shared picture, or "": only the leader of
## the faction that owns the ship (for a faction: that faction), or of a
## faction above it, may. Nothing a client sends is trusted: call this first.
static func check_exclusion_change(requester: Character, target: Object) -> String:
	var faction: Faction = null
	if target is Ship:
		faction = (target as Ship).faction
	elif target is Faction:
		faction = target
	if faction == null:
		return "no faction owns that"
	var f := faction
	while f:
		if f.led_by(requester):
			return ""
		f = f.parent_faction
	return "%s doesn't lead %s or a faction above it" % [requester.name, faction.resource_name]
