#@tool
extends RigidBody3D
class_name Ship

@export var ship_id: int

## 0 (FactionRegistry.NO_FACTION) means no faction.
@export var faction_id: int:
	#TODO: Need to give the ship faction ownership. There needs to be rules on this.
	# Option 1: Ships are owned at the top level faction. Simple.
	# Option 2: Fancy permission system...
	# 1) Factions need some sort of permission control. If B5 owns a ship, can any earthforce fly it?
	# 2) If alpha wing member flies the B5 ship, the ownership should stay b5
	# 3) A ship can be gifted by the faction owner.
	# 4) A transfer can happen by parent faction commanders
	# For now....
	set(new_id):
		if new_id == faction_id:
			return
		# Ownership lists live on the factions. They only matter on the server, and
		# are only kept when the registry can be found (the ship is in the world).
		var old := faction
		if old:
			old.remove_ship(self)
		faction_id = new_id
		var f := faction
		if f:
			f.add_ship(self)
		Log.log(["Ship ", name, " faction: ", _faction_label(f), " (", faction_id, ")"], Log.MessageType.INFO)
## The faction for faction_id, or null (no faction, or no registry reachable yet).
var faction: Faction:
	get:
		var r := factions
		return r.get_by_id(faction_id) if r else null
## Set this to use a registry directly (unit tests). Otherwise the Galaxy above
## this ship is used.
var faction_registry: FactionRegistry
var factions: FactionRegistry:
	get:
		if faction_registry:
			return faction_registry
		var g := Galaxy.find_for(self)
		return g.factions if g else null

@export_node_path("Camera3D") var camera_path: NodePath
@onready var passenger_camera: Camera3D = get_node_or_null(camera_path)

## The targeting HUD (contact brackets, lead indicator) of a player aboard, unless
## their console has its own (Console.targeting_hud_scene). Ship.tscn sets the
## default, ui/hud/targeting_hud.tscn; a ship's scene may override it, or have none.
@export var targeting_hud_scene: PackedScene

@export var ship_class := ""

@export var max_health := 100
@export var is_station := false:
	set(set_station):
		if set_station:
			add_to_group("station")
		else:
			remove_from_group("station")
	get:
		return is_in_group("station")
@export var is_capital := false:
	set(set_capital):
		if set_capital:
			add_to_group("capital")
		else:
			remove_from_group("capital")
	get:
		return is_in_group("capital")
@export var has_spawn_points := false
## Content ID of the craft this ship launches from its spawn points.
@export var launch_ship_id: StringName = &"b5:aurora_starfury"

@export var sensor: Sensor
@onready var crew := $Crew

## What this ship gives off to others' sensors (fog of war), signal 1.0 at
## 1 km. The base EM stands for its subsystems' power use (no power system
## yet); its drive adds to it with thrust each tick (emissions_for).
@export var em_output_base: float = 1.0
## Neutrinos: esoteric ships only (Shadows, Vorlons). None today.
@export var neutron_output_base: float = 0.0
## Kept out of its side's shared picture (fog of war): where it is and what it
## detects are known only to its own crew (and to sides that detect it).
## Changed through FogOfWar.check_exclusion_change.
@export var excluded_from_picture := false
## Its engines: what thrust gives off. Chemical unless the ship says otherwise.
@export var drive: DriveProfile = preload("res://ship_systems/drives/chemical.tres")
var em_output := 1.0
var neutron_output := 0.0
var gravimetric_output := 0.0

var detected_ships: Array[Ship] = []
var _visual_radius := -1.0  # Worked out once, from the body's shapes.

var galaxy: Galaxy

## Set from max_health in _ready unless something set it first (a client's
## spawn carries the server's): at declaration max_health is still the default,
## not the scene's. Only the server destroys a ship at zero, once; clients see
## the despawn.
var health := max_health:
	set(new_health):
		health = new_health
		_health_set = true
		if has_node("SubViewportCenter"):
			$SubViewportCenter/center_ui.set_health(health)
		if health <= 0.0 and not _destroyed and (not multiplayer.has_multiplayer_peer() or multiplayer.is_server()):
			destroy()
var _health_set := false
var _destroyed := false
var engine_length = 7.5
#var thruster_force: Vector3 = Vector3(0, 0, 0)
#var thruster_torque: Vector3 = Vector3(0, 0, 0)
var acceleraction: Vector3 = Vector3(0, 0, 0)
var _debug_all_stop := false

var start_velocity := Vector3(0, 0, 0)

@export var local_angular_velocity: Vector3:
	get:
		return angular_velocity * global_basis

