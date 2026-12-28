class_name ShipReconciler
extends RefCounted
## Own-ship prediction's network side (netcode N3b/N3c, N4a, time dilation).
## Each Ship owns one (Ship.reconciler). After each tick loop the server sends
## the remote pilot their ship's state and the last input tick it applied
## (send_state); the pilot's client starts again from it, replays its own
## recorded input since (reconcile, through ShipPrediction) and eases the
## correction in (CorrectionSmoother). The RPC itself, Ship._receive_state,
## stays on the ship: Godot routes RPCs by node path.

const REPORT_TICKS := 300  # Every 5 s at 60 Hz.
## The pilot's client: how many ticks after our prediction took the ship into
## an entry vortex a server state may still show it flying before we give the
## ride up (the server can cross a tick or two after us; its own ride comes by
## a reliable RPC, about when its first riding state does).
const ENTRY_SLACK_TICKS := 6
## The pilot's client: our ticks a newly predicted ship may be held while the
## prediction clock settles (see reconcile) before it is predicted anyway, so a
## clock that never quite reaches the server's k (a jittery link) can't leave
## the pilot without control. Settling takes about 10 x k ticks.
const SETTLE_TICKS_MAX := 300

## The pilot's client records its helms' input here each tick and replays it
## when the server's state arrives.
var prediction := ShipPrediction.new()
## Eases the server's corrections in over a few ticks instead of jumping (N4a).
var smoother := CorrectionSmoother.new()
## The client's lead controller, instead of Galaxy.input_lead (unit tests).
var input_lead_override: InputLead
## Tests: the clock to tell how far ahead our ship runs, instead of Galaxy's.
var prediction_clock_override: PredictionClock
## Corrections since the last prediction report.
var corrections := 0
## The pilot's client: true from when it starts predicting this ship until the
## prediction clock has settled. Until then the ship is held on the server's
## states (hold_tick), not predicted (see reconcile).
var settling := true

var _held: FlightIntegrator.FlightState  # The server's latest state while settling.
var _held_tick := 0  # The server tick _held is at.
var _held_placed := false  # Placed from a server state yet (held, or frozen on an arm).
var _settle_started := -1  # Our tick it was first held at (-1: not yet).
var _spawn: FlightIntegrator.FlightState  # Where the spawn put it, at server tick _spawn_tick.
var _spawn_tick := -1
var _held_from_spawn := false  # _held is the spawn's, not a server state's.

var _ship: Ship
var _largest_correction := 0.0
var _next_report_tick := 0
var _last_lead_usec := 0


func _init(ship: Ship) -> void:
	_ship = ship


## Server: tell the remote pilot where their ship is after the ticks just run,
## and which of their inputs that includes. Returns true when sent. A player who
## disconnected can still be seated here, so only connected peers are sent to.
func send_state() -> bool:
	var pilot := _ship.remote_pilot()
	if not can_send_to(pilot, _ship.multiplayer.get_peers()):
		return false
	# With how many of their inputs are queued, and the cushion: their client
	# steers how far ahead it runs from that (time dilation, InputLead). And the
	# server tick the acked input was applied at (PredictionClock), and the one this
	# state is from, which runs on without the ack while inputs are held up.
	_ship._receive_state.rpc_id(pilot.multiplayer_id, pilot.input_channel.last_applied_tick,
			_ship.global_transform, _ship.linear_velocity, _ship.angular_velocity, _ship.freeze,
			pilot.input_channel.queued(), pilot.input_channel.cushion, _ship.guns.encode_turret_angles(),
			pilot.input_channel.last_applied_at, NetworkTime.tick)
	return true


## Server: whether [param pilot] (or null) gets their ship's state now:
## connected (one of [param peers]), their inputs applied, and their client has
## confirmed it has this ship (ShipInterest.confirmed). Unreliable, a state sent
## earlier could overtake the spawn: after a zone move the pilot's input
## channel carries over, already applying, onto a ship new to their client.
func can_send_to(pilot: Character, peers: PackedInt32Array) -> bool:
	if pilot == null or pilot.input_channel.last_applied_tick < 0:
		return false
	return pilot.multiplayer_id in peers and _ship.interest.confirmed.has(pilot.multiplayer_id)


