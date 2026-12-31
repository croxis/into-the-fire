class_name ZoneTransfer
extends RefCounted
## Server: moving a ship and its crew from one zone to another (hyperspace
## slice 1a). Functions only, no state.
##
## Godot can't replicate a node moving between zones: a MultiplayerSpawner only
## tracks nodes it spawned, and a reparent isn't sent. So the destination gets
## a new node of the same ship, through its own spawner, and the old one leaves
## the world (SpaceObject.leave: not destroyed). It is the same ship to the
## world: the same world ID (objectives, orders and contacts use it), faction,
## damage and crew. Crew move as at a launch: a new character from the new
## ship's crew spawner, from the old one's serialize(), at the same console.
##
## Fog of war needs nothing special: every client that had the old node sees
## it despawn (no ghost: FogOfWar.objects_in), and the new one spawns on the
## clients that may know it, the pilot's among them (the ship they are aboard).
## On the pilot's client the new ship waits for the server's first state, as
## after a launch, until the arrival vortex (slice 1b) hides that.


## Moves [param ship] and its crew to [param to], at [param at] with
## [param velocity] and [param spin]. Returns the ship's new node there, or
## null when it can't be built (the old one is then left where it was).
## [param ride_data] (VortexRide.to_data) puts it on a ride out of an exit
## vortex, sent to clients with its spawn.
static func move(ship: Ship, to: System, at: Transform3D, velocity: Vector3, spin: Vector3,
		ride_data := {}) -> Ship:
	var moved := load(ship.scene_file_path).instantiate() as Ship if ship.scene_file_path else null
	if moved == null:
		Log.log(["Cannot move ", ship.name, " to ", to.name, ": no scene to build it from"],
				Log.MessageType.ERROR)
		return null
	var from := ship.get_current_system()
	Log.log(["Moving ", ship.name, " (", ship.ship_id, ") from ", from.name if from else "?", " to ", to.name],
			Log.MessageType.QUESTION)
	moved.name = ship.name
	moved.ship_id = ship.ship_id
	moved.survives_zero_hull = ship.survives_zero_hull  # Before its health: kept at 0.
	moved.health = ship.health
	moved.invulnerable = ship.invulnerable
	moved.damage_log = ship.damage_log  # Who is owed for it (KillPay).
	moved.system_points = ship.system_points
	moved.component_state = ship.component_state
	moved.priority_target_id = ship.priority_target_id
	moved.ownership = ship.ownership.copy() if ship.ownership else null  # Owner, captain, access (#46, #35).
	moved.post = ship.post.copy() if ship.post else null
	moved.ride_data = ride_data
	Transponder.carry_over(ship, moved)  # Before its crew board, who get their cover from it.
	to.add_ship(moved)
	moved.faction_id = ship.faction_id  # In the world: its faction owns the new node.
	moved.place(at.orthonormalized())  # Position and rotation only (ship_systems/flight/CLAUDE.md).
	moved.linear_velocity = velocity
	moved.angular_velocity = spin

	moved.cargo.carry_over(ship.cargo)
	_copy_helm_modes(ship, moved)
	ShipStorage.carry_over(ship, moved)  # Its home hangar keeps its space (hangars #44).

	var seats := _move_crew(ship, moved)
	ship.leave()
	var galaxy := moved.galaxy
	if galaxy:
		# Shows the new ship (and its crew) to whoever may know it now, the
		# crew's players among them, and despawns the old one everywhere.
		galaxy.fog.refresh()
	# Seated after the refresh: occupy sends the console's camera and HUD to
	# a player, and Godot refuses an RPC to a peer that can't see the node.
	for pilot: Character in seats:
		_seat(moved, pilot, seats[pilot], galaxy)
		if galaxy:
			galaxy.saver.note(pilot, &"jump")  # Players only (#41), seated: where they are now.
	Log.log(["Moved ", moved.name, " to ", to.name], Log.MessageType.SUCCESS)
	if galaxy:
		galaxy.happenings.ship_arrived.emit(moved.ship_id, String(to.name))
	return moved


## The pilot's flight assist settings go on in the new ship. Clients get them
## from each helm's own synchronizer (helm.tscn), as any change of them.
static func _copy_helm_modes(from: Ship, to: Ship) -> void:
	var old := from._helms()
	var new := to._helms()
	for i in mini(old.size(), new.size()):  # The same scene: the same helms, in order.
		new[i].autospin = old[i].autospin
		new[i].autobreak = old[i].autobreak


## Moves [param from]'s crew to [param to]'s crew spawner. Returns
## {new character: path from the ship to the console the old one sat at, or
## empty}.
static func _move_crew(from: Ship, to: Ship) -> Dictionary:
	var seats := {}
	for old: Character in from.get_crew():
		if old.is_queued_for_deletion():
			continue
		var console := old.current_console
		var seat := from.get_path_to(console) if console and from.is_ancestor_of(console) else NodePath()
		var channel := old.input_channel
		var connected := old.player_connected
		from.get_node("Crew").remove_passenger(old)
		var pilot: Character = to.get_node("CrewMultiplayerSpawner").spawn(old.serialize())
		# The server's queue of this pilot's inputs and its cushion go on: the
		# client keeps counting ticks as before, and a fresh channel would
		# make it wait for a full cushion again (held inputs, corrections).
		pilot.input_channel = channel
		pilot.player_connected = connected
		old.queue_free()
		seats[pilot] = seat
	return seats


## Seats [param pilot] at the console at [param seat] aboard [param ship] (as
## before the move); a player with none gets the ship's view. A player's
## client switches to the new zone.
static func _seat(ship: Ship, pilot: Character, seat: NodePath, galaxy: Galaxy) -> void:
	var peer := pilot.multiplayer_id
	var tell := pilot.is_player() and pilot.player_connected and _connected(ship, peer)
	if tell and galaxy:
		galaxy.spawns._enter_system.rpc_id(peer, String(ship.get_current_system().name))
	var console := ship.get_node_or_null(seat) as Console if not seat.is_empty() else null
	if console and console.occupy(pilot):
		return
	if tell:
		ship.crew.show_view(peer)
		ship.crew.show_passenger_hud(peer)


## Whether [param peer] is connected to this server now (itself included), so
## an RPC can reach it: a disconnected player's character stays in the world.
static func _connected(node: Node, peer: int) -> bool:
	var mp := node.multiplayer
	if not mp.has_multiplayer_peer():
		return false
	return peer == mp.get_unique_id() or peer in mp.get_peers()