var is_spawning := false
## Ships may dock here: fly into a bay slowly (DockingPolicy).
@export var accepts_docking := true
## How fast a ship may be moving, relative to this one, to dock in its bays (m/s).
@export var max_docking_speed := 30.0
## The bays small craft dock at, one ship at a time each (deck control's lanes,
## DeckControl); empty: its Area3DDock* areas. Babylon 5: rotation/Area3DDockRotate
## (its root Area3DDock is the capital ships' port, for capital docking, a later
## feature); the Hyperion: its launch bays, Spawner/Bay1..3.
@export var small_craft_bays: Array[NodePath] = []
## Client: what a carrier's deck last said about this ship docking
## (_receive_dock_status); empty when nothing.
var dock_status := {}
var dock_status_usec := 0  # When it came.

## The ship the captain has named as the priority target (its ship_id; 0 for
## none). Synced to the ship's crew as a shipwide bracket (PriorityIndicator);
## each crew member may still target something else.
var priority_target_id := 0
## Server: launch and recovery traffic (DeckControl), made when first used.
var deck: DeckControl:
	get:
		if _deck == null:
			_deck = DeckControl.new(self)
		return _deck
var _deck: DeckControl = null

## Set to treat this ship as predicted on this machine (unit tests).
var prediction_forced := false
## The pilot's client: a launch arm here holds this ship (it is placed on the
## arm as drawn with the station, not at the server's frozen states).
var held_by_local_arm := false
## Server: which clients this ship exists on and is synced to (netcode N5a2).
var interest := ShipInterest.new(self)
## Its motion as snapshots: sent by the server, drawn on clients (N4b/N4c).
var snapshots := ShipSnapshots.new(self)
## Own-ship prediction: the server's states to the pilot, the pilot's client
## replaying its input from them (N3b/N3c).
var reconciler := ShipReconciler.new(self)


## True on the pilot's own client: a client, not the server, where the player
## at this ship's helm plays. The host never predicts (it has no latency).
func is_predicted_here() -> bool:
	if prediction_forced:
		return true
	if multiplayer.is_server():
		return false
	return local_pilot() != null


## The player on another machine who sits at one of this ship's helms, or null.
## The server sends them their ship's state (own-ship prediction).
func remote_pilot() -> Character:
	return _helm_player(false)


## The player at this machine who sits at one of this ship's helms, or null.
func local_pilot() -> Character:
	return _helm_player(true)


func _helm_player(here: bool) -> Character:
	if not has_node("Crew"):
		return null
	for c in $Crew.get_children():
		var character := c as Character
		if character and character.is_player() and character._plays_here() == here \
				and character.current_console \
				and character.current_console.get_capability(HelmCapability) \
				and is_ancestor_of(character.current_console):
			return character
	return null

signal destroyed(ship: Ship)


# Called when the node enters the scene tree for the first time.
func _ready():
	# If in editor simply disable processing as it's not needed here
	if (Engine.is_editor_hint()):
		set_physics_process(false)	
	if not _health_set:
		health = max_health
	# Its systems' own health (consoles slice 2), the same list on every machine;
	# points that arrived with its spawn apply now.
	SystemHealth.equip(self)
	system_healths = SystemHealth.all_of(self)  # Read every sync: found once.
	if not _pending_system_points.is_empty():
		_apply_system_points()
	can_sleep = false
	# Ships move by FlightIntegrator, not Jolt's force integration (see _fly).
	# Stations don't fly; Jolt keeps them as they are.
	custom_integrator = not is_station
	# What it gives off to others' sensors (fog of war); power use will vary it.
	_set_emissions(emissions_for(0.0))
	#target_rot = rotation_degrees
	
	# No Galaxy when a ship runs on its own (tests, tools).
	galaxy = Galaxy.find_for(self)
	if galaxy:
		destroyed.connect(galaxy.spawns.on_ship_destroyed)
		snapshots.clock = galaxy.snapshot_clock
	# A client that now has this ship asks for its snapshots (ShipSnapshots.recipients).
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server() \
			and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_have_ship.rpc_id(1)
		if galaxy:
			galaxy.fog.regained(ship_id)  # Its ghost, if any, goes (N5c).



## For logs: the faction name, "none" for no faction, or a note that the
## registry isn't reachable yet (not in the world).
func _faction_label(f: Faction) -> String:
	if f:
		return f.resource_name
	return "none" if faction_id == FactionRegistry.NO_FACTION else "not in world yet"


