class_name ShipRides
extends RefCounted
## A ship's rides through jump vortices: into a yellow entry (EntryRide, hyperspace
## slice 1c) and out of a blue exit (VortexRide). Each Ship owns one
## (Ship.rides) and asks it once a tick whether the ship has flown into an entry
## (check_entry) and where a ride has it (follow).
##
## A vortex that has the ship takes it from its pilot: the ship is frozen and
## placed each tick (Ship.hold_on). The server and the pilot's client both work
## the ride out from the tick, so prediction has nothing to correct
## (ShipReconciler.ride_overrides); other clients draw it from snapshots.
##
## Two things stay on the ship, for their paths there: the synced property
## Ship.ride_data, which reads and sets data here, and the RPC
## Ship._receive_entry_ride, which calls receive_entry.

## Gaps beyond this onto an entry ride snap instead of easing, metres.
const SNAP_DISTANCE := 2000.0

## Riding out of a blue exit vortex (VortexRide.to_data), or empty. Spawn
## data (Ship.ride_data): the pilot's client gets it with the ship and places its
## own ship on the ride as the server does. Cleared when the ride ends.
var exit_data := {}:
	set(data):
		exit_data = data
		if not data.is_empty():
			exit = VortexRide.from_data(data)
		_exit_over = data.is_empty()
## The last ride out of an exit vortex, or null; kept after it ends: the pilot's
## client still gets the server's states from during it (ShipReconciler).
var exit: VortexRide
var _exit_over := true
## Riding into a yellow entry vortex (hyperspace slice 1c), or null: from the
## tick it crossed the mouth until hyperspace takes it (or it dies). On the
## server and the pilot's client (check_entry); the server's replaces the
## client's own (receive_entry).
var entry: EntryRide
## The pilot's client: whether entry is the server's (else our prediction's).
var entry_confirmed := false
var _entry_check_from := Vector3.INF  # Where it was at the last mouth check.
var _entry_check_tick := 0  # And when: its system's rate may have changed since (System.step_ticks).
var _offset := Vector3.ZERO  # The pilot's client: shown minus ride, easing out.
var _entry_held := false  # Whether this machine has held the ship on its entry ride yet.

var _ship: Ship


func _init(ship: Ship) -> void:
	_ship = ship


## Where it is at the start of this machine's [param tick], while that tick's
## on_tick handlers run (VortexHazard, JumpEntrance). On a ride into or out of a
## vortex, the ride's own place then: follow may already have placed it
## for the tick's end, and on a gate's rails that is 37.6 m on, so what others
## saw would depend on who ticks first. A flying ship moves only in the step
## after on_tick: where it is.
func position_at_tick_start(tick: int) -> Vector3:
	var at := tick_here(tick)
	if entry and entry.drives(at):
		return entry.transform_at(at).origin
	if exit and not _exit_over and exit.drives(at):
		return exit.transform_at(at).origin
	return _ship.global_position


## The tick a ride (EntryRide, VortexRide) is at when this machine runs
## [param tick]. Rides are numbered by the server's ticks; the pilot's client
## runs its ship ahead of them (the server applies its input for tick T at its
## tick T + k, PredictionClock), so there a ride is at T + k, as rails are
## (OrbitRails.tick_here). Whole ticks: k settles on a whole number, and a ride's
## start is a whole tick. Elsewhere, the tick itself.
func tick_here(tick: int) -> int:
	return tick + roundi(_clock_offset())


func _clock_offset() -> float:
	if not _ship.is_predicted_here():
		return 0.0
	if _ship.reconciler.prediction_clock_override:
		return _ship.reconciler.prediction_clock_override.offset()
	if not _ship.multiplayer.has_multiplayer_peer() or _ship.multiplayer.is_server() or _ship.galaxy == null:
		return 0.0
	return _ship.galaxy.prediction_clock.offset()


## Whether a vortex has the ship (riding into an entry, or out of an exit until
## its end tick): no one aboard controls it, and nothing aboard fires
## (WeaponsCapability; owner, 2026-12-05).
func is_on() -> bool:
	return entry != null or (not _exit_over and exit != null)


