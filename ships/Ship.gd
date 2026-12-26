#@tool
extends SpaceObject
class_name Ship
## A space object that flies (SpaceObject has what every object shares).

@export_node_path("Camera3D") var camera_path: NodePath
@onready var passenger_camera: Camera3D = get_node_or_null(camera_path)

## The targeting HUD (contact brackets, lead indicator) of a player aboard, unless
## their console has its own (Console.targeting_hud_scene). Ship.tscn sets the
## default, ui/hud/targeting_hud.tscn; a ship's scene may override it, or have none.
@export var targeting_hud_scene: PackedScene

@export var ship_class := ""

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
## The lowest rank (on its owning faction's ladder) that may take this ship
## when nobody is assigned to it (hangars #46, AccessRules). Unconfirmed rule:
## 0, the lowest, unless a ship type asks for more (ShipLaunch.min_rank_for).
@export var min_pilot_rank := 0
## A ship, not a station, whose hangars sell its own stock to its own side as a
## station's do to anyone (ShipSales; the Raider carrier, owner 2026-12-22).
@export var sells_ships := false
## What a new one costs, in whole credits: what its home base pays to replace
## one lost (hangars #48, HangarUpkeep), and what a full repair is priced
## from. A placeholder until ship construction prices ships.
@export var hull_price := HangarUpkeep.DEFAULT_HULL_PRICE
## Server: who owns it, who flies it, where it is based (ShipOwnership, #46);
## null: its faction's, nobody assigned, no home. Saved with its record.
var ownership: ShipOwnership
## Server: of each type (content ID: count), how many of its own stock a
## station keeps and won't sell (ShipSales, economy slice 7c, #35), from its
## scenario entry (ScenarioShip.keep_in_stock) on every boot. Not saved.
var keep_in_stock: Dictionary[StringName, int] = {}

@export var sensor: Sensor
@onready var crew := $Crew

## Its engines: what thrust gives off. Chemical unless the ship says otherwise.
@export var drive: DriveProfile = preload("res://ship_systems/drives/chemical.tres")
## What its sensors pick up now (sensor_check): ships, and other objects (a jump point).
var detected_ships: Array[SpaceObject] = []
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
## feature); the Hyperion: its launch bays, Spawner/Bay1..3. Capital ships dock
## at its CapitalDocks instead, wherever they are in the scene.
@export var small_craft_bays: Array[NodePath] = []
## Its docking port for a station's CapitalDock, or null: only capitals have one.
var docking: CapitalDocking:
	get:
		return get_component(CapitalDocking) as CapitalDocking
## Client: what a carrier's deck last said about this ship docking
## (_receive_dock_status); empty when nothing.
var dock_status := {}
var dock_status_usec := 0  # When it came.
## Client: the last comms answer that isn't about docking (_receive_comms_reply).
var comms_reply := ""
var comms_reply_usec := 0  # When it came.
## Client: the station or carrier (its ship_id) whose fighters escort this ship at
## its player's request (_receive_escort_status); 0 for none.
var escort_from := 0

## Server: who took how much of its hull, and is owed for it (KillPay, #76).
var damage_log := DamageLog.new()
## The ship the captain has named as the priority target (its ship_id; 0 for
## none). Synced to the ship's crew as a shipwide bracket (PriorityIndicator);
## each crew member may still target something else.
var priority_target_id := 0
## Riding out of a blue exit vortex (VortexRide.to_data), or empty. Spawn
## data: the pilot's client gets it with the ship and places its own ship on
## the ride as the server does. Cleared when the ride ends.
var ride_data := {}:
	set(data):
		ride_data = data
		if not data.is_empty():
			ride = VortexRide.from_data(data)
		_ride_over = data.is_empty()
## The last ride out of an exit vortex, or null; kept after it ends: the pilot's
## client still gets the server's states from during it (ShipReconciler).
var ride: VortexRide
var _ride_over := true
var _ride_velocity := Vector3.ZERO  # Its speed on the ride, while held on it.
## Riding into a yellow entry vortex (hyperspace slice 1c), or null: from the
## tick it crossed the mouth until hyperspace takes it (or it dies). On the
## server and the pilot's client (check_entry); the server's replaces the
## client's own (_receive_entry_ride).
var entry_ride: EntryRide
## The pilot's client: whether entry_ride is the server's (else our prediction's).
var entry_ride_confirmed := false
## How big the view from inside it is drawn, times its size: under 1 in a
## vortex, where it is a tunnel (VortexLook shrinks it with the cone and
## ZoneView the eye with it, about its origin). Drawing machines only.
var view_scale := 1.0
var _entry_check_from := Vector3.INF  # Where it was at the last mouth check.
var _ride_offset := Vector3.ZERO  # The pilot's client: shown minus ride, easing out.
## Gaps beyond this onto an entry ride snap instead of easing, metres.
const RIDE_SNAP_DISTANCE := 2000.0
var _entry_held := false  # Whether this machine has held the ship on its entry ride yet.