## Server only. Creates a crew member from [method Character.pilot_data] or
## [method Character.serialize] data. It goes through the CrewMultiplayerSpawner
## so every client gets the character too; a plain add_child() would exist only
## on the server. Returns null if the ship is full.
func spawn_crew(data: Dictionary) -> Character:
	if $Crew.get_child_count() >= $Crew.max_crew:
		Log.log(["No room for ", data.get("name"), " on ", name], Log.MessageType.WARNING)
		return null
	var pilot: Character = $CrewMultiplayerSpawner.spawn(data)
	Log.log(["Crew ", pilot.name, " spawned on ", name], Log.MessageType.INFO)
	if galaxy:
		galaxy.fog.refresh()  # Their client may only now know this ship (N5a2).
	if pilot.is_player():
		set_camera.rpc_id(pilot.multiplayer_id)
		# A carrier with a ready room seats arriving players there (its HUD has
		# Launch); otherwise they are passengers with the passenger HUD.
		var room := ready_room()
		if room == null or not room.occupy(pilot):
			set_capital_ui.rpc_id(pilot.multiplayer_id)
	return pilot


## The console aboard that players arrive at and launch from (one with a
## HangarCapability), or null.
func ready_room() -> Console:
	var consoles := get_node_or_null("Consoles")
	if consoles == null:
		return null
	for c in consoles.get_children():
		if c is Console and (c as Console).get_capability(HangarCapability):
			return c
	return null


func get_crew() -> Array[Character]:
	var crew: Array[Character] = []
	for c in $Crew.get_children():
		crew.append(c)
	return crew


@rpc("call_local")
func set_camera():
	Log.log(["Setting Camera"], Log.MessageType.QUESTION)
	passenger_camera.far = 30000
	passenger_camera.near = 0.3
	passenger_camera.current = true


## Sent by the server to a player who boards this ship. Passengers on a capital
## ship or station get the passenger HUD (Launch), drawn in the main window.
@rpc("call_local")
func set_capital_ui():
	Log.log(["Is capital or station?", is_capital, ", ", is_station], Log.MessageType.INFO)
	if not galaxy:
		return
	if is_capital or is_station:
		galaxy.hud.show_passenger(self, _on_capital_ui_request_launch)
	else:
		galaxy.hud.hide_passenger(self)


@rpc("call_local")
func disable_capital_ui():
	if galaxy:
		galaxy.hud.hide_passenger(self)


func debug_set_health(new_health):
	health = new_health


func _integrate_forces(state: PhysicsDirectBodyState3D):
	if is_station:
		return
	if _debug_all_stop:
		state.angular_velocity = Vector3(0,0,0)
		state.linear_velocity = Vector3(0,0,0)
		_debug_all_stop = false


func _enter_tree() -> void:
	NetworkTime.on_tick.connect(_on_tick)
	NetworkTime.after_tick_loop.connect(_after_tick_loop)
	# Before the ship's spawner sees it, so the first spawn already asks Interest.
	if multiplayer.is_server():
		interest.follow(self)
		var crew := get_node_or_null("Crew")
		if crew and not crew.child_entered_tree.is_connected(interest.follow):
			crew.child_entered_tree.connect(interest.follow)


func _exit_tree() -> void:
	NetworkTime.on_tick.disconnect(_on_tick)
	NetworkTime.after_tick_loop.disconnect(_after_tick_loop)


func _after_tick_loop() -> void:
	if multiplayer.is_server():
		reconciler.send_state()
		snapshots.send(NetworkTime.tick - 1)  # The last tick just run.
		# Each remote player gunning a turret: its angles, for their prediction.
		for console in $Consoles.get_children():
			var turret := (console as Console).get_capability(TurretCapability) if console is Console else null
			if turret:
				turret.send_state()
	elif is_predicted_here():
		reconciler.report()


## Server: a client has this ship now (sent from its _ready there), so its
## snapshots and the syncs that aren't part of the spawn can start (N5a2). The
## peer comes from the sender, never from arguments.
@rpc("any_peer", "call_remote", "reliable")
func _have_ship() -> void:
	if not multiplayer.is_server():
		return
	have_ship_from(multiplayer.get_remote_sender_id())


## Server: client [param peer] says it has this ship. Only believed of a ship
## the server has it hold (spawned there): a client can't confirm its way to a
## ship it was never sent. (Everything sent also checks that the client knows
## the ship; this keeps the record true too.)
func have_ship_from(peer: int) -> void:
	if not interest.is_held_by(peer):
		return
	interest.confirm(peer)
	if interest.source():
		interest.update(peer, true)