## The pilot's client: what Ship._receive_state brought. The server had
## [param queued] of our inputs waiting (-1: not sent), with a cushion of
## [param cushion], and applied input [param ack] at its tick
## [param applied_at] (-1: not sent). The state is from server tick
## [param state_tick] (-1: not sent).
func receive(ack: int, server: FlightIntegrator.FlightState, frozen: bool, queued: int,
		cushion: int, applied_at := -1, state_tick := -1) -> void:
	if queued >= 0:
		_steer_lead(queued, cushion)
	if applied_at >= 0 and ack >= 0:
		var clock := _clock()
		if clock:
			clock.observe(applied_at - ack)
	reconcile(server, ack, NetworkTime.tick - 1, frozen, applied_at, state_tick)


## The pilot's client: start again from [param server] (the server's state
## after applying input [param ack]) and replay our own ticks up to
## [param last_tick], the last one this client ran. While the server holds the
## ship [param frozen] (on a launch arm), the arm moves it, not the pilot: the
## client freezes it too and puts it exactly where the server has it, with no
## replay. Released, it is predicted again.
##
## A ship this client has just started predicting (a launch, taking the helm)
## is held until the prediction clock has eased to the server's k (settling):
## its spawn pose has no tick, and k is only known from the first state. Flown
## from the spawn as if our tick were the server's, a fighter launched from the
## Hyperion beside Babylon 5 was replayed 9 ticks (339 m) on by its first
## state, then sat ~226 m ahead of B5, which is drawn at the easing clock's
## tick, for a second (frame run 2026-12-09). Held, it is placed each tick at
## the server's latest state moved on to where rails are drawn (hold_tick), so
## it keeps beside B5; once the clock has settled, the replay starts where it
## already is. Meanwhile the pilot's input shows after a round trip, as on a
## launch arm (about 1 s at 50 ms; inside the launch's 2 s).
##
## [param state_tick] is the server tick the state is from (-1: not known), which
## the ack alone doesn't say: while our inputs are held up (the link or a machine
## stalls) the server holds the last one and ticks on, and after its own stall it
## uses a pile of them early. The replay starts from the state moved, coasting, to
## the server tick our clock says input [param ack] ends at, the one rails are drawn
## by. Left where it was, each held tick counted as a tick further on: beside
## Babylon 5 (46 m a tick) a 0.4 s stall threw the ship 1.1 km ahead of it, then
## back (issue 100).
func reconcile(server: FlightIntegrator.FlightState, ack: int, last_tick: int,
		frozen := false, applied_at := -1, state_tick := -1) -> void:
	var ship := _ship
	if state_tick < 0 and applied_at >= 0:
		state_tick = applied_at + 1  # After the step of the tick it applied our input at.
	var riding := ride_overrides(server, ack, last_tick, frozen, state_tick - 1 if state_tick >= 0 else -1)
	if riding.size() == 1:
		prediction.confirm(ack)
		_held = null
		return  # Our own ride drives it (Ship.rides.follow).
	if riding.size() == 2:
		server = riding[0]
		ack = riding[1]
		frozen = false
		# Our ride placed it from the tick, as the server's: nothing to hold
		# for, and the server's ticks aren't this state's.
		settling = false
		state_tick = -1
	if frozen:
		if not prediction.confirm(ack):
			return  # Older than a state already used.
		ship.freeze = true
		smoother.reset()
		_held = null
		_held_placed = true  # The arm holds it as long as the clock takes to settle.
		if not ship.held_by_local_arm:  # Else our own arm places it, drawn with the station.
			ship.place(server.transform)
		return
	if settling and _holds(applied_at, last_tick):
		if not prediction.confirm(ack):
			return  # Older than a state already used.
		ship.freeze = true
		smoother.reset()
		_held = server
		_held_from_spawn = false
		_held_tick = state_tick
		_held_placed = true
		if _settle_started < 0:
			_settle_started = last_tick
		hold_tick(last_tick)
		return
	_held = null
	if ship.freeze:
		ship.freeze = false  # Released by the arm.
	if ship.flight == null:
		ship.flight = FlightIntegrator.from_body(PhysicsServer3D.body_get_direct_state(ship.get_rid()))
	var clock := _clock()
	if clock and state_tick >= 0:
		# Asking eases it: in a system without rails nothing else does.
		var ahead := clock.tick_for(last_tick) - last_tick
		server = _coasted(server, ack + 1 + ahead - state_tick)
	var now := prediction.reconcile(server, ack, last_tick, ship.flight, NetworkTime.ticktime,
			ship.replay_thrust, ship.forces.total, _entry_crossing)
	if now == null:
		return  # Older than a state already used.
	if prediction.stopped_tick >= 0:
		# The replay came in through an entry vortex's mouth, as the server's
		# ship will (or did): ride in from there, as it does (slice 1c).
		var shown := ship.global_position
		ship.rides.begin_entry(prediction.stopped_by, now.transform, now.linear_velocity,
				prediction.stopped_tick)
		ship.rides.ease_onto_entry(last_tick + 1, shown)
		return
	ship.place(smoother.apply(ship.global_transform, now.transform))
	var error := smoother.last_correction
	if error > 0.001:
		corrections += 1
		_largest_correction = maxf(_largest_correction, error)
	ship.linear_velocity = now.linear_velocity
	ship.angular_velocity = now.angular_velocity