## Where it is at the start of this machine's [param tick], while that tick's
## on_tick handlers run (VortexHazard, JumpEntrance). On a ride into or out of a
## vortex, the ride's own place then: _follow_ride may already have placed it
## for the tick's end, and on a gate's rails that is 37.6 m on, so what others
## saw would depend on who ticks first. A flying ship moves only in the step
## after on_tick: where it is.
func position_at_tick_start(tick: int) -> Vector3:
	var at := ride_tick(tick)
	if entry_ride and entry_ride.drives(at):
		return entry_ride.transform_at(at).origin
	if ride and not _ride_over and ride.drives(at):
		return ride.transform_at(at).origin
	return global_position


## The tick a ride (EntryRide, VortexRide) is at when this machine runs
## [param tick]. Rides are numbered by the server's ticks; the pilot's client
## runs its ship ahead of them (the server applies its input for tick T at its
## tick T + k, PredictionClock), so there a ride is at T + k, as rails are
## (OrbitRails.tick_here). Whole ticks: k settles on a whole number, and a ride's
## start is a whole tick. Elsewhere, the tick itself.
func ride_tick(tick: int) -> int:
	return tick + roundi(_ride_clock_offset())


func _ride_clock_offset() -> float:
	if not is_predicted_here():
		return 0.0
	if reconciler.prediction_clock_override:
		return reconciler.prediction_clock_override.offset()
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server() or galaxy == null:
		return 0.0
	return galaxy.prediction_clock.offset()


## How fast it is moving: its body's velocity, or its speed along a ride into
## an entry vortex or out of an exit (held there, the body has none).
## Snapshots send this.
func motion_velocity() -> Vector3:
	if entry_ride or (not _ride_over and ride) or is_docked():
		return _ride_velocity
	var rails := get_component(OrbitRails) as OrbitRails
	if rails and rails.is_active():
		return rails.velocity()  # Kinematic: Jolt's own velocity lags a step.
	return linear_velocity


## Whether a vortex has the ship (riding into an entry, or out of an exit until
## its end tick): no one aboard controls it, and nothing aboard fires
## (WeaponsCapability; owner, 2026-12-05).
func is_riding() -> bool:
	return entry_ride != null or (not _ride_over and ride != null)


## Whether a station's dock holds it (CapitalDocking): its engines are off.
func is_docked() -> bool:
	return docking != null and docking.is_docked()


## Starts riding into an entry vortex: [param data] is EntryRide.to_data().
func start_entry_ride(data: Dictionary) -> void:
	entry_ride = EntryRide.from_data(data)


## The pilot's client: our prediction took the ship into an entry vortex, the
## server's ship didn't go (ShipReconciler.ride_overrides). We fly it again
## (unless replaying from the server's state crosses again: it was only late).
func cancel_entry_ride() -> void:
	Log.log(["Ship ", name, ": the server didn't take it into the vortex yet; flying again"],
			Log.MessageType.INFO)
	entry_ride = null
	entry_ride_confirmed = false
	_ride_velocity = Vector3.ZERO
	_ride_offset = Vector3.ZERO
	_entry_held = false
	freeze = false


## Clients of the players aboard: the server's ride into an entry vortex. The
## pilot's replaces the one their prediction started (the same, unless it
## mispredicted), easing over to it; a passenger's keeps it for their flash and
## for the helm, if they take it partway (prediction then follows it).
@rpc("authority", "call_remote", "reliable")
func _receive_entry_ride(data: Dictionary) -> void:
	var ours := entry_ride
	var shown := global_position
	start_entry_ride(data)
	entry_ride_confirmed = true
	if not is_predicted_here():
		return
	var tick := NetworkTime.tick
	var at := ride_tick(tick)
	var apart := INF if ours == null \
			else ours.transform_at(at).origin.distance_to(entry_ride.transform_at(at).origin)
	if apart > 0.001:
		reconciler.corrections += 1  # Counted in the prediction report.
		Log.log(["Entry ride from the server is ", snappedf(apart, 0.001), " m from ours (ticks ",
				ours.start_tick if ours else -1, " vs ", entry_ride.start_tick, "); easing over"],
				Log.MessageType.INFO)
	ease_onto_entry_ride(tick, shown)