## Clients: this ship's state after server tick [param tick]. Unreliable and
## not ordered: SnapshotBuffer puts them in order, and a late one still fills
## its gap. ("unreliable_ordered" would have ENet drop any packet overtaken by
## a later one on its channel, which every ship's snapshots and the pilot's
## state share: under jitter that lost half of them.)
@rpc("authority", "call_remote", "unreliable")
func _receive_snapshot(tick: int, server_transform: Transform3D, server_velocity: Vector3,
		server_spin: Vector3, turrets := PackedByteArray()) -> void:
	if multiplayer.is_server():
		return
	var s := FlightIntegrator.FlightState.new()
	s.transform = server_transform
	s.linear_velocity = server_velocity
	s.angular_velocity = server_spin
	s.turret_angles = decode_turret_angles(turrets)
	snapshots.take(tick, s, SnapshotClock.local_now())


## The pilot's client: the server's state after applying input [param ack].
## ShipReconciler starts again from it and replays our own thrust since.
## Unreliable but ordered: a lost state is made up for by the next one.
@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_state(ack: int, server_transform: Transform3D, server_velocity: Vector3,
		server_spin: Vector3, frozen := false, queued := -1, cushion := 0,
		turrets := PackedByteArray()) -> void:
	# The pilot gets no snapshots of their own ship, so its turrets come here.
	if not turrets.is_empty():
		show_turret_angles(decode_turret_angles(turrets))
	if not is_predicted_here():
		return
	var server := FlightIntegrator.FlightState.new()
	server.transform = server_transform
	server.linear_velocity = server_velocity
	server.angular_velocity = server_spin
	reconciler.receive(ack, server, frozen, queued, cushion)


## Moves the ship to [param to] now, in Jolt as well as on the node. Setting
## global_transform alone isn't enough between ticks: Godot sends a node's new
## transform to the physics engine only at the start of the next physics frame,
## our ticks step the zone before that, and the step writes the old place back.
## (Velocity setters go to the physics engine at once.)
func place(to: Transform3D) -> void:
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, to)
	global_transform = to


## One netfox tick (netcode slice N2), in on_tick: characters have already
## handed this tick's input to the helms (before_tick); the zone steps after
## (after_tick, ZoneStepper).
func _on_tick(dt: float, tick: int) -> void:
	_rollback_tick(dt, tick, true)


## The ship's whole tick, in a fixed order: helms set thruster power, then the
## ship flies with it. Prediction (N3) will replay ticks through here.
func _rollback_tick(dt, tick, is_fresh):
	var helms := _helms()
	if is_predicted_here() and not is_station:
		# Recorded before the helms run (they write assisted throttle back), and
		# while frozen too: the server may already have let go of the ship.
		reconciler.prediction.record(tick, helms.map(func(h: HelmCapability) -> Dictionary: return h.input_record()))
	for helm in helms:
		helm._rollback_tick(dt, tick, is_fresh)
	# Turrets turn after the characters' input (before_tick): gunners aim them.
	for console in $Consoles.get_children():
		var turret := (console as Console).get_capability(TurretCapability) if console is Console else null
		if turret:
			turret._rollback_tick(dt, tick, is_fresh)
	if tick % DockingPolicy.CHECK_TICKS == 0 \
			and (not multiplayer.has_multiplayer_peer() or multiplayer.is_server()):
		deck.update(tick)
		if accepts_docking:
			DockingPolicy.check_bays(self)
	if is_station:
		return
	if custom_integrator and not freeze:  # Frozen: held by a launch arm.
		_fly(dt, tick)
	_set_emissions(emissions_for(ShipSensors.thrust_now(self)))
	acceleraction = (linear_velocity - start_velocity) / dt
	start_velocity = linear_velocity


## Mass, inertia and centre of mass come from Jolt (worked out from the
## collision shapes). Made on first flight; set to null to re-read them after
## the shapes or mass change.
var flight: FlightIntegrator


## Sets this tick's velocities from the thrusters, before the physics step.
## Not in _integrate_forces: Godot calls that after the step, which would make
## thrust a tick late. Jolt then moves the ship and resolves contacts.
func _fly(dt: float, tick := 0) -> void:
	var state := PhysicsServer3D.body_get_direct_state(get_rid())
	if flight == null:
		flight = FlightIntegrator.from_body(state)
	var push := thrust(state.center_of_mass, global_transform.basis)
	var now := FlightIntegrator.FlightState.new()
	now.transform = global_transform
	now.linear_velocity = linear_velocity
	now.angular_velocity = angular_velocity
	var next := flight.step_velocity(now, push[0], push[1], dt)
	linear_velocity = next.linear_velocity
	angular_velocity = next.angular_velocity