## Starts riding into an entry vortex: [param data] is EntryRide.to_data().
func start_entry(data: Dictionary) -> void:
	entry = EntryRide.from_data(data)


## The pilot's client: our prediction took the ship into an entry vortex, the
## server's ship didn't go (ShipReconciler.ride_overrides). We fly it again
## (unless replaying from the server's state crosses again: it was only late).
func cancel_entry() -> void:
	Log.log(["Ship ", _ship.name, ": the server didn't take it into the vortex yet; flying again"],
			Log.MessageType.INFO)
	entry = null
	entry_confirmed = false
	_ship.held_velocity = Vector3.ZERO
	_offset = Vector3.ZERO
	_entry_held = false
	_ship.freeze = false


## Clients of the players aboard: the server's ride into an entry vortex. The
## pilot's replaces the one their prediction started (the same, unless it
## mispredicted), easing over to it; a passenger's keeps it for their flash and
## for the helm, if they take it partway (prediction then follows it).
func receive_entry(data: Dictionary) -> void:
	var ours := entry
	var shown := _ship.global_position
	start_entry(data)
	entry_confirmed = true
	if not _ship.is_predicted_here():
		return
	var tick := NetworkTime.tick
	var at := tick_here(tick)
	var apart := INF if ours == null \
			else ours.transform_at(at).origin.distance_to(entry.transform_at(at).origin)
	if apart > 0.001:
		_ship.reconciler.corrections += 1  # Counted in the prediction report.
		Log.log(["Entry ride from the server is ", snappedf(apart, 0.001), " m from ours (ticks ",
				ours.start_tick if ours else -1, " vs ", entry.start_tick, "); easing over"],
				Log.MessageType.INFO)
	ease_onto_entry(tick, shown)


## The pilot's client: the ship is shown at [param shown] at the start of
## [param tick], and its entry ride has just changed: it eases over to the ride
## (CorrectionSmoother's pace) instead of jumping.
func ease_onto_entry(tick: int, shown: Vector3) -> void:
	var at := tick_here(tick)
	var truth := entry.transform_at(at)
	_offset = shown - truth.origin
	# Wider than CorrectionSmoother's: riding at km/s, a few ticks are hundreds of metres.
	if _offset.length() > SNAP_DISTANCE:
		_offset = Vector3.ZERO
	_ship.reconciler.smoother.reset()
	_entry_held = true
	_ship.hold_on(Transform3D(truth.basis, truth.origin + _offset), entry.velocity_at(at))


## The entry vortex whose mouth a ship going from world [param from] to
## [param to], [param ticks] later, came in through at [param tick], or null. Also for replays
## (ShipReconciler.reconcile).
func entry_crossed(from: Vector3, to: Vector3, tick: int, ticks := 1) -> VortexHazard:
	var system: System = null
	for f: VortexForce in _ship.get_tree().get_nodes_in_group(VortexForce.GROUP):
		if f.object == null or f.object.is_queued_for_deletion():
			continue
		if system == null:
			system = System.find_for(_ship)
		if System.find_for(f) != system:
			continue
		var hazard: VortexHazard = f.object.get_component(VortexHazard)
		if hazard and f.object.get_component(JumpEntrance) and hazard.crossed_mouth(from, to, tick, ticks):
			return hazard
	return null


## Starts riding into [param hazard]'s vortex from this machine's tick
## [param tick], the ship then at [param at] moving at [param velocity].
## Returns the ride's data, numbered by the server's ticks (tick_here).
func begin_entry(hazard: VortexHazard, at: Transform3D, velocity: Vector3, tick: int) -> Dictionary:
	var entrance: JumpEntrance = hazard.object.get_component(JumpEntrance)
	# The vortex's frame and motion where this machine has it at tick.
	var started := EntryRide.into(hazard, at, velocity, _ship.visual_radius(), tick,
			roundi(entrance.entry_seconds / NetworkTime.ticktime),
			roundi(entrance.smooth_seconds / NetworkTime.ticktime),
			OrbitRails.velocity_of(hazard.object, tick), OrbitRails.acceleration_of(hazard.object, tick))
	var shift := tick_here(tick) - tick
	started.start_tick += shift
	started.end_tick += shift
	var data := started.to_data()
	start_entry(data)
	return data