## The pilot's client: the ship is shown at [param shown] at the start of
## [param tick], and its entry ride has just changed: it eases over to the ride
## (CorrectionSmoother's pace) instead of jumping.
func ease_onto_entry_ride(tick: int, shown: Vector3) -> void:
	var at := ride_tick(tick)
	var truth := entry_ride.transform_at(at)
	_ride_offset = shown - truth.origin
	# Wider than CorrectionSmoother's: riding at km/s, a few ticks are hundreds of metres.
	if _ride_offset.length() > RIDE_SNAP_DISTANCE:
		_ride_offset = Vector3.ZERO
	reconciler.smoother.reset()
	_entry_held = true
	_hold_on(Transform3D(truth.basis, truth.origin + _ride_offset), entry_ride.velocity_at(at))


## The entry vortex whose mouth a ship going from world [param from] to
## [param to] came in through at [param tick], or null. Also for replays
## (ShipReconciler.reconcile).
func entry_crossed(from: Vector3, to: Vector3, tick: int) -> VortexHazard:
	var system: System = null
	for f: VortexForce in get_tree().get_nodes_in_group(VortexForce.GROUP):
		if f.object == null or f.object.is_queued_for_deletion():
			continue
		if system == null:
			system = System.find_for(self)
		if System.find_for(f) != system:
			continue
		var hazard: VortexHazard = f.object.get_component(VortexHazard)
		if hazard and f.object.get_component(JumpEntrance) and hazard.crossed_mouth(from, to, tick):
			return hazard
	return null


## Starts riding into [param hazard]'s vortex from this machine's tick
## [param tick], the ship then at [param at] moving at [param velocity].
## Returns the ride's data, numbered by the server's ticks (ride_tick).
func begin_entry_ride(hazard: VortexHazard, at: Transform3D, velocity: Vector3, tick: int) -> Dictionary:
	var entrance: JumpEntrance = hazard.object.get_component(JumpEntrance)
	# The vortex's frame and motion where this machine has it at tick.
	var ride := EntryRide.into(hazard, at, velocity, visual_radius(), tick,
			roundi(entrance.entry_seconds / NetworkTime.ticktime),
			roundi(entrance.smooth_seconds / NetworkTime.ticktime),
			OrbitRails.velocity_of(hazard.object, tick), OrbitRails.acceleration_of(hazard.object, tick))
	var shift := ride_tick(tick) - tick
	ride.start_tick += shift
	ride.end_tick += shift
	var data := ride.to_data()
	start_entry_ride(data)
	return data


## Server and the pilot's client, each tick before the ship flies: whether it
## has just come in through an open entry vortex's mouth (from where it was at
## the last check). Then it rides in (EntryRide) from this tick: its pilot has
## lost control. The server tells the clients of the players aboard its ride.
func check_entry(tick: int) -> void:
	var here := global_position
	var from := _entry_check_from
	_entry_check_from = here
	if entry_ride or from == Vector3.INF or (not _ride_over and ride):
		return
	var hazard := entry_crossed(from, here, tick)
	if hazard == null:
		return
	var data := begin_entry_ride(hazard, global_transform, linear_velocity, tick)
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	for c in get_crew():
		# Only clients that have this ship (an RPC to a node it lacks fails).
		if c.is_player() and c.player_connected and not c._plays_here() \
				and c.multiplayer_id in multiplayer.get_peers() and interest.confirmed.has(c.multiplayer_id):
			_receive_entry_ride.rpc_id(c.multiplayer_id, data)
## Server: launch and recovery traffic (DeckControl), made when first used.
var deck: DeckControl:
	get:
		if _deck == null:
			_deck = DeckControl.new(self)
		return _deck
var _deck: DeckControl = null

## Set to treat this ship as predicted on this machine (unit tests).
var prediction_forced := false
## The pilot's client: a launch arm or a dock (CapitalDocking) here holds this
## ship (it is placed there as drawn with the station, not at the server's
## frozen states).
var held_by_local_arm := false
## The server tick the spawn's pose and velocities are at (spawn only). On the
## server it reads as NetworkTime.tick, the tick ships' state is at between
## and during ticks (as snapshots are stamped), when the spawn is sent; a
## client keeps what its spawn said (-1: none). The pilot's client holds a new
## ship from it until the first state (ShipReconciler.hold_tick).
var spawn_tick: int:
	get:
		return _spawn_tick if _spawn_tick >= 0 else NetworkTime.tick
	set(value):
		_spawn_tick = value
var _spawn_tick := -1
## Its motion as snapshots: sent by the server, drawn on clients (N4b/N4c).
var snapshots := ShipSnapshots.new(self)
## The tachyon beam its pilot follows in hyperspace (BeamSense).
var beam := BeamSense.new(self)
## Own-ship prediction: the server's states to the pilot, the pilot's client
## replaying its input from them (N3b/N3c).
var reconciler := ShipReconciler.new(self)
## What "stopped" means for this ship: its reference body (star systems step 4).
var reference := ShipReference.new()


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