## The helm capabilities of this ship's consoles, in console order.
func _helms() -> Array[HelmCapability]:
	var helms: Array[HelmCapability] = []
	for console in $Consoles.get_children():
		var helm := (console as Console).get_capability(HelmCapability) if console is Console else null
		if helm:
			helms.append(helm)
	return helms


## Replays (ShipPrediction): [force, torque] for the helms' recorded
## [param inputs] with the ship in [param s], worked out as a live tick does:
## flight assist from the replayed spin and speed, then the thrusters.
func replay_thrust(inputs: Variant, s: FlightIntegrator.FlightState) -> Array[Vector3]:
	var helms := _helms()
	var to_ship := s.transform.basis.transposed()
	var local_velocity := to_ship * s.linear_velocity
	var local_spin := to_ship * s.angular_velocity
	for i in mini(helms.size(), (inputs as Array).size()):
		var throttles := helms[i].assist(inputs[i], local_velocity, local_spin, NetworkTime.ticktime)
		helms[i].system.request_thrust(throttles[0], throttles[1])
	return thrust(s.transform.basis * flight.center_of_mass_local, s.transform.basis)


## [force, torque] from all thrusters this tick, in world space; torque is about
## the centre of mass ([param center_of_mass]: offset from the ship's origin, in
## world axes), with the ship turned to [param basis]. The same sums Jolt made
## from apply_force at each thruster.
func thrust(center_of_mass: Vector3, basis: Basis) -> Array[Vector3]:
	var force := Vector3.ZERO
	var torque := Vector3.ZERO
	var engines: Node3D = $Engines
	for thruster in engines.thrusters:
		var f: Vector3 = basis * thruster.force_vector
		force += f
		# Where it sits in the ship's frame, with the Engines node's own transform:
		# the Hyperion's is turned half a turn, and its position alone mirrored
		# every lever arm, so each turn came out reversed (2026-11-29).
		var at: Vector3 = engines.transform * thruster.position
		torque += (basis * at - center_of_mass).cross(f)
	return [force, torque]


func _process(_delta: float) -> void:
	if multiplayer.has_multiplayer_peer():
		snapshots.draw(SnapshotClock.local_now())
	#DebugDraw3D.draw_arrow_ray(global_position, target_rot, 32.0, Color.LAVENDER, 0.5)
	#DebugDraw3D.draw_arrow(global_position, global_position+Vector3(0,0,-2050), Color.MAGENTA, 32, false)
	#DebugDraw3D.draw_arrow(position, position+Vector3(0,2000,-2050), Color.MAGENTA, 32, false)
	#DebugDraw2D.set_text("Frames drawn", Engine.get_frames_drawn())


## Server: tells the clients that know this ship that gun [param gun] (its
## index under Guns) fired [param shot] (a fire event, ShotField.encode_fire).
## Not its pilot's client: that one fired its own (prediction).
func announce_shot(gun: int, shot: Shot) -> void:
	var pilot := remote_pilot()
	var knows := Callable()
	if galaxy:
		knows = func(peer: int) -> bool: return galaxy.interest.knows(peer, self)
	var packet := ShotField.encode_fire(gun, shot)
	for peer in snapshots.recipients(multiplayer.get_peers(), pilot.multiplayer_id if pilot else 0, knows):
		_shot_fired.rpc_id(peer, packet)


## Client: gun [param packet]'s gun fired (Ship.announce_shot on the server):
## fly that shot here, drawn with this ship.
@rpc("authority", "call_remote", "unreliable")
func _shot_fired(packet: PackedByteArray) -> void:
	if multiplayer.is_server():
		return
	var fire: Variant = ShotField.decode_fire(packet)
	var system := System.find_for(self)
	if fire == null or system == null or fire.gun < 0 or fire.gun >= gun_list().size():
		return
	var gun := gun_list()[fire.gun]
	var shot := gun.shot_from(fire.origin, fire.velocity, fire.tick)
	shot.gun_index = fire.gun
	system.shots.add(shot)


## Server: [param shot], fired by this ship, hit at [param at] (ShotField.hit).
## Told to the clients that know this ship, its pilot's too: each names the shot
## by the tick it knows it by (the pilot's client by its own input tick).
## Returns the peers told.
func announce_hit(shot: Shot, at: Vector3) -> Array[int]:
	var pilot := remote_pilot()
	var pilot_peer := pilot.multiplayer_id if pilot else 0
	var knows := Callable()
	if galaxy:
		knows = func(peer: int) -> bool: return galaxy.interest.knows(peer, self)
	var told := snapshots.recipients(multiplayer.get_peers(), 0, knows)
	for peer in told:
		var tick := shot.client_tick if peer == pilot_peer and shot.client_tick >= 0 else shot.fire_tick
		_shot_hit.rpc_id(peer, ShotField.encode_hit(shot.gun_index, tick, at))
	return told