## Server and the pilot's client, each tick before the ship flies: whether it
## has just come in through an open entry vortex's mouth (from where it was at
## the last check). Then it rides in (EntryRide) from this tick: its pilot has
## lost control. The server tells the clients of the players aboard its ride.
func check_entry(tick: int) -> void:
	var here := _ship.global_position
	var from := _entry_check_from
	var since := clampi(tick - _entry_check_tick, 1, LaunchOptions.MAX_QUIET_TICKS)
	_entry_check_from = here
	_entry_check_tick = tick
	if entry or from == Vector3.INF or (not _exit_over and exit):
		return
	var hazard := entry_crossed(from, here, tick, since)
	if hazard == null:
		return
	var data := begin_entry(hazard, _ship.global_transform, _ship.linear_velocity, tick)
	if not _ship.multiplayer.has_multiplayer_peer() or not _ship.multiplayer.is_server():
		return
	for c in _ship.get_crew():
		# Only clients that have this ship (an RPC to a node it lacks fails).
		if c.is_player() and c.player_connected and not c._plays_here() \
				and c.multiplayer_id in _ship.multiplayer.get_peers() and _ship.interest.confirmed.has(c.multiplayer_id):
			_ship._receive_entry_ride.rpc_id(c.multiplayer_id, data)


## Each tick a ride may have the ship, on the server and on the pilot's
## client (others draw it from snapshots): held where the ride has it after
## [param tick]; from an exit ride's end tick the pilot has it, flying out of the
## mouth.
func follow(tick: int) -> void:
	if not (not _ship.multiplayer.has_multiplayer_peer() or _ship.multiplayer.is_server() or _ship.is_predicted_here()):
		return
	var at := tick_here(tick)  # Rides count the server's ticks.
	if entry and entry.drives(at):
		# Only the server destroys, where tick and ride tick are one.
		if tick > entry.end_tick + EntryRide.LOST_TICKS \
				and (not _ship.multiplayer.has_multiplayer_peer() or _ship.multiplayer.is_server()):
			Log.log(["Ship ", _ship.name, " was lost in the jump vortex (nothing took it to hyperspace)"],
					Log.MessageType.WARNING)
			_ship.destroy("it was lost in the jump vortex")
			return
		var to := entry.transform_at(at + _ship.step_ticks)
		if not _entry_held and at > entry.start_tick and _ship.is_predicted_here():
			# Ridden here only from partway (a passenger took the helm): from
			# where it was drawn, easing over.
			ease_onto_entry(tick + 1, _ship.global_position)
		_entry_held = true
		_offset *= CorrectionSmoother.KEEP  # A changed ride easing in (ease_onto_entry).
		if _offset.length_squared() < 1e-8:
			_offset = Vector3.ZERO
		_ship.hold_on(Transform3D(to.basis, to.origin + _offset), entry.velocity_at(at + _ship.step_ticks))
		return
	if exit == null or _exit_over:
		return
	if exit.drives(at):
		var to := mini(at + _ship.step_ticks, exit.end_tick)
		_ship.hold_on(exit.transform_at(to), exit.velocity_at(to))
		return
	if at < exit.start_tick:
		return
	var out := exit.transform_at(exit.end_tick)
	var velocity := exit.exit_velocity()
	if _ship.step_ticks > 1:  # It ended partway through the last long step.
		out.origin += velocity * (at - exit.end_tick) * NetworkTime.ticktime
	exit_data = {}
	_ship.held_velocity = Vector3.ZERO
	_ship.freeze = false
	_ship.place(out)
	_ship.linear_velocity = velocity
	_ship.angular_velocity = Vector3.ZERO