func _ready() -> void:
	# If in editor simply disable processing as it's not needed here
	if (Engine.is_editor_hint()):
		set_physics_process(false)
	super()
	# Ships move by FlightIntegrator, not Jolt's force integration (see _fly).
	# Stations don't fly; Jolt keeps them as they are.
	custom_integrator = not is_station
	if _spawn_tick >= 0 and not is_station:  # A client: where the spawn put it, and at which tick.
		var spawned := FlightIntegrator.FlightState.new()
		spawned.transform = global_transform
		spawned.linear_velocity = linear_velocity
		spawned.angular_velocity = angular_velocity
		reconciler.spawned(spawned, _spawn_tick)
	# No Galaxy when a ship runs on its own (tests, tools).
	if galaxy:
		destroyed.connect(galaxy.spawns.on_ship_destroyed)
		destroyed.connect(KillPay.on_destroyed)
		destroyed.connect(galaxy.escort_pay.lost)
		snapshots.clock = galaxy.snapshot_clock


func _health_changed() -> void:
	if has_node("SubViewportCenter"):
		$SubViewportCenter/center_ui.set_health(health)


func _kind_label() -> String:
	return "Ship"


## Server only. Creates a crew member from [method Character.pilot_data] or
## [method Character.serialize] data. It goes through the CrewMultiplayerSpawner
## so every client gets the character too; a plain add_child() would exist only
## on the server. Returns null if the ship is full.
func spawn_crew(data: Dictionary) -> Character:
	if not has_crew_room():
		Log.log(["No room for ", data.get("name"), " on ", name], Log.MessageType.WARNING)
		return null
	var pilot: Character = $CrewMultiplayerSpawner.spawn(data)
	Log.detail(Log.Category.CREW, ["Crew ", pilot.name, " spawned on ", name])
	if galaxy:
		galaxy.fog.refresh()  # Their client may only now know this ship (N5a2).
	if pilot.is_player():
		# Only to a connected player: an away one (the journal brings them back
		# with peer 0, and rpc_id(0) is everyone) gets their view on rejoining.
		var reachable := pilot.player_connected and (pilot.multiplayer_id == multiplayer.get_unique_id()
				or pilot.multiplayer_id in multiplayer.get_peers())
		if reachable:
			set_camera.rpc_id(pilot.multiplayer_id)
		# A carrier with a ready room seats arriving players there (its HUD has
		# Launch); otherwise they are passengers with the passenger HUD.
		var room := ready_room()
		if (room == null or not room.occupy(pilot)) and reachable:
			set_capital_ui.rpc_id(pilot.multiplayer_id)
	return pilot


## Whether one more person fits aboard.
func has_crew_room() -> bool:
	return $Crew.get_child_count() < $Crew.max_crew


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
	if passenger_camera == null:  # Fighters have none (no camera_path): keep the view as it is.
		return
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
	super()
	# Crew that board later follow Interest too.
	if multiplayer.is_server():
		var crew := get_node_or_null("Crew")
		if crew and not crew.child_entered_tree.is_connected(interest.follow):
			crew.child_entered_tree.connect(interest.follow)


func _exit_tree() -> void:
	NetworkTime.on_tick.disconnect(_on_tick)
	NetworkTime.after_tick_loop.disconnect(_after_tick_loop)


func _after_tick_loop() -> void:
	if multiplayer.is_server():
		reconciler.send_state()
		if not on_rails():  # Every machine places it from the tick (OrbitRails).
			# Stamped with the tick its state is at: after tick N's step the ship
			# is at N+1, as rails (OrbitRails.transform_after) and shots count
			# it. Stamped N, clients drew it a tick of its motion off its body
			# and its shots (37.6 m beside B5; frame run 2026-12-09).
			snapshots.send(NetworkTime.tick)
		# Each remote player gunning a turret: its angles, for their prediction.
		for console in $Consoles.get_children():
			var turret := (console as Console).get_capability(TurretCapability) if console is Console else null
			if turret:
				turret.send_state()
	elif is_predicted_here():
		reconciler.report()


## Clients: this ship's state at server tick [param tick] (after the step of
## the tick before). Unreliable and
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
		turrets := PackedByteArray(), applied_at := -1) -> void:
	# The pilot gets no snapshots of their own ship, so its turrets come here.
	if not turrets.is_empty():
		show_turret_angles(decode_turret_angles(turrets))
	if not is_predicted_here():
		return
	var server := FlightIntegrator.FlightState.new()
	server.transform = server_transform
	server.linear_velocity = server_velocity
	server.angular_velocity = server_spin
	reconciler.receive(ack, server, frozen, queued, cushion, applied_at)