## Server: this ship was hit at [param at]. The clients that know it but not
## the shooter (fog of war), so weren't told through it (announce_hit, the
## peers in [param told]), see the hit flash too (a struck event).
func announce_struck(at: Vector3, told: Array[int]) -> void:
	var knows := Callable()
	if galaxy:
		knows = func(peer: int) -> bool: return galaxy.interest.knows(peer, self)
	for peer in ShotField.struck_only(snapshots.recipients(multiplayer.get_peers(), 0, knows), told):
		_struck.rpc_id(peer, ShotField.encode_struck(at))


## Client: this ship was hit at the place [param packet] says, by a ship this
## client doesn't know (Ship.announce_struck): show the hit.
@rpc("authority", "call_remote", "unreliable")
func _struck(packet: PackedByteArray) -> void:
	if multiplayer.is_server():
		return
	var at: Variant = ShotField.decode_struck(packet)
	var system := System.find_for(self)
	if at != null and system:
		system.shots.show_hit(at)


## Client: one of this ship's shots hit (Ship.announce_hit on the server):
## drop it here and show the hit.
@rpc("authority", "call_remote", "unreliable")
func _shot_hit(packet: PackedByteArray) -> void:
	if multiplayer.is_server():
		return
	var hit: Variant = ShotField.decode_hit(packet)
	var system := System.find_for(self)
	if hit == null or system == null:
		return
	system.shots.remove_named(self, hit.gun, hit.tick)
	system.shots.show_hit(hit.position)


## Server: [param shot] hit this ship for [param damage] (ShotField) at
## [param at] (world space). The hull takes it, and so does the system nearest
## the hit, if one is that close (SystemHealth.hit_by; owner, 2026-11-29).
func take_shot(damage: float, _shot: Shot, at := Vector3.INF) -> void:
	health -= damage
	if at.is_finite():
		var system := SystemHealth.hit_by(self, at)
		if system:
			system.damage(damage)


## The points of every system aboard, in scene order (SystemHealth.all_of):
## synced to clients (MultiplayerSynchronizer, on change) so a damaged thruster
## pushes the same in the pilot's prediction as on the server.
var system_points: PackedFloat32Array:
	get:
		var out := PackedFloat32Array()
		for h in system_healths:
			out.append(h.points)
		return out
	set(values):
		_pending_system_points = values
		if is_node_ready():
			_apply_system_points()
var _pending_system_points := PackedFloat32Array()
## Its systems' health, in scene order: found once in _ready (they don't change).
var system_healths: Array[SystemHealth] = []
var _gun_list: Array[Gun] = []


## Every Gun under its Guns node at any depth (a turret's too), in scene order
## (depth-first, so turret by turret): a fire event names its gun by its place
## here, the same on every machine with the same scene. A ship whose guns are
## all direct children (the Starfury) keeps the indices it had.
func gun_list() -> Array[Gun]:
	if _gun_list.is_empty() and has_node("Guns"):
		for g in $Guns.find_children("*", "", true, false):
			if g is Gun:
				_gun_list.append(g)
	return _gun_list


## [param gun]'s place in gun_list(), or -1.
func gun_index_of(gun: Gun) -> int:
	return gun_list().find(gun)


var _turret_list: Array[Turret] = []
var _turret_list_found := false


## Its turrets (Turret nodes under Guns), in scene order: snapshots carry their
## angles in this order, the same on every machine.
func turret_list() -> Array[Turret]:
	if not _turret_list_found and has_node("Guns"):
		_turret_list_found = true
		for t in $Guns.find_children("*", "", true, false):
			if t is Turret:
				_turret_list.append(t)
	return _turret_list


## Server: its turrets' angles for a snapshot, 2 bytes each (traverse then
## elevation per turret, about 0.0055 degrees a step); empty without turrets.
func encode_turret_angles() -> PackedByteArray:
	var out := PackedByteArray()
	var turrets := turret_list()
	out.resize(turrets.size() * 4)
	for i in turrets.size():
		out.encode_u16(i * 4, _angle_to_u16(turrets[i].traverse))
		out.encode_u16(i * 4 + 2, _angle_to_u16(turrets[i].elevation))
	return out