## The pilot's client, settling: whether the state of the server's tick
## [param applied_at] (-1: unknown) still holds the ship, having run to our
## [param last_tick]. Not without a clock or the server's tick; held at least
## once (so the release starts from a server state, not the untimed spawn
## pose), then until the clock's offset has eased to the server's k, or for
## SETTLE_TICKS_MAX at most. Ends settling for good.
func _holds(applied_at: int, last_tick: int) -> bool:
	var clock := _clock()
	if clock == null or applied_at < 0:
		settling = false
	elif _held_placed and is_equal_approx(clock.offset(), clock.target):
		settling = false
	elif _settle_started >= 0 and last_tick - _settle_started >= SETTLE_TICKS_MAX:
		settling = false
	return settling


## The pilot's client, each tick [param tick] while settling (Ship._rollback_tick):
## puts the held ship where the server's latest state has it at the server
## tick rails are drawn at after this tick's step (PredictionClock.tick_for +
## 1, as OrbitRails places them), coasting there from that state's tick.
## Asking the clock eases it, so it settles in a system without rails too. A
## ride (into or out of a vortex) or our own launch arm places the ship
## itself: not then. Before the first state it is held from its spawn
## (spawned), frozen: flown from there as if our tick were the server's, it sat
## ~113 m behind where rails are drawn beside B5 and jumped on that state. Not
## from a spawn over SETTLE_TICKS_MAX old (predicted long after it spawned
## here), and not again once the arm or a ride has had it: it then waits for
## the server's first state where they left it.
func hold_tick(tick: int) -> void:
	if _held == null and settling and not _held_placed and _spawn != null \
			and tick - _spawn_tick <= SETTLE_TICKS_MAX:
		_held = _spawn
		_held_from_spawn = true
		_held_tick = _spawn_tick
		_ship.freeze = true
	_spawn = null
	var placed_elsewhere := _ship.rides.exit != null or _ship.rides.entry != null or _ship.held_by_local_arm
	if placed_elsewhere and _held_from_spawn:
		_held = null
	if _held == null or not settling or placed_elsewhere:
		return
	var clock := _clock()
	if clock == null:
		return
	_ship.place(_coasted(_held, clock.tick_for(tick) + 1.0 - _held_tick).transform)


## [param state] moved on by [param ticks] (back when negative), keeping its speed
## and spin.
static func _coasted(state: FlightIntegrator.FlightState, ticks: float) -> FlightIntegrator.FlightState:
	var s := state.duplicate()
	var dt := ticks * NetworkTime.ticktime
	var spin := s.angular_velocity
	if spin.length_squared() > 0.0:
		s.transform.basis = (Basis(spin.normalized(), spin.length() * dt) * s.transform.basis).orthonormalized()
	s.transform.origin += s.linear_velocity * dt
	return s


## A client: [param state] is where this ship's spawn put it, at server tick
## [param tick] (Ship.spawn_tick). Held from there if we predict it before
## its first state (hold_tick).
func spawned(state: FlightIntegrator.FlightState, tick: int) -> void:
	_spawn = state
	_spawn_tick = tick


## The pilot's client: start settling again (our player took the helm of a
## ship drawn here: ShipSnapshots.draw).
func start_settling() -> void:
	_spawn = null  # Drawn since: no longer where it spawned.
	settling = true
	_held = null
	_held_placed = false
	_settle_started = -1