## The pilot's client: how well the ship receives a beam (BeamSense). Not
## ordered: a late one is put right 0.1 s later.
@rpc("authority", "call_remote", "unreliable")
func _receive_beam(strength: float, toward: Vector3) -> void:
	if not multiplayer.is_server():
		beam.receive(strength, toward)


## One netfox tick (netcode slice N2), in on_tick: characters have already
## handed this tick's input to the helms (before_tick); the zone steps after
## (after_tick, ZoneStepper).
func _on_tick(dt: float, tick: int) -> void:
	_rollback_tick(dt, tick, true)


## The ship's whole tick, in a fixed order: helms set thruster power, then the
## ship flies with it. Prediction (N3) will replay ticks through here.
func _rollback_tick(dt, tick, is_fresh):
	if not is_station:
		_update_reference(tick)
	var helms := _helms()
	if is_predicted_here() and not is_station:
		# Recorded before the helms run (they write assisted throttle back), and
		# while frozen too: the server may already have let go of the ship.
		reconciler.prediction.record(tick, helms.map(func(h: HelmCapability) -> Dictionary: return h.input_record()))
		reconciler.hold_tick(tick)  # Settling: held on the server's states (ShipReconciler.reconcile).
	var docked := is_docked()
	for helm in helms:
		if docked:  # No engines, whatever the pilot does.
			helm.system.request_thrust(Vector3.ZERO, Vector3.ZERO)
		else:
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
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		beam.server_tick(tick)
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server() or is_predicted_here():
		check_entry(tick)
	_follow_ride(tick)
	if docking:
		docking.hold(tick)
	if custom_integrator and not freeze:  # Frozen: held by a launch arm or a dock, or riding.
		_fly(dt, tick)
	_carry_hull(dt)
	_set_emissions(emissions_for(ShipSensors.thrust_now(self)))
	acceleraction = (linear_velocity - start_velocity) / dt
	start_velocity = linear_velocity


## Riding out of an exit vortex (ride), on the server and on the pilot's
## client (others draw it from snapshots): held where the ride has it after
## [param tick]; from its end tick the pilot has it, flying out of the mouth.
func _follow_ride(tick: int) -> void:
	if not (not multiplayer.has_multiplayer_peer() or multiplayer.is_server() or is_predicted_here()):
		return
	var at := ride_tick(tick)  # Rides count the server's ticks.
	if entry_ride and entry_ride.drives(at):
		# Only the server destroys, where tick and ride tick are one.
		if tick > entry_ride.end_tick + EntryRide.LOST_TICKS \
				and (not multiplayer.has_multiplayer_peer() or multiplayer.is_server()):
			Log.log(["Ship ", name, " was lost in the jump vortex (nothing took it to hyperspace)"],
					Log.MessageType.WARNING)
			destroy()
			return
		var to := entry_ride.transform_at(at + 1)
		if not _entry_held and at > entry_ride.start_tick and is_predicted_here():
			# Ridden here only from partway (a passenger took the helm): from
			# where it was drawn, easing over.
			ease_onto_entry_ride(tick + 1, global_position)
		_entry_held = true
		_ride_offset *= CorrectionSmoother.KEEP  # A changed ride easing in (ease_onto_entry_ride).
		if _ride_offset.length_squared() < 1e-8:
			_ride_offset = Vector3.ZERO
		_hold_on(Transform3D(to.basis, to.origin + _ride_offset), entry_ride.velocity_at(at + 1))
		return
	if ride == null or _ride_over:
		return
	if ride.drives(at):
		_hold_on(ride.transform_at(at + 1), ride.velocity_at(at + 1))
		return
	if at < ride.start_tick:
		return
	var out := ride.transform_at(ride.end_tick)
	var velocity := ride.exit_velocity()
	ride_data = {}
	_ride_velocity = Vector3.ZERO
	freeze = false
	place(out)
	linear_velocity = velocity
	angular_velocity = Vector3.ZERO


## Held on a ride, or docked (CapitalDocking), at [param to], moving at
## [param velocity] with it.
func _hold_on(to: Transform3D, velocity: Vector3) -> void:
	freeze = true
	place(to)  # Placed, not flown: frozen, the step leaves it there.
	# Not on the body: Jolt takes a frozen body's velocity as a conveyor-belt
	# surface for whatever touches it. Snapshots send it (motion_velocity),
	# so others draw the ride smoothly.
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_ride_velocity = velocity


## Its hull bodies, moved with it through each step (CarriedHull); made on its
## first flown tick, null where it isn't flown here.
var _hull: CarriedHull