## Turret angles from [param bytes] (encode_turret_angles), radians.
static func decode_turret_angles(bytes: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in range(0, bytes.size() - 1, 2):
		out.append(float(bytes.decode_u16(i)) / 65535.0 * TAU - PI)
	return out


static func _angle_to_u16(radians: float) -> int:
	return clampi(roundi((wrapf(radians, -PI, PI) + PI) / TAU * 65535.0), 0, 65535)


## Client: turns its turrets to [param angles] (a drawn snapshot), all but one a
## player on this machine is gunning (that one is predicted: TurretCapability).
func show_turret_angles(angles: PackedFloat32Array) -> void:
	var turrets := turret_list()
	for i in mini(turrets.size(), angles.size() / 2):
		if turrets[i].gunned_here():
			continue
		turrets[i].traverse = angles[i * 2]
		turrets[i].elevation = angles[i * 2 + 1]
		turrets[i].show_angles()


func _apply_system_points() -> void:
	if system_healths.size() != _pending_system_points.size():
		Log.log([name, ": ", _pending_system_points.size(), " system points for ", system_healths.size(),
				" systems: the server's list differs"], Log.MessageType.WARNING)
	for i in mini(system_healths.size(), _pending_system_points.size()):
		system_healths[i].points = _pending_system_points[i]


func destroy() -> void:
	if _destroyed:
		return
	_destroyed = true
	emit_signal("destroyed", self)
	if faction:
		faction.remove_ship(self)
	queue_free()


## [launch_point, position] for a free launch bay, or [] when none is free.
## launch_point has spawn_ship(ship). Each carrier's Spawner node implements it.
func find_free_spawner() -> Array:
	if SystemHealth.efficiency_of($Spawner) <= 0.0:
		return []  # Its launch bays are destroyed (consoles slice 2).
	return $Spawner.find_free_spawner(deck.may_launch_from)


## Server only: a ship entering one of this one's bays docks if it may
## (DockingPolicy: slow, own side, room aboard). One that may not yet is
## checked again while it stays inside (check_bays, from the tick). A client
## docking its own copy would free a ship the server still has.
func _on_area_3d_dock_body_entered(body) -> void:
	if not multiplayer.is_server() or not body is Ship:
		return
	# The signal doesn't say which area: the bay the ship is in. None (a port that
	# is no bay, or not overlapping yet): check_bays sees it within 15 ticks.
	for bay in deck.lanes():
		if bay.overlaps_body(body):
			DockingPolicy.try_dock(self, body, bay)
			return


func _on_capital_ui_request_launch() -> void:
	Log.log(["Asking to launch from ", name], Log.MessageType.INFO)
	request_launch.rpc_id(1)


## A client asks to launch from this ship (ShipLaunch). It carries no IDs on
## purpose: the server works out who asked from the connection, so nobody can
## launch someone else (or an NPC) by sending their ID.
@rpc("any_peer", "call_local")
func request_launch() -> void:
	if not multiplayer.is_server() or galaxy == null:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = multiplayer.get_unique_id()  # The host asking itself.
	ShipLaunch.request(self, sender)


## A client asks to sit at console [param console_path] (relative to this
## ship) aboard it (consoles slice 1). Like request_launch, who asks comes from
## the connection; the path is only a name, checked to be a console of this
## ship, and Console.take checks the rest (aboard, side, rank, seats).
@rpc("any_peer", "call_local", "reliable")
func request_console(console_path: NodePath) -> void:
	if not multiplayer.is_server():
		return
	var character := _requesting_character()
	var console := _own_console(console_path)
	if character == null or console == null:
		return
	var why := console.take(character)
	Log.log([character.name, " asks for ", console.name, ": ", why if why else "seated"],
			Log.MessageType.INFO if why.is_empty() else Log.MessageType.WARNING)


## A client asks to leave the console it sits at aboard this ship.
@rpc("any_peer", "call_local", "reliable")
func request_leave_console() -> void:
	if not multiplayer.is_server():
		return
	var character := _requesting_character()
	if character and character.current_console and character.current_console.ship() == self:
		character.current_console.vacate(character)


## A commander names this ship's priority target (its ship_id), or clears it
## with 0 (PriorityIndicator). The sender must be aboard, seated at a console
## with a CommandCapability, and the target a ship their side's sensor picture
## holds (FogOfWar.view_of: what their client is told about, so whatever they
## can select), not only what this ship detects: a station's own sensors miss
## its quiet patrol (playtest 2026-12-03). Who asks comes from the connection;
## the ID is checked here.
@rpc("any_peer", "call_local", "reliable")
func request_priority(target_id: int) -> void:
	if not multiplayer.is_server():
		return
	var character := _requesting_character()
	var console := character.current_console if character else null
	if console == null or console.ship() != self or console.get_capability(CommandCapability) == null:
		return
	var target: Ship = null
	if target_id != 0:
		var picture: Dictionary = galaxy.fog.view_of(character)["picture"]
		var here := System.find_for(self)
		for s in picture:
			if is_instance_valid(s) and s is Ship and s.ship_id == target_id and s != self \
					and System.find_for(s) == here:
				target = s
				break
		if target == null:
			Log.log([character.name, " names no priority target: ", target_id, " is not known to their side"],
					Log.MessageType.WARNING)
			return
	priority_target_id = target.ship_id if target else 0
	Log.log([character.name, " sets the priority target of ", name, " to ",
			target.name if target else "none"], Log.MessageType.INFO)


## A player asks this carrier, by comms (deck control slice 3), to dock the
## ship they pilot (DockingPolicy.piloted_by). Who asks comes from the connection; the request goes
## through DockingPolicy.request_refusal, then DeckControl.request_dock (queued,
## or cleared for a bay). They hear back through _receive_dock_status.
@rpc("any_peer", "call_local", "reliable")
func request_docking() -> void:
	if not multiplayer.is_server():
		return
	var asker := _sender_character()
	var ship := DockingPolicy.piloted_by(asker)  # Only a ship's pilot asks for it.
	if ship == null or ship == self:
		return
	var why := DockingPolicy.request_refusal(self, ship)
	if why:
		DeckControl.tell(ship, {"state": "refused", "carrier": ship_id, "reason": why})
		Log.log([asker.name, " asks ", name, " to dock: ", why], Log.MessageType.INFO)
		return
	deck.request_dock(ship)
	deck.tell_pilots()


## A player withdraws their ship's docking request or clearance here.
@rpc("any_peer", "call_local", "reliable")
func cancel_docking() -> void:
	if not multiplayer.is_server():
		return
	var ship := DockingPolicy.piloted_by(_sender_character())
	if ship == null or ship == self:
		return
	deck.release(ship)
	deck.tell_pilots()


## Client: what the deck of carrier ship_id [code]status.carrier[/code] says
## about this ship docking (DeckControl.status_of, or "refused" with a reason);
## the HUD's status line and bay marker read it.
@rpc("authority", "call_remote", "reliable")
func _receive_dock_status(status: Dictionary) -> void:
	# One slot for all carriers: another carrier having nothing to say doesn't
	# end a request or clearance here.
	if status.get("state") == "none" and dock_status.get("carrier", -1) != status.get("carrier") \
			and dock_status.get("state", "") in ["waiting", "cleared"]:
		return
	dock_status = status
	dock_status_usec = Time.get_ticks_usec()


## Server: the character of the player whose peer sent the RPC being handled,
## if it is aboard this ship; else null.
func _requesting_character() -> Character:
	var character := _sender_character()
	return character if character and character.current_ship == self else null


## Server: the character of the player whose peer sent the RPC being handled,
## wherever it is; null when none.
func _sender_character() -> Character:
	if galaxy == null:
		return null
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = multiplayer.get_unique_id()  # The host asking itself.
	var player: Player = galaxy.get_node("Players").find_player_by_netid(sender)
	return galaxy.zones.player_character(player.player_id) if player else null


## The Console at [param path] under this ship's Consoles node, or null (a path
## that leads anywhere else is refused).
func _own_console(path: NodePath) -> Console:
	var consoles := get_node_or_null("Consoles")
	if consoles == null or path.is_empty() or path.is_absolute():
		return null
	var node := get_node_or_null(path) as Console
	return node if node and consoles.is_ancestor_of(node) else null


## The star system this ship is in, or null (not placed yet).
func get_current_system() -> System:
	return System.find_for(self)


## What this ship gives off with [param thrust_newtons] of thrust, as (EM,
## neutrino, gravimetric). See ShipSensors.
func emissions_for(thrust_newtons: float) -> Vector3:
	return ShipSensors.emissions(em_output_base, neutron_output_base, drive, thrust_newtons)


func _set_emissions(e: Vector3) -> void:
	em_output = e.x
	neutron_output = e.y
	gravimetric_output = e.z


## How far this ship reaches from its origin, in metres, for visual detection
## (ShipSensors.reach). Worked out once its shapes exist.
func visual_radius() -> float:
	if _visual_radius < 0.0:
		_visual_radius = ShipSensors.reach(self)
	return maxf(_visual_radius, 0.0)


## Server: whether this ship's sensors pick up [param other_ship] now
## (ShipSensors.detects), kept in detected_ships.
func sensor_check(other_ship: Ship) -> bool:
	var detected := sensor != null and ShipSensors.detects(sensor, global_position, other_ship)
	if detected:
		if other_ship not in detected_ships:
			detected_ships.append(other_ship)
	else:
		detected_ships.erase(other_ship)
	return detected