## The clock that says how far ahead our ship runs: the test's, or Galaxy's.
func _clock() -> PredictionClock:
	if prediction_clock_override:
		return prediction_clock_override
	return _ship.galaxy.prediction_clock if _ship.galaxy else null


## A replay step from [param before] to [param after], at [param tick] next:
## the entry vortex whose mouth it came in through, or null.
func _entry_crossing(before: FlightIntegrator.FlightState, after: FlightIntegrator.FlightState,
		tick: int) -> Variant:
	return _ship.rides.entry_crossed(before.transform.origin, after.transform.origin, tick)


## The pilot's client, for a server state [param server] after input
## [param ack] (from the server's tick [param served], -1: unknown) while we have run
## to [param last_tick]: what the ship's ride out
## of an exit vortex (Ship.rides.exit) changes. The ride is a function of the tick,
## so we follow it ourselves and the server's (frozen, older) states on it
## don't move the ship. Returns [] when it changes nothing (no ride, or the
## state is from after it); [null] while our ride still drives the ship (keep
## it); [state, ack] when it ended since that state: replay from the ride's end
## instead, as if the server had acked its last tick. Rides count the
## server's ticks and our ticks run k ahead of them (Ship.rides.tick_here,
## PredictionClock): the server's state after our input N is from its tick
## N + k, and our ride ends at our tick end_tick - k. While k is still
## settling, the replay is a tick or so off: one small correction.
## Riding into an entry vortex (Ship.rides.entry, slice 1c) it is always [null]:
## that ride never gives the ship back. Unless it is only our prediction's and
## a state [param frozen] false from ENTRY_SLACK_TICKS after its start shows
## the server's ship still flying: then the ride is dropped and it is [].
func ride_overrides(server: FlightIntegrator.FlightState, ack: int, last_tick: int,
		frozen := false, served := -1) -> Array:
	var told := served >= 0
	if not told:
		served = _ship.rides.tick_here(ack)  # As our clock has it.
	var entry := _ship.rides.entry
	if entry:
		if _ship.rides.entry_confirmed or frozen or served < entry.start_tick + ENTRY_SLACK_TICKS:
			return [null]
		_ship.rides.cancel_entry()
		return []
	var ride := _ship.rides.exit
	if ride == null:
		return []
	# A state from the server's end tick on is from after the ride. One from
	# its last riding tick is still frozen there; taken as it is it would put
	# us back at the mouth, frozen. So would one our clock misjudges by a tick
	# (lag run 2026-12-08: 41 m), hence the server's own tick. Without it, a
	# frozen state is taken as from the ride. With it, a frozen state after the
	# end is a new hold (a launch arm), the server's.
	if served + 1 > ride.end_tick and (told or not frozen):
		return []
	var shift := _ship.rides.tick_here(last_tick) - last_tick
	if last_tick + shift + 1 < ride.end_tick:
		return [null]
	var start := FlightIntegrator.FlightState.new()
	start.transform = ride.transform_at(ride.end_tick)
	start.linear_velocity = ride.exit_velocity()
	start.angular_velocity = Vector3.ZERO
	start.turret_angles = server.turret_angles
	return [start, ride.end_tick - shift - 1]  # Our tick before the ride's end.


## The pilot's client, after each tick loop: every 5 s, how many corrections
## the server's states made.
func report() -> void:
	if NetworkTime.tick < _next_report_tick:
		return
	_next_report_tick = NetworkTime.tick + REPORT_TICKS
	if corrections:
		Log.log(["Prediction for ", _ship.name, ": ", corrections, " corrections, largest ",
				"%.3f m" % _largest_correction], Log.MessageType.INFO)
	corrections = 0
	_largest_correction = 0.0


## The pilot's client: the server had [param queued] of our inputs waiting,
## with a cushion of [param cushion]. Steer how far ahead of server time we run
## so they arrive just in time (InputLead), and have netfox run that far ahead.
func _steer_lead(queued: int, cushion: int) -> void:
	var lead := input_lead_override
	if lead == null:
		lead = _ship.galaxy.input_lead if _ship.galaxy else null
	if lead == null:
		return
	var now := Time.get_ticks_usec()
	var dt := NetworkTime.ticktime if _last_lead_usec == 0 else minf((now - _last_lead_usec) / 1e6, 0.25)
	_last_lead_usec = now
	lead.observe(queued, cushion, dt)
	NetworkTime.lead_seconds = lead.lead_seconds