## Hull bodies below the ship are given its place after this tick's step, so
## they move with it at its velocity: where it is flown (the server, the
## pilot's prediction) from its flight; on a client drawing it from snapshots,
## from its drawn place and velocity.
func _carry_hull(dt: float) -> void:
	if on_rails():
		return  # OrbitRails places a railed object's hull.
	var drawn := snapshots.is_drawn_here()
	if not drawn and multiplayer.has_multiplayer_peer() and not multiplayer.is_server() \
			and not is_predicted_here():
		return
	if _hull == null:
		_hull = CarriedHull.new(self)
	if _hull.is_empty():
		return
	if drawn:
		_hull.carry_drawn(snapshots.velocity(), dt)
	else:
		_hull.forget_drawn()
		_hull.carry(dt)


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
	var force := push[0] + outside_force(now, push[0], tick)
	var next := flight.step_velocity(now, force, push[1], dt)
	linear_velocity = next.linear_velocity
	angular_velocity = next.angular_velocity


## Every force on this ship in state [param s] at [param tick] besides its own
## [param thrust_force]: open jump vortices, its system's gravity, and its
## medium's current and speed limit. The server's flight and the pilot's prediction replays
## (ShipPrediction.reconcile) both add it.
func outside_force(s: FlightIntegrator.FlightState, thrust_force: Vector3, tick: int) -> Vector3:
	var force := vortex_force(s, thrust_force, tick) + gravity_force(s, tick)
	return force + medium_force(s, thrust_force + force, tick)


## What the medium does to this ship in state [param s] under [param force] at
## [param tick]: its zone's current carries it along (System.current_at: as the
## current changes, so does the ship's velocity, and its motion through the
## medium stays), and its zone's speed limit holds that motion to the limit
## (System.speed_limit). A force, not a change of velocity in FlightIntegrator,
## so it goes everywhere outside_force does, the pilot's replays included. The
## limit changes only how fast, never which way. Time through seconds_for: the
## pilot's client must ask for the current of the server's tick, not its own.
func medium_force(s: FlightIntegrator.FlightState, force: Vector3, tick: int) -> Vector3:
	var system := get_current_system()
	if system == null or flight == null or flight.inverse_mass <= 0.0 \
			or (system.speed_limit <= 0.0 and system.currents_rms <= 0.0):
		return Vector3.ZERO
	var per_newton := flight.inverse_mass * NetworkTime.ticktime  # Speed gained in a tick.
	var next := s.linear_velocity + force * per_newton
	var seconds := seconds_for(tick)
	var current := system.current_at(s.transform.origin, seconds)
	# Where it will be when the next tick asks (to within a millimetre), so
	# nothing is lost or gained between ticks.
	var then := system.current_at(s.transform.origin + next * NetworkTime.ticktime,
			seconds + NetworkTime.ticktime)
	var through := next - current
	if system.speed_limit > 0.0:
		through = through.limit_length(system.speed_limit)
	return (then + through - next) / per_newton


## Its system's gravity on this ship in state [param s] at [param tick], world
## space (star systems step 3): Ephemeris.gravity_at, the pull of the body
## whose SOI it is in plus that body's own acceleration on its rails, so a ship
## beside Babylon 5 falls round Epsilon III with it. On the pilot's client the
## tick is moved to the server tick its prediction runs at (PredictionClock),
## where the server worked it out. None in a system without bodies.
func gravity_force(s: FlightIntegrator.FlightState, tick: int) -> Vector3:
	if flight == null or flight.inverse_mass <= 0.0:
		return Vector3.ZERO
	var ephemeris := _ephemeris()
	if ephemeris == null:
		return Vector3.ZERO
	return ephemeris.gravity_at(s.transform.origin, seconds_for(tick)) / flight.inverse_mass


## Ephemeris seconds for this machine's [param tick]: on the pilot's client
## its predicted ship runs ahead of its tick (PredictionClock), so the tick is
## moved to the server tick it stands for, where the server works things out.
func seconds_for(tick: int) -> float:
	var at := float(tick)
	if is_predicted_here() and multiplayer.has_multiplayer_peer() and not multiplayer.is_server() and galaxy:
		at += galaxy.prediction_clock.offset()
	return System.seconds_at(at)


## What "stopped" means for this ship at this machine's [param tick] (its
## reference body's velocity, ShipReference; star systems step 4). Zero in a
## system without bodies. -1: the present tick.
func reference_velocity(tick := -1) -> Vector3:
	var ephemeris := _ephemeris()
	if ephemeris == null:
		return Vector3.ZERO
	var at := NetworkTime.tick if tick < 0 else tick
	return reference.velocity_at(ephemeris, at, seconds_for(at))


## Its velocity relative to what "stopped" means for it (reference_velocity):
## what its pilot sees as its speed.
func relative_velocity() -> Vector3:
	return snapshots.velocity() - reference_velocity()


## Its reference body for the HUD ("BABYLON 5", "EPSILON III"), or "" in a
## system without bodies.
func reference_name() -> String:
	return String(reference.body).replace("_", " ").to_upper()


func _update_reference(tick: int) -> void:
	var ephemeris := _ephemeris()
	reference.update(ephemeris, global_position, seconds_for(tick) if ephemeris else 0.0, tick)


## Its system's bodies, or null in a system without (or out of a system).
func _ephemeris() -> Ephemeris:
	var system := get_current_system()
	var ephemeris := system.ephemeris if system else null
	return ephemeris if ephemeris and ephemeris.valid else null


## The force, world space, that open jump vortices put on this ship in state
## [param s] with its own [param thrust] at [param tick] (VortexForce: an entry
## pulls it in, an exit pushes it out). The server's flight and the pilot's
## prediction replays (ShipPrediction.reconcile) both add it.
func vortex_force(s: FlightIntegrator.FlightState, thrust_force: Vector3, tick: int) -> Vector3:
	if flight == null or flight.inverse_mass <= 0.0:
		return Vector3.ZERO
	return VortexForce.total_on(self, s.transform.origin, s.linear_velocity, thrust_force,
			1.0 / flight.inverse_mass, NetworkTime.ticktime, tick)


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
func replay_thrust(inputs: Variant, s: FlightIntegrator.FlightState, tick := -1) -> Array[Vector3]:
	var helms := _helms()
	var to_ship := s.transform.basis.transposed()
	var local_velocity := to_ship * (s.linear_velocity - reference_velocity(tick))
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
	var engines_in_ship := engines.transform
	for thruster in engines.thrusters:
		if thruster.power == 0.0:
			continue  # Most are off, most of the time: no force to add.
		var f: Vector3 = basis * thruster.force_vector
		force += f
		if thruster.trimmed:  # A gyroscope cancels its torque (Thruster.trimmed).
			continue
		# Where it sits in the ship's frame, with the Engines node's own transform:
		# the Hyperion's is turned half a turn, and its position alone mirrored
		# every lever arm, so each turn came out reversed (2026-11-29).
		var at: Vector3 = engines_in_ship * thruster.position
		torque += (basis * at - center_of_mass).cross(f)
	return [force, torque]


func _process(_delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and not on_rails():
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


## Whether it launches fighters: a freighter doesn't (Ship.tscn's bare Spawner).
func has_launch_bays() -> bool:
	return $Spawner.has_method(&"find_free_spawner")


## [launch_point, position] for a free launch bay, or [] when none is free.
## launch_point has spawn_ship(ship). Each carrier's Spawner node implements it,
## and a hangar may name its own bays instead (ShipStorage.launch_points, #47:
## Babylon 5's main hangar launches from the main bay): [param hangar]'s, when
## given and it names any. The Spawner's health stands for all its launch
## bays, a hangar's own too, until they get health of their own.
func find_free_spawner(hangar: ShipStorage = null) -> Array:
	if SystemHealth.efficiency_of($Spawner) <= 0.0:
		return []  # Its launch bays are destroyed (consoles slice 2).
	if hangar and not hangar.launch_points.is_empty():
		for point in hangar.launch_points:
			var found: Array = point.find_free_spawner(deck.may_launch_from) if point else []
			if not found.is_empty():
				return found
		return []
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


## Client and host: what the captain's access is aboard, as last sent
## (ShipCaptain.view); the console list's Access section reads it.
var access_view := {}


## A client aboard asks to be shown who is captain and the access
## (ShipCaptain.view), answered to that peer only. Who asks comes from the
## connection.
@rpc("any_peer", "call_local", "reliable")
func request_access_view() -> void:
	if not multiplayer.is_server():
		return
	var character := _requesting_character()
	if character:
		_tell_access(character, ShipCaptain.view(self))


## The captain asks to set who may use the consoles ([param access], a
## ShipOwnership.Access; [param min_rank] under RANK). ShipCaptain checks the
## sender is captain and the values; every player aboard is shown the change.
@rpc("any_peer", "call_local", "reliable")
func request_set_access(access: int, min_rank: int) -> void:
	if multiplayer.is_server():
		_access_change(func(c: Character) -> String: return ShipCaptain.set_access(self, c, access, min_rank))


## The captain asks to put [param id] (a pilot ID) on the crew list
## ([param on]) or take them off; [param player]: [param id] is a player ID
## (ShipCaptain.set_crew).
@rpc("any_peer", "call_local", "reliable")
func request_crew_list(id: int, on: bool, player := false) -> void:
	if multiplayer.is_server():
		_access_change(func(c: Character) -> String: return ShipCaptain.set_crew(self, c, id, on, player))


## The captain, or the faction's leader, asks to make [param pilot_id] captain.
@rpc("any_peer", "call_local", "reliable")
func request_make_captain(pilot_id: int) -> void:
	if multiplayer.is_server():
		_access_change(func(c: Character) -> String: return ShipCaptain.set_captain(self, c, pilot_id))


## Server: runs [param change] for the sender's character aboard; on success
## shows every player aboard the new view, else tells the sender why not.
func _access_change(change: Callable) -> void:
	var character := _requesting_character()
	if character == null:
		return
	var why: String = change.call(character)
	if why:
		Log.log([character.name, " asks to change access aboard ", name, ": ", why], Log.MessageType.WARNING)
		_tell_access(character, ShipCaptain.view(self))
		return
	tell_players(&"_receive_access_view", ShipCaptain.view(self))


## Server: shows [param character]'s player [param view], if connected.
func _tell_access(character: Character, view: Dictionary) -> void:
	if not character.player_connected:
		return
	if character._plays_here():
		_receive_access_view(view)
	elif character.multiplayer_id in multiplayer.get_peers():
		_receive_access_view.rpc_id(character.multiplayer_id, view)


@rpc("authority", "call_remote", "reliable")
func _receive_access_view(view: Dictionary) -> void:
	access_view = view
	if not multiplayer.is_server():
		ShipCaptain.apply_view(self, view)  # The server's ownership is the real one.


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


## Client: a one-line answer by comms to a request from this ship that isn't
## about docking (a jump gate's refusal); the HUD's CommsReplyLabel shows it.
@rpc("authority", "call_remote", "reliable")
func _receive_comms_reply(text: String) -> void:
	comms_reply = text
	comms_reply_usec = Time.get_ticks_usec()


## A player asks this station or carrier, by comms, to escort the ship they pilot
## (EscortRequest). Who asks comes from the connection. They hear back through
## _receive_escort_status.
@rpc("any_peer", "call_local", "reliable")
func request_escort() -> void:
	var asker := _sender_character() if multiplayer.is_server() else null
	var ship := DockingPolicy.piloted_by(asker)
	if ship:
		EscortRequest.ask(galaxy, self, ship, asker)


## A player sends the escort of the ship they pilot back here.
@rpc("any_peer", "call_local", "reliable")
func cancel_escort() -> void:
	var ship := DockingPolicy.piloted_by(_sender_character()) if multiplayer.is_server() else null
	if ship:
		EscortRequest.dismiss(galaxy, self, ship)


## Client: whose escort this ship has now, and a line about it (EscortRequest.tell).
@rpc("authority", "call_remote", "reliable")
func _receive_escort_status(status: Dictionary) -> void:
	escort_from = status.from
	_receive_comms_reply(status.text)


## Server: notes who did it (DamageLog), then takes it (SpaceObject.take_shot).
func take_shot(damage: float, shot: Shot, at := Vector3.INF) -> void:
	if shot and not invulnerable:
		damage_log.note(shot, self, damage)
	super(damage, shot, at)


## Server: calls [param method] with [param arg] for every connected player
## aboard: directly for the one playing on this machine, by RPC for the rest.
func tell_players(method: StringName, arg: Variant) -> void:
	for c in get_crew():
		if not c.is_player() or not c.player_connected:
			continue
		if c._plays_here():
			call(method, arg)
		elif c.multiplayer_id in multiplayer.get_peers():
			rpc_id(c.multiplayer_id, method, arg)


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


## What this ship gives off with [param thrust_newtons] of thrust, as (EM,
## neutrino, gravimetric). See ShipSensors.
func emissions_for(thrust_newtons: float) -> Vector3:
	return ShipSensors.emissions(em_output_base, neutron_output_base, drive, thrust_newtons)


## Server: whether this ship's sensors pick up [param other_ship] now
## (ShipSensors.detects, through its zone's sensor_medium; or a tachyon beam
## that ends at it, TachyonBeams). Changes nothing.
func can_sense(other_ship: SpaceObject) -> bool:
	var zone := System.find_for(self)
	var medium: SensorMedium = zone.sensor_medium if zone else null
	return sensor != null and (ShipSensors.detects(sensor, global_position, other_ship, medium)
			or (zone != null and zone.beams.reveals(sensor, global_position, other_ship)))


## Server: a sweep of [param other_ship]: can_sense, kept in detected_ships, and
## a hacked transponder close by is found out (Transponder.scanned).
func sensor_check(other_ship: SpaceObject) -> bool:
	Transponder.scanned(self, other_ship)
	var detected := can_sense(other_ship)
	if detected:
		if other_ship not in detected_ships:
			detected_ships.append(other_ship)
	else:
		detected_ships.erase(other_ship)
	return detected
